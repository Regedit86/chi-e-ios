import Nucleo
import SwiftUI

/// Riceve il testo, cerca i nomi e aggiorna le schede.
@MainActor
final class Visione: ObservableObject {
    @Published private(set) var titolo: Titolo
    @Published private(set) var scheda: Regia.Scheda?
    @Published private(set) var recenti: [Regia.Recente] = []
    @Published private(set) var frase = AttributedString()
    private(set) var diario: [String] = []
    private var ricerca: RicercaNomi
    private var regia = Regia()

    var preferenze = Preferenze() {
        didSet {
            regia.preferenze = preferenze
            togliEsclusi()
        }
    }

    init(titolo: Titolo) {
        self.titolo = titolo
        ricerca = RicercaNomi(personaggi: titolo.personaggi)
    }

    /// Nomi da suggerire al motore, dai personaggi principali in giù.
    var suggeriti: [String] {
        var visti: Set<String> = []
        return titolo.personaggi.filter { $0.ignorato != true }.flatMap { $0.nomi }.filter { visti.insert($0).inserted }
    }

    func personaggio(_ id: String) -> Personaggio? { titolo.personaggi.first { $0.id == id } }

    /// Chi non deve comparire: gli ignorati e, se richiesto, i personaggi secondari.
    private var esclusi: Set<String> {
        let principali = preferenze.soloPrincipali ? titolo.principali : []
        return Set(titolo.personaggi.filter { $0.ignorato == true || (preferenze.soloPrincipali && !principali.contains($0.id)) }.map { $0.id })
    }

    func ricevi(_ testo: String, definitivo: Bool) {
        let pulito = testo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pulito.isEmpty else { return }
        let esclusi = self.esclusi
        let tutti = ricerca.cerca(pulito, provvisorio: !definitivo, precisione: preferenze.precisione)
        let trovati = tutti.filter { !esclusi.contains($0.id) }
        let ora = Date()
        regia.ricevi(trovati, definitivo: definitivo, ora: ora)
        pubblica()
        frase = evidenzia(pulito, trovati)
        if definitivo {
            var riga = "\(ora.formatted(date: .omitted, time: .standard)) \(pulito)"
            if !tutti.isEmpty {
                riga += "\n   > " + tutti.map { t in
                    let nota = esclusi.contains(t.id) ? " (escluso)" : t.ambigua ? " (forse)" : ""
                    return "\(personaggio(t.id)?.personaggio ?? t.id)\(nota) [\(t.sentito)]"
                }.joined(separator: ", ")
            }
            diario.append(riga)
            if diario.count > 1500 { diario.removeFirst() }
        }
    }

    /// Da chiamare di continuo: fa scadere la scheda e fa entrare chi aspetta.
    func batti() {
        regia.aggiorna(Date())
        pubblica()
    }

    func nuovaFrase() { regia.nuovaFrase() }

    func aggiorna(_ p: Personaggio, nomi: [String], ignorato: Bool, archivio: Archivio) {
        guard let i = titolo.personaggi.firstIndex(where: { $0.id == p.id }) else { return }
        let altri = Set(titolo.personaggi.filter { $0.id != p.id }.flatMap { $0.nomi }.map { Testo.senzaAccenti($0) })
        titolo.personaggi[i].varianti = nomi.filter { !altri.contains(Testo.senzaAccenti($0)) }
        titolo.personaggi[i].variantiAmbigue = nomi.filter { altri.contains(Testo.senzaAccenti($0)) }
        titolo.personaggi[i].ignorato = ignorato ? true : nil
        ricerca = RicercaNomi(personaggi: titolo.personaggi)
        archivio.salva(titolo)
        togliEsclusi()
    }

    private func togliEsclusi() {
        esclusi.forEach { regia.togli($0) }
        pubblica()
    }

    private func pubblica() {
        if scheda != regia.scheda { scheda = regia.scheda }
        if recenti != regia.recenti { recenti = regia.recenti }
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
