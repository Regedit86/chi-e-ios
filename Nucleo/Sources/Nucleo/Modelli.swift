import Foundation

public struct Personaggio: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var personaggio: String
    public var attore: String
    public var foto: String
    public var fotoAttore: String
    public var varianti: [String]
    public var variantiAmbigue: [String]
    /// Vuoto nei titoli creati prima della versione 0.2 e nei film: valgono i primi dell'elenco.
    public var principale: Bool?
    public var ignorato: Bool?
    /// "Male" o "Female", quando la fonte lo dice. Serve a capire chi è "Mr. Wyler".
    public var genere: String?

    public init(id: String = "", personaggio: String, attore: String = "", foto: String = "", fotoAttore: String = "",
                varianti: [String] = [], variantiAmbigue: [String] = [], principale: Bool? = nil, genere: String? = nil) {
        self.id = id
        self.personaggio = personaggio
        self.attore = attore
        self.foto = foto
        self.fotoAttore = fotoAttore
        self.varianti = varianti
        self.variantiAmbigue = variantiAmbigue
        self.principale = principale
        self.genere = genere
    }

    /// La foto migliore: il personaggio in scena, altrimenti l'attore.
    public var volto: String { foto.isEmpty ? fotoAttore : foto }
    public var nomi: [String] { varianti + variantiAmbigue }
}

public struct Titolo: Codable, Identifiable, Hashable, Sendable {
    public var slug: String
    public var titolo: String
    public var anno: String
    public var fonte: String
    public var pagina: String
    public var locandina: String
    public var personaggi: [Personaggio]
    public var id: String { slug }

    /// Il cast fisso della serie. Se la fonte non lo dice, i primi 12 dell'elenco.
    public var principali: Set<String> {
        let segnati = personaggi.filter { $0.principale == true }
        return Set((segnati.isEmpty ? Array(personaggi.prefix(12)) : segnati).map { $0.id })
    }

    public init(titolo: String, anno: String, fonte: String, pagina: String, locandina: String, personaggi: [Personaggio]) {
        self.slug = Testo.slug(titolo + " " + anno)
        self.titolo = titolo
        self.anno = anno
        self.fonte = fonte
        self.pagina = pagina
        self.locandina = locandina
        self.personaggi = personaggi
    }
}

public enum Testo {
    public static func senzaAccenti(_ t: String) -> String {
        t.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    }

    public static func slug(_ t: String) -> String {
        var esito = ""
        for c in senzaAccenti(t) {
            if c.isASCII && (c.isLetter || c.isNumber) { esito.append(c) } else if !esito.hasSuffix("-") { esito.append("-") }
        }
        let pulito = String(esito.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(60))
        return pulito.isEmpty ? "titolo" : pulito
    }

    static func regex(_ modello: String, maiuscoleIndifferenti: Bool = false) -> NSRegularExpression {
        var opzioni: NSRegularExpression.Options = []
        if maiuscoleIndifferenti { opzioni.insert(.caseInsensitive) }
        return try! NSRegularExpression(pattern: modello, options: opzioni)
    }

    static func sostituisci(_ t: String, _ modello: String, con nuovo: String, maiuscoleIndifferenti: Bool = false) -> String {
        regex(modello, maiuscoleIndifferenti: maiuscoleIndifferenti)
            .stringByReplacingMatches(in: t, options: [], range: NSRange(t.startIndex..., in: t), withTemplate: nuovo)
    }

    static func contiene(_ t: String, _ modello: String, maiuscoleIndifferenti: Bool = false) -> Bool {
        regex(modello, maiuscoleIndifferenti: maiuscoleIndifferenti)
            .firstMatch(in: t, options: [], range: NSRange(t.startIndex..., in: t)) != nil
    }

    /// Il primo gruppo di ogni corrispondenza.
    static func gruppi(_ t: String, _ modello: String) -> [String] {
        regex(modello).matches(in: t, options: [], range: NSRange(t.startIndex..., in: t)).compactMap { m in
            Range(m.range(at: 1), in: t).map { String(t[$0]) }
        }
    }
}
