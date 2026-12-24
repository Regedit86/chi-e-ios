import Foundation

/// Legge il cast dal template delle pagine dei film di Wikipedia.
public enum Wikitesto {
    public struct Riga: Equatable, Sendable {
        public let attore: String
        public let pagina: String?
        public let personaggio: String
    }

    /// Valore di un parametro di un template, rispettando {{ }} e [[ ]] annidati.
    public static func parametro(_ testo: String, modelli: [String], nome: String) -> String {
        let r = Testo.regex("\\{\\{\\s*(?:\(modelli.joined(separator: "|")))\\s*(?=[|\\n])", maiuscoleIndifferenti: true)
        guard let m = r.firstMatch(in: testo, options: [], range: NSRange(testo.startIndex..., in: testo)),
              let trovato = Range(m.range, in: testo) else { return "" }
        let t = Array(testo[trovato.upperBound...])
        var livello = 0, i = 0
        var inizio: Int?
        var pezzi: [String] = []
        while i < t.count {
            let due = i + 1 < t.count ? String(t[i...(i + 1)]) : ""
            if due == "{{" || due == "[[" { livello += 1; i += 2; continue }
            if due == "}}" || due == "]]" {
                if due == "}}" && livello == 0 { break }
                livello -= 1; i += 2; continue
            }
            if t[i] == "|" && livello == 0 {
                if let da = inizio { pezzi.append(String(t[da..<i])) }
                inizio = i + 1
            }
            i += 1
        }
        if let da = inizio, da <= i { pezzi.append(String(t[da..<min(i, t.count)])) }
        for p in pezzi {
            guard let uguale = p.firstIndex(of: "=") else { continue }
            if p[..<uguale].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == nome { return String(p[p.index(after: uguale)...]) }
        }
        return ""
    }

    /// Dalle righe "*[[Attore]]: Personaggio" ricava attore, pagina dell'attore e personaggio.
    public static func cast(_ wikitesto: String) -> [Riga] {
        var t = Testo.sostituisci(wikitesto, "<!--[\\s\\S]*?-->|<ref[^>]*/>|<ref[\\s\\S]*?</ref>", con: "", maiuscoleIndifferenti: true)
        while true {
            let nuovo = Testo.sostituisci(t, "\\{\\{[^{}]*\\}\\}", con: "")
            if nuovo == t { break }
            t = nuovo
        }
        t = Testo.sostituisci(t, "<[^>]+>", con: " ")
        t = Testo.sostituisci(t, "'{2,3}", con: "").replacingOccurrences(of: "&nbsp;", with: " ")
        return t.components(separatedBy: .newlines).compactMap { grezza in
            let r = grezza.trimmingCharacters(in: .whitespaces)
            guard r.hasPrefix("*") else { return nil }
            let piana = Testo.sostituisci(r.trimmingCharacters(in: CharacterSet(charactersIn: "* ")), "\\[\\[(?:[^\\]|]*\\|)?([^\\]]*)\\]\\]", con: "$1")
            guard let duePunti = piana.firstIndex(of: ":") else { return nil }
            let attore = piana[..<duePunti].trimmingCharacters(in: .whitespaces)
            let ruolo = Testo.sostituisci(String(piana[piana.index(after: duePunti)...]), "\\([^)]*\\)", con: "")
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ;,."))
            guard !attore.isEmpty, !ruolo.isEmpty else { return nil }
            var pagina: String?
            if let link = r.range(of: "[["), let primi = r.firstIndex(of: ":"), link.lowerBound < primi {
                pagina = Testo.gruppi(r, "\\[\\[([^\\]|]+)").first?.trimmingCharacters(in: .whitespaces)
            }
            return Riga(attore: attore, pagina: pagina, personaggio: ruolo)
        }
    }
}
