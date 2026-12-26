import Nucleo
import SwiftUI
import Translation

/// Traduce i sottotitoli sul telefono, a pezzi, mentre si guarda.
@MainActor
final class Traduttore: ObservableObject {
    @Published private(set) var configurazione: TranslationSession.Configuration?
    /// Per esempio "Traduco, 45%". Vuoto quando non c'è nulla da fare.
    @Published private(set) var stato = ""
    @Published private(set) var interrotta = false

    /// Riceve il copione a ogni pezzo tradotto.
    var ricevi: ((Copione) -> Void)?
    /// Riceve una riga per il registro.
    var annota: ((String) -> Void)?
    private var copione: Copione?

    func avvia(_ c: Copione) {
        guard !c.pronto else { return ferma() }
        copione = c
        interrotta = false
        stato = "Preparo la traduzione"
        let lingua = Locale.Language(identifier: c.lingua)
        if configurazione?.source == lingua {
            configurazione?.invalidate()
        } else if #available(iOS 26.4, *) {
            // Il motore veloce basta per riconoscere il punto. Quello accurato impiega diversi minuti a puntata
            configurazione = TranslationSession.Configuration(source: lingua, target: Locale.Language(identifier: "it"), preferredStrategy: .lowLatency)
        } else {
            configurazione = TranslationSession.Configuration(source: lingua, target: Locale.Language(identifier: "it"))
        }
    }

    func ferma() {
        copione = nil
        stato = ""
        interrotta = false
    }

    func traduci(_ sessione: TranslationSession) async {
        guard var c = copione else { return }
        let inizio = Date()
        do {
            try await sessione.prepareTranslation()
            let mancanti = c.battute.indices.filter { c.battute[$0].tradotto == nil }
            for da in stride(from: 0, to: mancanti.count, by: 40) {
                let fetta = Array(mancanti[da..<min(da + 40, mancanti.count)])
                let fatte = c.battute.count - mancanti.count + da
                stato = "Traduco, \(100 * fatte / max(c.battute.count, 1))%"
                let richieste = fetta.map { TranslationSession.Request(sourceText: c.battute[$0].testo, clientIdentifier: "\($0)") }
                let risposte = try await sessione.translations(from: richieste)
                // Nel frattempo si può aver scelto un'altra puntata
                guard copione?.id == c.id else { return }
                for r in risposte {
                    if let i = r.clientIdentifier.flatMap({ Int($0) }), c.battute.indices.contains(i) { c.battute[i].tradotto = r.targetText }
                }
                // Una battuta senza risposta non blocca le altre
                for i in fetta where c.battute[i].tradotto == nil { c.battute[i].tradotto = "" }
                copione = c
                ricevi?(c)
            }
            annota?("Traduzione completata: \(mancanti.count) battute in \(Int(Date().timeIntervalSince(inizio))) secondi")
            ferma()
        } catch {
            guard !Task.isCancelled, copione?.id == c.id else { return }
            annota?("Traduzione interrotta: \(error.localizedDescription)")
            stato = "Traduzione interrotta"
            interrotta = true
        }
    }
}
