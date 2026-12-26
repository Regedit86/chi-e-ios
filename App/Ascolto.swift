import AVFoundation
import Nucleo
@preconcurrency import Speech
import UIKit

extension Motore {
    var nome: String {
        switch self {
        case .dettatura: return "Nomi suggeriti"
        case .conversazione: return "Conversazione"
        }
    }

    var nota: String {
        switch self {
        case .dettatura: return "Conosce in anticipo i nomi della serie. È quello da provare per primo."
        case .conversazione: return "Pensato per dialoghi lunghi, ma non conosce i nomi in anticipo."
        }
    }
}

enum ErroreAscolto: LocalizedError {
    case microfono, lingua, dispositivo, formato

    var errorDescription: String? {
        switch self {
        case .microfono: return "Consenti il microfono in Impostazioni, poi riprova."
        case .lingua: return "La trascrizione in italiano non è disponibile su questo iPhone."
        case .dispositivo: return "Questo motore non è disponibile su questo iPhone. Scegli l'altro."
        case .formato: return "Il microfono non fornisce un formato audio utilizzabile."
        }
    }
}

/// Converte l'audio del microfono nel formato del motore. Lavora sul thread dell'audio, fuori dal MainActor.
private final class Presa: @unchecked Sendable {
    private let motore = AVAudioEngine()
    private let formato: AVAudioFormat
    private let uscita: AsyncStream<AnalyzerInput>.Continuation
    private let livello: @Sendable (Float) -> Void

    init(formato: AVAudioFormat, uscita: AsyncStream<AnalyzerInput>.Continuation, livello: @escaping @Sendable (Float) -> Void) {
        self.formato = formato
        self.uscita = uscita
        self.livello = livello
    }

    func avvia() throws {
        let ingresso = motore.inputNode
        let origine = ingresso.outputFormat(forBus: 0)
        guard origine.sampleRate > 0, origine.channelCount > 0,
              let convertitore = AVAudioConverter(from: origine, to: formato) else { throw ErroreAscolto.formato }
        convertitore.primeMethod = .none
        ingresso.installTap(onBus: 0, bufferSize: 4096, format: origine) { [weak self] buffer, _ in
            self?.ricevi(buffer, convertitore)
        }
        motore.prepare()
        try motore.start()
    }

    func ferma() {
        motore.inputNode.removeTap(onBus: 0)
        motore.stop()
        uscita.finish()
    }

    private final class Dato: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
    }

    private func ricevi(_ buffer: AVAudioPCMBuffer, _ convertitore: AVAudioConverter) {
        if let c = buffer.floatChannelData?[0], buffer.frameLength > 0 {
            var somma: Float = 0
            for i in 0..<Int(buffer.frameLength) { somma += c[i] * c[i] }
            livello((somma / Float(buffer.frameLength)).squareRoot())
        }
        let rapporto = formato.sampleRate / buffer.format.sampleRate
        let capacita = AVAudioFrameCount((Double(buffer.frameLength) * rapporto).rounded(.up)) + 64
        guard let convertito = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: capacita) else { return }
        let dato = Dato(buffer)
        var errore: NSError?
        let esito = convertitore.convert(to: convertito, error: &errore) { _, stato in
            guard let b = dato.buffer else { stato.pointee = .noDataNow; return nil }
            dato.buffer = nil
            stato.pointee = .haveData
            return b
        }
        if esito != .error, convertito.frameLength > 0 { uscita.yield(AnalyzerInput(buffer: convertito)) }
    }
}

@MainActor
final class Ascolto: ObservableObject {
    enum Fase: Equatable { case fermo, preparo(String), attivo }

    @Published private(set) var fase: Fase = .fermo
    @Published private(set) var errore: String?
    @Published private(set) var livello: Float = 0

    /// Testo riconosciuto. Il secondo valore è vero quando la frase è definitiva.
    var ricevi: ((String, Bool) -> Void)?
    /// Volume del microfono, più volte al secondo.
    var suono: ((Float) -> Void)?

    private var presa: Presa?
    private var analizzatore: SpeechAnalyzer?
    private var lettura: Task<Void, Never>?
    private var avvio: Task<Void, Never>?
    private var osservatori: [NSObjectProtocol] = []
    private var richiesta: (nomi: [String], motore: Motore)?
    private var ripartenze: [Date] = []

    func avvia(nomi: [String], motore: Motore) {
        guard fase == .fermo else { return }
        richiesta = (nomi, motore)
        ripartenze = []
        errore = nil
        osserva()
        parti()
    }

