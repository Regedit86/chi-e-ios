import NaturalLanguage
import Nucleo
import SwiftUI
import Translation
import UniformTypeIdentifiers

/// Scelta della puntata, download dei sottotitoli e traduzione sul telefono.
struct SottotitoliView: View {
    private let titolo: Titolo
    private let scelto: String?
    private let usa: (Copione?) -> Void
    @EnvironmentObject private var archivio: Archivio
    @Environment(\.dismiss) private var chiudi
    @State private var salvati: [Copione] = []
    @State private var puntate: [Episodio] = []
    @State private var stagione = 1
    @State private var numero = 1
    @State private var film = false
    @State private var versioni: [Versione] = []
    @State private var perChi: Episodio?
    @State private var messaggio = ""
    @State private var errore = false
    @State private var occupato = false
    @State private var importa = false
    @State private var daTradurre: Copione?
    @State private var traduzione: TranslationSession.Configuration?
    @State private var lavoro: Task<Void, Never>?

    init(titolo: Titolo, scelto: String?, usa: @escaping (Copione?) -> Void) {
        self.titolo = titolo
        self.scelto = scelto
        self.usa = usa
    }

    private var daTvmaze: Bool { titolo.fonte == "TVmaze" }

    var body: some View {
        NavigationStack {
            Form {
                if occupato || !messaggio.isEmpty { avviso }
                if !salvati.isEmpty { pronti }
                if daTvmaze { elenco } else { aMano }
                if versioni.count > 1 { altre }
                Section {
                    Button("Importa un file .srt", systemImage: "square.and.arrow.down") { importa = true }.disabled(occupato)
                } footer: {
                    Text("Vale per \(sigla(corrente)). I sottotitoli restano solo su questo telefono.")
                }
                Section {
                    if let sito = URL(string: "https://www.opensubtitles.com") { Link("Subtitles provided by OpenSubtitles.com", destination: sito).font(.footnote) }
                }
            }
            .navigationTitle("Sottotitoli")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { chiudi() } } }
        }
        .fileImporter(isPresented: $importa, allowedContentTypes: [UTType(filenameExtension: "srt") ?? .plainText, .plainText]) { esito in
            if case .success(let url) = esito { leggi(url) }
        }
        .translationTask(traduzione) { sessione in await traduci(sessione) }
        .task { await prepara() }
        .onDisappear { lavoro?.cancel() }
    }

    // MARK: sezioni

    private var avviso: some View {
        Section {
            HStack(spacing: 12) {
                if occupato { ProgressView() }
                Text(messaggio).foregroundStyle(errore ? Colori.errore : Colori.testo)
            }
        }
    }

    private var pronti: some View {
        Section {
            ForEach(salvati) { c in
                Button {
                    if c.pronto { usa(c); chiudi() } else { avviaTraduzione(c) }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.nome)
                            Text(c.pronto ? descrizione(c) : "Da tradurre: tocca per completare").font(.footnote).foregroundStyle(Colori.tenue)
                        }
                        Spacer(minLength: 0)
                        if c.id == scelto { Image(systemName: "checkmark").foregroundStyle(Colori.giallo) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(occupato)
                .contextMenu {
                    Button("Elimina", systemImage: "trash", role: .destructive) {
                        archivio.elimina(c, di: titolo)
                        salvati = archivio.copioni(titolo)
                        if c.id == scelto { usa(nil) }
                    }
                }
            }
            if scelto != nil { Button("Guarda senza sottotitoli") { usa(nil); chiudi() } }
        } header: {
            Text("Già pronti")
        }
    }

    private var elenco: some View {
        Section {
            if puntate.isEmpty {
                Text("Carico l'elenco delle puntate").foregroundStyle(Colori.tenue)
            } else {
                Picker("Stagione", selection: $stagione) {
                    ForEach(stagioni, id: \.self) { Text("Stagione \($0)").tag($0) }
                }
                ForEach(puntate.filter { $0.stagione == stagione }, id: \.self) { p in
                    Button { cerca(p) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(p.numero)").foregroundStyle(Colori.tenue).frame(width: 26, alignment: .trailing)
                            Text(p.nome)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(occupato)
                }
            }
        } header: {
            Text("Scegli la puntata")
        }
    }

    private var aMano: some View {
        Section {
            Picker("Tipo", selection: $film) {
                Text("Film").tag(true)
                Text("Puntata di una serie").tag(false)
            }
            if !film {
                Stepper("Stagione \(stagione)", value: $stagione, in: 1...40)
                Stepper("Puntata \(numero)", value: $numero, in: 1...60)
            }
            Button("Cerca i sottotitoli") { cerca(corrente) }.disabled(occupato)
        }
    }

    private var altre: some View {
        Section {
            ForEach(versioni.prefix(8)) { v in
                Button { scarica(v, perChi) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.lingua == "it" ? "Italiano" : v.nonUdenti ? "Inglese, per non udenti" : "Inglese").foregroundStyle(Colori.testo)
                        Text(v.nome).font(.footnote).foregroundStyle(Colori.tenue).lineLimit(1)
                    }
                }
                .disabled(occupato)
            }
        } header: {
            Text("Altre versioni per \(sigla(perChi))")
        } footer: {
            Text("Provane un'altra se la prima non si sincronizza. Ogni file conta nel limite giornaliero.")
        }
    }

    private var stagioni: [Int] { Array(Set(puntate.map { $0.stagione })).sorted() }
    private var corrente: Episodio? {
        if daTvmaze { return perChi ?? puntate.first { $0.stagione == stagione } }
        return film ? nil : Episodio(stagione: stagione, numero: numero, nome: "")
    }
    private func sigla(_ p: Episodio?) -> String { p.map { $0.sigla } ?? "il film" }
    private func descrizione(_ c: Copione) -> String { (c.italiano ? "Italiano" : "Tradotti dall'inglese") + " · \(c.battute.count) battute" }

    // MARK: lavoro

    private func mostra(_ t: String, errore e: Bool = false, occupato o: Bool = false) {
        messaggio = t
        errore = e
        occupato = o
    }

    private func prepara() async {
        salvati = archivio.copioni(titolo)
        film = !titolo.locandina.isEmpty ? false : titolo.fonte == "Wikipedia"
        guard daTvmaze, puntate.isEmpty else { return }
        do {
            puntate = try await Catalogo.puntate(titolo)
            let ultima = salvati.first { $0.id == scelto }.flatMap { c in puntate.first { $0.sigla == c.id } }
            stagione = ultima?.stagione ?? stagioni.first ?? 1
        } catch {
            if !Task.isCancelled { mostra("Elenco delle puntate non disponibile: " + error.localizedDescription, errore: true) }
        }
    }

    private func cerca(_ p: Episodio?) {
        perChi = p
        versioni = []
        mostra("Cerco i sottotitoli per \(sigla(p))", occupato: true)
        lavoro = Task {
            do {
                let imdb = try? await Catalogo.imdb(titolo)
                let trovate = try await OpenSubtitles.comune.cerca(imdb: imdb, titolo: titolo.titolo, anno: titolo.anno, puntata: p)
                versioni = trovate
                guard let prima = trovate.first else {
                    mostra("Nessun sottotitolo italiano o inglese per \(sigla(p)). Puoi importare un file .srt.", errore: true)
                    return
                }
                scarica(prima, p)
            } catch {
                if !Task.isCancelled { mostra(error.localizedDescription, errore: true) }
            }
        }
    }

    private func scarica(_ v: Versione, _ p: Episodio?) {
        mostra("Scarico i sottotitoli", occupato: true)
        lavoro = Task {
            do {
                let battute = try await OpenSubtitles.comune.scarica(v)
                ricevuto(battute, lingua: v.lingua, p, fonte: "OpenSubtitles.com")
            } catch {
                if !Task.isCancelled { mostra(error.localizedDescription, errore: true) }
            }
        }
    }

    private func leggi(_ url: URL) {
        let permesso = url.startAccessingSecurityScopedResource()
        defer { if permesso { url.stopAccessingSecurityScopedResource() } }
        guard let dati = try? Data(contentsOf: url) else { return mostra("Il file non si apre.", errore: true) }
        let battute = Copione.leggi(dati)
        guard battute.count > 20 else { return mostra("Questo non sembra un file di sottotitoli .srt.", errore: true) }
        let lingua = NLLanguageRecognizer.dominantLanguage(for: battute.prefix(200).map { $0.testo }.joined(separator: " "))?.rawValue ?? "en"
        ricevuto(battute, lingua: lingua, corrente, fonte: "File")
    }

    private func ricevuto(_ battute: [Battuta], lingua: String, _ p: Episodio?, fonte: String) {
        let nome = p.map { $0.nome.isEmpty ? $0.sigla : "\($0.sigla) · \($0.nome)" } ?? titolo.titolo
        let c = Copione(id: p?.sigla ?? "Film", nome: nome, lingua: lingua, fonte: fonte, battute: battute)
        archivio.salva(c, di: titolo)
        salvati = archivio.copioni(titolo)
        if c.pronto {
            usa(c)
            chiudi()
        } else {
            avviaTraduzione(c)
        }
    }

    private func avviaTraduzione(_ c: Copione) {
        mostra("Traduco sul telefono. La prima volta iOS chiede di scaricare le lingue.", occupato: true)
        daTradurre = c
        if traduzione == nil || traduzione?.source != Locale.Language(identifier: c.lingua) {
            traduzione = TranslationSession.Configuration(source: Locale.Language(identifier: c.lingua), target: Locale.Language(identifier: "it"))
        } else {
            traduzione?.invalidate()
        }
    }

    private func traduci(_ sessione: TranslationSession) async {
        guard var c = daTradurre else { return }
        do {
            try await sessione.prepareTranslation()
            for da in stride(from: 0, to: c.battute.count, by: 60) {
                let fetta = da..<min(da + 60, c.battute.count)
                mostra("Traduco sul telefono, \(100 * da / c.battute.count)%", occupato: true)
                let richieste = fetta.map { TranslationSession.Request(sourceText: c.battute[$0].testo, clientIdentifier: "\($0)") }
                for r in try await sessione.translations(from: richieste) {
                    if let i = r.clientIdentifier.flatMap({ Int($0) }), c.battute.indices.contains(i) { c.battute[i].tradotto = r.targetText }
                }
            }
            // Una battuta senza risposta non blocca le altre
            for i in c.battute.indices where c.battute[i].tradotto == nil { c.battute[i].tradotto = "" }
            daTradurre = nil
            archivio.salva(c, di: titolo)
            usa(c)
            chiudi()
        } catch {
            daTradurre = nil
            salvati = archivio.copioni(titolo)
            mostra("Traduzione non riuscita. Tocca la puntata in \"Già pronti\" per riprovare.", errore: true)
        }
    }
}
