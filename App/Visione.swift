import Nucleo
import SwiftUI

struct Nominato: Identifiable, Equatable {
    let trovato: Trovato
    let quando: Date
    var id: String { trovato.id }
}

/// Riceve il testo, cerca i nomi e decide che cosa mostrare.
@MainActor
final class Visione: ObservableObject {
    @Published private(set) var titolo: Titolo
    @Published private(set) var nominati: [Nominato] = []
    @Published private(set) var frase = AttributedString()
    private(set) var diario: [String] = []
    private var ricerca: RicercaNomi

    init(titolo: Titolo) {
        self.titolo = titolo
        ricerca = RicercaNomi(personaggi: titolo.personaggi)
    }

    /// Nomi da suggerire al motore, dai personaggi principali in giù.
    var suggeriti: [String] {
        var visti: Set<String> = []
        return titolo.personaggi.flatMap { $0.nomi }.filter { visti.insert($0).inserted }
    }

    func personaggio(_ id: String) -> Personaggio? { titolo.personaggi.first { $0.id == id } }

    func ricevi(_ testo: String, definitivo: Bool) {
        let pulito = testo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pulito.isEmpty else { return }
        let trovati = ricerca.cerca(pulito, provvisorio: !definitivo)
        let ora = Date()
        for t in trovati {
            // Nel testo provvisorio la stessa citazione torna a ogni aggiornamento: non deve allungare la scheda
            if !definitivo, let gia = nominati.first(where: { $0.id == t.id }), ora.timeIntervalSince(gia.quando) < 5 { continue }
            nominati.removeAll { $0.id == t.id }
            nominati.insert(Nominato(trovato: t, quando: ora), at: 0)
        }
        if nominati.count > 12 { nominati.removeLast(nominati.count - 12) }
        frase = evidenzia(pulito, trovati)
        if definitivo {
            var riga = "\(ora.formatted(date: .omitted, time: .standard)) \(pulito)"
            if !trovati.isEmpty {
                riga += "\n   > " + trovati.map { "\(personaggio($0.id)?.personaggio ?? $0.id)\($0.ambigua ? " (forse)" : "") [\($0.sentito)]" }.joined(separator: ", ")
            }
            diario.append(riga)
            if diario.count > 1500 { diario.removeFirst() }
        }
    }

    func aggiorna(_ p: Personaggio, nomi: [String], archivio: Archivio) {
        guard let i = titolo.personaggi.firstIndex(where: { $0.id == p.id }) else { return }
        let altri = Set(titolo.personaggi.filter { $0.id != p.id }.flatMap { $0.nomi }.map { Testo.senzaAccenti($0) })
        titolo.personaggi[i].varianti = nomi.filter { !altri.contains(Testo.senzaAccenti($0)) }
        titolo.personaggi[i].variantiAmbigue = nomi.filter { altri.contains(Testo.senzaAccenti($0)) }
        ricerca = RicercaNomi(personaggi: titolo.personaggi)
        archivio.salva(titolo)
    }

    private func evidenzia(_ testo: String, _ trovati: [Trovato]) -> AttributedString {
        let c = Array(testo)
        var esito = AttributedString(), pos = 0
        for t in trovati where t.inizio >= pos {
            esito += AttributedString(String(c[pos..<t.inizio]))
            var nome = AttributedString(String(c[t.inizio..<t.fine]))
            nome.foregroundColor = Colori.giallo
            esito += nome
            pos = t.fine
        }
        esito += AttributedString(String(c[pos...]))
        return esito
    }
}