    func ferma() {
        richiesta = nil
        osservatori.forEach { NotificationCenter.default.removeObserver($0) }
        osservatori = []
        avvio?.cancel()
        avvio = nil
        smonta()
        fase = .fermo
        livello = 0
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func parti() {
        guard let richiesta else { return }
        fase = .preparo("Preparo la trascrizione")
        avvio?.cancel()
        avvio = Task {
            do {
                try await prepara(nomi: richiesta.nomi, motore: richiesta.motore)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                ferma()
                errore = error.localizedDescription
            }
        }
    }

    private func smonta() {
        presa?.ferma()
        presa = nil
        lettura?.cancel()
        lettura = nil
        if let a = analizzatore { Task { await a.cancelAndFinishNow() } }
        analizzatore = nil
    }

    private func prepara(nomi: [String], motore: Motore) async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw ErroreAscolto.microfono }
        let italiano = Locale(identifier: "it-IT")
        let modulo: any SpeechModule
        let leggi: @Sendable (@escaping @MainActor @Sendable (String, Bool) -> Void) async throws -> Void

        switch motore {
        case .dettatura:
            guard let lingua = await DictationTranscriber.supportedLocale(equivalentTo: italiano) else { throw ErroreAscolto.lingua }
            let t = DictationTranscriber(locale: lingua, contentHints: [.farField], transcriptionOptions: [.punctuation],
                                         reportingOptions: [.volatileResults], attributeOptions: [])
            modulo = t
            leggi = { consegna in
                for try await r in t.results { await consegna(String(r.text.characters), r.isFinal) }
            }
        case .conversazione:
            guard SpeechTranscriber.isAvailable else { throw ErroreAscolto.dispositivo }
            guard let lingua = await SpeechTranscriber.supportedLocale(equivalentTo: italiano) else { throw ErroreAscolto.lingua }
            let t = SpeechTranscriber(locale: lingua, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
            modulo = t
            leggi = { consegna in
                for try await r in t.results { await consegna(String(r.text.characters), r.isFinal) }
            }
        }

        if let scarico = try await AssetInventory.assetInstallationRequest(supporting: [modulo]) {
            fase = .preparo("Scarico l'italiano, solo la prima volta")
            try await scarico.downloadAndInstall()
        }
        try Task.checkCancellation()

        let sessione = AVAudioSession.sharedInstance()
        try sessione.setCategory(.record, mode: .default)
        // Senza questo iOS blocca la vibrazione mentre il microfono è acceso
        try? sessione.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try sessione.setActive(true)

        guard let formato = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [modulo]) else { throw ErroreAscolto.formato }
        let analizzatore = SpeechAnalyzer(modules: [modulo], options: nil)
        let contesto = AnalysisContext()
        contesto.contextualStrings[.general] = Array(nomi.prefix(100))
        try await analizzatore.setContext(contesto)
        try await analizzatore.prepareToAnalyze(in: formato)
        try Task.checkCancellation()

        let (ingresso, uscita) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let presa = Presa(formato: formato, uscita: uscita) { [weak self] v in
            Task { @MainActor in
                self?.livello = v
                self?.suono?(v)
            }
        }
        self.analizzatore = analizzatore
        self.presa = presa
        lettura = Task { [weak self] in
            do {
                try await leggi { testo, definitivo in self?.ricevi?(testo, definitivo) }
            } catch {
                guard !Task.isCancelled else { return }
                self?.riparti(dopo: error)
            }
        }
        try await analizzatore.start(inputSequence: ingresso)
        try Task.checkCancellation()
        try presa.avvia()
        fase = .attivo
        UIApplication.shared.isIdleTimerDisabled = true
    }

    /// Riparte da solo dopo un intoppo, ma non più di 3 volte al minuto.
    private func riparti(dopo problema: Error? = nil) {
        guard richiesta != nil else { return }
        ripartenze = ripartenze.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        if ripartenze.count > 3 {
            ferma()
            errore = "L'ascolto si è interrotto. " + (problema?.localizedDescription ?? "Tocca Ascolta per riprendere.")
            return
        }
        smonta()
        parti()
    }

    private func osserva() {
        let centro = NotificationCenter.default
        osservatori = [
            centro.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] nota in
                let grezzo = nota.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let iniziata = grezzo == AVAudioSession.InterruptionType.began.rawValue
                Task { @MainActor in
                    guard let self, self.richiesta != nil else { return }
                    if iniziata {
                        self.avvio?.cancel()
                        self.smonta()
                        self.fase = .preparo("In pausa per un'altra app o una chiamata")
                    } else {
                        self.riparti()
                    }
                }
            },
            centro.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.fase == .attivo else { return }
                    self.riparti()
                }
            }
        ]
    }
}
