import Foundation

/// Dal nome di un personaggio ricava le parole con cui può essere nominato.
public enum Varianti {
    private static let generici = "^(se stess\\p{L}|himself|herself|themselves|vari\\p{L}*|narrat\\p{L}+|voce(?!\\p{L}).*|il |lo |la |l['’]|i |gli |le |un |una |uno |the |a )"
    private static let junior: Set<String> = ["jr", "junior"]
    private static let suffissi: Set<String> = ["jr", "junior", "sr", "ii", "iii"]

    /// Dr. Dale "Barbie" Barbara / Neo -> nome intero, nome, cognome, soprannomi.
    public static func di(_ nome: String) -> [String] {
        var esito: [String] = []
        let pulito = Testo.sostituisci(nome, "\\([^)]*\\)|\\b(?:Vice|Prime|First) (?:President|Minister|Lady)\\b", con: "")
            .trimmingCharacters(in: .whitespaces)
        for pezzo in Testo.sostituisci(pulito, "\\s*/\\s*|\\s+alias\\s+", con: "\n").components(separatedBy: "\n") {
            if pezzo.isEmpty || Testo.contiene(pezzo, generici, maiuscoleIndifferenti: true) || !Testo.contiene(pezzo, "\\p{Lu}") { continue }
            let soprannomi = Testo.gruppi(pezzo, "[\"“«']([^\"”»']{2,})[\"”»'](?=\\s|$)")
            let base = Testo.sostituisci(pezzo, "(^|\\s)[\"“«'][^\"”»']{2,}[\"”»'](?=\\s|$)", con: "$1 ")
            var parole = base.split(whereSeparator: { $0.isWhitespace }).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,")) }
            while parole.count > 1, Vocabolario.onorifici.contains(Testo.senzaAccenti(parole[0])) { parole.removeFirst() }
            let figlio = parole.count > 1 && junior.contains(Testo.senzaAccenti(parole[parole.count - 1]))
            while parole.count > 1, suffissi.contains(Testo.senzaAccenti(parole[parole.count - 1])) { parole.removeLast() }
            guard let ultima = parole.last else { continue }
            let intero = parole.joined(separator: " ")
            if figlio {                             // "Walter" da solo indica il padre
                esito += [intero + " Junior", "Junior", ultima] + soprannomi
                continue
            }
            esito.append(intero)
            if parole.count > 1 {
                // cognomi con particella: "Van der Berg", "De Luca"
                let i = (1..<(parole.count - 1)).first { Vocabolario.particelle.contains(Testo.senzaAccenti(parole[$0])) } ?? parole.count - 1
                esito += [parole[0], parole[i...].joined(separator: " ")]
            }
            esito += soprannomi
        }
        return unici(esito).filter { $0.count > 1 && !Vocabolario.onorifici.contains(Testo.senzaAccenti($0)) }
    }

    /// I nomi condivisi da più personaggi, per esempio il cognome di famiglia, diventano ambigui.
    public static func assegna(_ personaggi: [Personaggio]) -> [Personaggio] {
        let propri = personaggi.map { di($0.personaggio) }
        var usi: [String: Int] = [:]
        for v in propri.joined() { usi[Testo.senzaAccenti(v), default: 0] += 1 }
        let diminutivi = propri.map { vs -> [String] in
            guard vs.count > 1 else { return [] }
            return (Vocabolario.diminutivi[Testo.senzaAccenti(vs[1])] ?? []).filter { usi[Testo.senzaAccenti($0)] == nil }
        }
        var usiDiminutivi: [String: Int] = [:]
        for d in diminutivi.joined() { usiDiminutivi[d, default: 0] += 1 }
        return personaggi.enumerated().map { i, originale in
            var p = originale
            p.varianti = propri[i].filter { usi[Testo.senzaAccenti($0)] == 1 } + diminutivi[i].filter { usiDiminutivi[$0] == 1 }
            p.variantiAmbigue = propri[i].filter { (usi[Testo.senzaAccenti($0)] ?? 0) > 1 }
            return p
        }
    }

    /// Unisce i doppioni (stesso personaggio, attori diversi), assegna identificativi e varianti.
    public static func prepara(_ grezzi: [Personaggio], massimo: Int = 36) -> [Personaggio] {
        var unici: [Personaggio] = []
        var posizione: [String: Int] = [:]
        for p in grezzi {
            let chiave = Testo.senzaAccenti(p.personaggio)
            if let i = posizione[chiave] {
                if !unici[i].attore.components(separatedBy: ", ").contains(p.attore) { unici[i].attore += ", " + p.attore }
            } else if unici.count < massimo {
                posizione[chiave] = unici.count
                unici.append(p)
            }
        }
        for i in unici.indices {
            let numero = i + 1
            unici[i].id = (numero < 10 ? "0" : "") + "\(numero)-" + String(Testo.slug(unici[i].personaggio).prefix(40))
        }
        return assegna(unici)
    }

    static func unici(_ v: [String]) -> [String] {
        var visti: Set<String> = []
        return v.filter { visti.insert($0).inserted }
    }
}
