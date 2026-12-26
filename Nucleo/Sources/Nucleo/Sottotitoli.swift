import Foundation

public struct Battuta: Codable, Equatable, Sendable {
    public let inizio: Double
    public let fine: Double
    /// Solo quello che viene detto, senza rumori e senza chi parla.
    public let testo: String
    public var tradotto: String?

    public init(inizio: Double, fine: Double, testo: String, tradotto: String? = nil) {
        self.inizio = inizio
        self.fine = fine
        self.testo = testo
        self.tradotto = tradotto
    }
}

/// I sottotitoli di un film o di una puntata, conservati solo sul telefono.
public struct Copione: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var nome: String
    public var lingua: String
    public var fonte: String
    public var battute: [Battuta]

    public init(id: String, nome: String, lingua: String, fonte: String, battute: [Battuta]) {
        self.id = id
        self.nome = nome
        self.lingua = lingua
        self.fonte = fonte
        self.battute = battute
    }

    public var italiano: Bool { lingua == "it" }
    /// Vero quando c'è il testo italiano da confrontare con il doppiaggio.
    public var pronto: Bool { italiano || (!battute.isEmpty && battute.allSatisfy { $0.tradotto != nil }) }
    func detto(_ b: Battuta) -> String { italiano ? b.testo : b.tradotto ?? "" }

    // MARK: lettura

    /// Legge un file .srt. Restituisce un elenco vuoto se non lo è.
    public static func leggi(_ dati: Data) -> [Battuta] {
        let testo: String?
        if dati.starts(with: [0xFF, 0xFE]) || dati.starts(with: [0xFE, 0xFF]) {
            testo = String(data: dati, encoding: .utf16)
        } else {
            testo = String(data: dati, encoding: .utf8) ?? String(data: dati, encoding: .windowsCP1252) ?? String(data: dati, encoding: .isoLatin1)
        }
        return leggi(testo ?? "")
    }

    public static func leggi(_ srt: String) -> [Battuta] {
        let righe = srt.replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var esito: [Battuta] = [], i = 0
        while i < righe.count {
            guard let (a, z) = tempi(righe[i]) else { i += 1; continue }
            i += 1
            var testo: [String] = []
            while i < righe.count, !righe[i].trimmingCharacters(in: .whitespaces).isEmpty, tempi(righe[i]) == nil {
                testo.append(righe[i])
                i += 1
            }
            let detto = parlato(testo.joined(separator: "\n"))
            if z > a, !detto.isEmpty { esito.append(Battuta(inizio: a, fine: z, testo: detto)) }
        }
        return esito.sorted { $0.inizio < $1.inizio }
    }

    private static func tempi(_ riga: String) -> (Double, Double)? {
        guard riga.contains("-->") else { return nil }
        let parti = riga.components(separatedBy: "-->")
        guard parti.count == 2, let a = secondi(parti[0]), let z = secondi(parti[1]) else { return nil }
        return (a, z)
    }

    private static func secondi(_ t: String) -> Double? {
        guard let primo = t.split(separator: " ").first else { return nil }
        let n = primo.replacingOccurrences(of: ",", with: ".").split(separator: ":").map { Double($0) }
        guard n.count == 3, let h = n[0], let m = n[1], let s = n[2] else { return nil }
        return h * 3600 + m * 60 + s
    }

    /// Toglie rumori, musica, formattazione, chi parla e pubblicità dei siti.
    static func parlato(_ t: String) -> String {
        var s = Testo.sostituisci(t, "<[^>]+>|\\{[^}]*\\}", con: "")
        if Testo.contiene(s, "opensubtitles|www\\.|https?://|sottotitoli (di|a cura)|subtitles? by|synced", maiuscoleIndifferenti: true) { return "" }
        s = Testo.sostituisci(s, "\\[[^\\]]*\\]|\\([^)]*\\)|[♪♫#][^♪♫#]*[♪♫#]?", con: " ")
        s = Testo.sostituisci(s, "(^|\\n|- ?)\\s*\\p{Lu}[\\p{Lu} .'0-9]+:", con: "$1")
        s = Testo.sostituisci(s, "(^|\\n)\\s*[-–—]+\\s*", con: "$1")
        s = Testo.sostituisci(s, "\\s+", con: " ").trimmingCharacters(in: .whitespaces)
        return s.contains { $0.isLetter || $0.isNumber } ? s : ""
    }

    // MARK: nomi

    /// Parole inglesi che sono anche nomi: contano solo se scritte come un nome proprio.
    private static let comuniInglesi: Set<String> = [
        "will", "bill", "grace", "post", "park", "mark", "rose", "faith", "hope", "joy", "may", "june", "april", "august", "art", "chase",
        "hunter", "frank", "rich", "pat", "sue", "drew", "dean", "miles", "victor", "violet", "ivy", "lily", "daisy", "ruby", "pearl", "penny",
        "candy", "holly", "robin", "jack", "john", "nick", "rob", "don", "guy", "max", "ray", "cliff", "brook", "sandy", "angel", "christian",
        "destiny", "harmony", "charity", "justice", "major", "judge", "king", "queen", "prince", "duke", "earl", "young", "long", "short", "good",
        "best", "black", "white", "green", "brown", "gray", "grey", "stone", "wood", "woods", "banks", "bush", "hill", "house", "church", "bishop",
        "pope", "knight", "price", "cook", "baker", "fisher", "mason", "carter", "walker", "driver", "porter", "page", "bell", "ford", "wells",
        "rivers", "fields", "winter", "summer", "autumn", "day", "love", "power", "case", "chance", "trip", "colt", "wolf", "fox", "crane", "swan"
    ]

    /// Chi viene nominato, e a quale secondo.
    public func citazioni(_ personaggi: [Personaggio]) -> [Citazione] {
        let ricerca = RicercaNomi(personaggi: personaggi)
        let genere = Dictionary(personaggi.compactMap { p in p.genere.map { (p.id, $0) } }, uniquingKeysWith: { a, _ in a })
        var esito: [Citazione] = []
        for b in battute {
            let originali = nomi(b.testo, b, ricerca, genere, comuni: italiano ? [] : Copione.comuniInglesi)
            esito += originali
            // Nomi che l'utente ha aggiunto in italiano, come "primo ministro"
            if !italiano, let tradotto = b.tradotto {
                let gia = Set(originali.map { $0.trovato.id })
                esito += nomi(tradotto, b, ricerca, genere, comuni: []).filter { !$0.trovato.ambigua && !gia.contains($0.trovato.id) }
            }
        }
        return esito.sorted { $0.quando < $1.quando }
    }

    private func nomi(_ testo: String, _ b: Battuta, _ ricerca: RicercaNomi, _ genere: [String: String], comuni: Set<String>) -> [Citazione] {
        let caratteri = Array(testo)
        var trovati = ricerca.cerca(testo, scritto: true, comuni: comuni)
        // "Mr. Wyler" e "Mrs. Trowbridge" dicono di chi si parla anche quando il cognome è condiviso
        for i in trovati.indices where trovati[i].ambigua {
            guard let chi = Copione.genere(prima: String(caratteri[..<trovati[i].inizio])) else { continue }
            // "Mrs." esclude gli uomini. Chi non ha un genere noto resta in gioco solo se non c'è di meglio
            let qui = trovati.filter { $0.inizio == trovati[i].inizio }
            let sicuri = qui.filter { genere[$0.id] == chi }
            let adatti = sicuri.isEmpty ? qui.filter { genere[$0.id] == nil } : sicuri
            if adatti.count == 1, adatti[0].id == trovati[i].id { trovati[i].ambigua = false }
        }
        let certi = Set(trovati.filter { !$0.ambigua }.map { $0.inizio })
        return trovati.filter { !($0.ambigua && certi.contains($0.inizio)) }.map {
            var t = $0
            t.daSottotitoli = true
            let quota = Double(t.inizio) / Double(max(caratteri.count, 1))
            return Citazione(quando: b.inizio + (b.fine - b.inizio) * quota, trovato: t)
        }
    }

    private static func genere(prima: String) -> String? {
        guard let parola = Testo.senzaAccenti(prima).split(whereSeparator: { !$0.isLetter }).last else { return nil }
        switch parola {
        case "mr", "mister", "sir", "signor": return "Male"
        case "mrs", "ms", "miss", "madam", "lady", "signora", "signorina", "ambasciatrice": return "Female"
        default: return nil
        }
    }
}

public struct Citazione: Equatable, Sendable {
    public let quando: Double
    public let trovato: Trovato
}
