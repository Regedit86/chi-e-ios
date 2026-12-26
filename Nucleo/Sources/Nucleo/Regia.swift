import Foundation

/// Decide quale scheda sta in primo piano, quando cambia e per quanto resta.
public struct Regia {
    public struct Scheda: Equatable, Sendable {
        public fileprivate(set) var trovato: Trovato
        /// Quando è arrivata in primo piano.
        public let comparsa: Date
        /// Da quando si contano i secondi.
        public fileprivate(set) var inizio: Date
    }

    public struct Recente: Equatable, Identifiable, Sendable {
        public let trovato: Trovato
        public let quando: Date
        public var id: String { trovato.id }
    }

    public var preferenze: Preferenze
    public private(set) var scheda: Scheda?
    /// Dal nominato più di recente. Contiene anche chi è in primo piano.
    public private(set) var recenti: [Recente] = []

    private var attesa: Trovato?
    // Citazioni già contate nella frase in corso: il motore la rimanda più volte, sempre con gli stessi nomi dentro
    private var contate: [String: Int] = [:]
    // Citazioni della frase appena chiusa che il motore può rimettere all'inizio della successiva
    private var riporto: [String: Int] = [:]
    private var fineRiporto = Date.distantPast

    public init(preferenze: Preferenze = Preferenze()) { self.preferenze = preferenze }

    public mutating func ricevi(_ trovati: [Trovato], definitivo: Bool, ora: Date) {
        aggiorna(ora)
        var nuovi: [Trovato] = []
        for t in trovati {
            let gia = max(contate[t.id] ?? 0, ora < fineRiporto ? riporto[t.id] ?? 0 : 0)
            // Sul testo definitivo valgono anche i nomi storpiati: lì il numero può salire senza che nessuno abbia parlato
            if definitivo ? gia == 0 : t.citazioni > gia { nuovi.append(t) }
            contate[t.id] = max(gia, t.citazioni)
        }
        for t in nuovi.filter({ !$0.ambigua }) + nuovi.filter({ $0.ambigua }) { cita(t, ora) }
        if definitivo {
            let presenti = Dictionary(trovati.map { ($0.id, $0.citazioni) }, uniquingKeysWith: max)
            riporto = [:]
            for (id, n) in contate where n > presenti[id] ?? 0 { riporto[id] = n - (presenti[id] ?? 0) }
            fineRiporto = ora.addingTimeInterval(5)
            contate = [:]
        }
    }

    /// Un nome in arrivo dai sottotitoli, al momento giusto.
    public mutating func annuncia(_ t: Trovato, ora: Date) {
        aggiorna(ora)
        cita(t, ora)
    }

    /// Fa scadere la scheda e fa entrare chi aspetta. Va chiamata spesso, anche senza testo nuovo.
    public mutating func aggiorna(_ ora: Date) {
        if let s = scheda, !preferenze.fissa, ora.timeIntervalSince(s.inizio) >= preferenze.durata { scheda = nil }
        if let a = attesa, scheda.map({ ora.timeIntervalSince($0.comparsa) >= preferenze.minimo }) ?? true {
            scheda = Scheda(trovato: a, comparsa: ora, inizio: ora)
            attesa = nil
        }
    }

    /// L'ascolto è ripartito: la frase in corso non verrà più chiusa.
    public mutating func nuovaFrase() {
        contate = [:]
        riporto = [:]
    }

    public mutating func togli(_ id: String) {
        if scheda?.trovato.id == id { scheda = nil }
        if attesa?.id == id { attesa = nil }
        recenti.removeAll { $0.id == id }
    }

    private mutating func cita(_ t: Trovato, _ ora: Date) {
        if t.ambigua && preferenze.incerti == .nascosti { return }
        // Chi è appena stato nominato con certezza non torna "forse"
        let certo = recenti.first { $0.id == t.id && !$0.trovato.ambigua && ora.timeIntervalSince($0.quando) < preferenze.durata }
        let t = t.ambigua ? certo?.trovato ?? t : t
        recenti.removeAll { $0.id == t.id }
        recenti.insert(Recente(trovato: t, quando: ora), at: 0)
        if recenti.count > 12 { recenti.removeLast() }
        if t.ambigua && preferenze.incerti == .piccoli { return }

        if let s = scheda, s.trovato.id == t.id {
            scheda?.trovato = t
            if preferenze.ripetuto == .riparte { scheda?.inizio = ora }
            return
        }
        if t.ambigua {
            if let a = attesa, !a.ambigua { return }
            if let s = scheda, !s.trovato.ambigua, !preferenze.fissa { return }
        }
        attesa = t
        aggiorna(ora)
    }
}
