import Nucleo
import SwiftUI

/// Riceve il testo, cerca i nomi e aggiorna le schede.
@MainActor
final class Visione: ObservableObject {
    @Published private(set) var titolo: Titolo
    @Published private(set) var scheda: Regia.Scheda?
    @Published private(set) var recenti: [Regia.Recente] = []
    @Published private(set) var frase = AttributedString()
    @Published private(set) var copione: Copione?
    /// Per esempio "Sincronizzato, minuto 12:34". Vuoto senza sottotitoli.
    @Published private(set) var stato = ""
    @Published private(set) var sincronizzato = false
    private(set) var diario: [String] = []
    private var guida: Guida?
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
        let ora = Date()
        guida?.ascolta(pulito, definitivo: definitivo, ora: ora)
        var trovati = tutti.filter { !esclusi.contains($0.id) }
        if let guida, guida.posizione(ora) != nil {
            // I sottotitoli sanno chi viene nominato: un nome che lì non c'è è probabilmente una parola capita male
            trovati = trovati.filter { !guida.prevede($0.id, ora: ora) }.map { $0.incerto }
        }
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
        let ora = Date()
        if let guida {
            let esclusi = self.esclusi
            for c in guida.batti(ora) where !esclusi.contains(c.trovato.id) {
                regia.annuncia(c.trovato, ora: ora)
                diario.append("\(ora.formatted(date: .omitted, time: .standard))    * \(personaggio(c.trovato.id)?.personaggio ?? c.trovato.id)\(c.trovato.ambigua ? " (forse)" : ""), dai sottotitoli al minuto \(Visione.minuto(c.quando))")
            }
            let punto = guida.posizione(ora)
            let nuovo = punto.map { "Sincronizzato, minuto " + Visione.minuto($0) } ?? "Cerco il punto della puntata"
            if stato != nuovo { stato = nuovo }
            if sincronizzato != (punto != nil) {
                sincronizzato = punto != nil
                diario.append("\(ora.formatted(date: .omitted, time: .standard)) --- \(nuovo)")
            }
        }
        regia.aggiorna(ora)
        pubblica()
    }

    func nuovaFrase() {
        regia.nuovaFrase()
        guida?.nuovaFrase()
    }

    func suono(_ livello: Float) { guida?.suono(Double(livello), ora: Date()) }

    func annota(_ riga: String) { diario.append("\(Date().formatted(date: .omitted, time: .standard)) --- \(riga)") }

    /// Altre battute tradotte per la puntata in corso.
    func aggiorna(_ c: Copione) {
        guard copione?.id == c.id else { return }
        copione = c
        guida?.aggiorna(c, personaggi: titolo.personaggi)
    }

    func scegli(_ c: Copione?) {
        copione = c
        guida = c.map { Guida($0, personaggi: titolo.personaggi) }
        stato = ""
        sincronizzato = false
        UserDefaults.standard.set(c?.id, forKey: "copione." + titolo.slug)
    }

    /// Serve a capire chi è "Mr. Wyler". I titoli nuovi ce l'hanno già.
    func completaGeneri(_ archivio: Archivio) async {
        guard titolo.fonte == "TVmaze", titolo.personaggi.allSatisfy({ $0.genere == nil }),
              let generi = try? await Catalogo.generi(titolo), !generi.isEmpty else { return }
        for i in titolo.personaggi.indices { titolo.personaggi[i].genere = generi[titolo.personaggi[i].attore] }
        archivio.salva(titolo)
        if let copione { guida?.aggiorna(copione, personaggi: titolo.personaggi) }
    }

    /// Riprende i sottotitoli dell'ultima volta.
    func riprendi(_ archivio: Archivio) {
        guard copione == nil, let id = UserDefaults.standard.string(forKey: "copione." + titolo.slug) else { return }
        if let c = archivio.copioni(titolo).first(where: { $0.id == id }) { scegli(c) }
    }

    private static func minuto(_ s: Double) -> String { String(format: "%d:%02d", Int(max(0, s)) / 60, Int(max(0, s)) % 60) }

    func aggiorna(_ p: Personaggio, nomi: [String], ignorato: Bool, archivio: Archivio) {
        guard let i = titolo.personaggi.firstIndex(where: { $0.id == p.id }) else { return }
        let altri = Set(titolo.personaggi.filter { $0.id != p.id }.flatMap { $0.nomi }.map { Testo.senzaAccenti($0) })
        titolo.personaggi[i].varianti = nomi.filter { !altri.contains(Testo.senzaAccenti($0)) }
        titolo.personaggi[i].variantiAmbigue = nomi.filter { altri.contains(Testo.senzaAccenti($0)) }
        titolo.personaggi[i].ignorato = ignorato ? true : nil
        ricerca = RicercaNomi(personaggi: titolo.personaggi)
        if let copione { guida?.aggiorna(copione, personaggi: titolo.personaggi) }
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
