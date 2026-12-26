import Foundation

public enum Regola: Int, Sendable {
    case somiglianza = 1, suono, esatto

    public var descrizione: String {
        switch self {
        case .somiglianza: return "somiglianza"
        case .suono: return "suono"
        case .esatto: return "esatto"
        }
    }
}

public struct Trovato: Hashable, Sendable {
    public let id: String
    public let regola: Regola
    public internal(set) var ambigua: Bool
    public let sentito: String
    /// Posizioni in caratteri dentro il testo.
    public let inizio: Int
    public let fine: Int
    let parole: Int
    /// Quante volte il personaggio è nominato nel testo.
    public internal(set) var citazioni = 1
    public internal(set) var daSottotitoli = false

    /// Lo stesso nome, ma non più sicuro.
    public var incerto: Trovato { var t = self; t.ambigua = true; return t }
}

/// Cerca i personaggi nominati in una frase. Stessa logica di prova_nomi.py e nomi.js.
public final class RicercaNomi {
    static let soglia = 0.80
    static let sogliaPermissiva = 0.70

    private struct Voce {
        let id: String
        let parole: [String]
        let unita: String
        let chiavi: [[Character]]
        let condivisa: Bool
    }

    private let voci: [Voce]
    private let vocabolario: Set<String>

    public init(personaggi: [Personaggio], vocabolario: Set<String> = Vocabolario.italiano) {
        self.vocabolario = vocabolario
        voci = personaggi.flatMap { p -> [Voce] in
            let certe = p.varianti.map { ($0, false) }
            let ambigue = p.variantiAmbigue.map { ($0, true) }
            return (certe + ambigue).compactMap { nome, condivisa -> Voce? in
                let parole = RicercaNomi.segni(Array(nome)).map { $0.normale }
                guard !parole.isEmpty else { return nil }
                let unita = parole.joined()
                return Voce(id: p.id, parole: parole, unita: unita, chiavi: RicercaNomi.suoni(unita), condivisa: condivisa)
            }
        }
    }

    struct Segno {
        let inizio: Int
        let fine: Int
        let originale: String
        let normale: String
    }

    static func segni(_ t: [Character]) -> [Segno] {
        var esito: [Segno] = []
        var i = 0
        while i < t.count {
            guard t[i].isLetter || t[i].isNumber else { i += 1; continue }
            var j = i
            while j < t.count && (t[j].isLetter || t[j].isNumber) { j += 1 }
            let parola = String(t[i..<j])
            esito.append(Segno(inizio: i, fine: j, originale: parola, normale: Testo.senzaAccenti(parola)))
            i = j
        }
        return esito
    }

    private static let regoleSuono: [(String, String)] = [
        ("michael", "maicol"), ("ph", "f"), ("sh", "sc"), ("ck", "c"), ("k", "c"), ("ch", "c"), ("j", "g"), ("y", "i"),
        ("w", "u"), ("th", "t"), ("ee", "i"), ("oo", "u"), ("x", "cs"), ("h", "")
    ]

    /// Chiave approssimata: come un nome inglese suona a un orecchio italiano.
    static func suono(_ parola: String) -> [Character] {
        var p = parola
        for (a, b) in regoleSuono { p = p.replacingOccurrences(of: a, with: b) }
        var esito: [Character] = []
        for c in p where esito.last != c { esito.append(c) }
        return esito
    }

    /// Il nome com'e' scritto e come si pronuncia in inglese: Kate -> Keit.
    static func suoni(_ p: String) -> [[Character]] {
        var esito = [suono(p)]
        let c = Array(p)
        let n = c.count
        let lunghe: [Character: String] = ["a": "ei", "i": "ai", "o": "ou"]
        if n >= 3, c[n - 1] == "e", !"aeiouy".contains(c[n - 2]), let lunga = lunghe[c[n - 3]],
           n == 3 || !"aeiou".contains(c[n - 4]) {
            esito.append(suono(String(c[0..<(n - 3)]) + lunga + String(c[n - 2])))
        }
        return esito
    }

    private static func comune(_ a: ArraySlice<Character>, _ b: ArraySlice<Character>) -> Int {
        var massimo = 0, x = a.startIndex, y = b.startIndex
        for i in a.indices {
            for j in b.indices {
                var k = 0
                while i + k < a.endIndex, j + k < b.endIndex, a[i + k] == b[j + k] { k += 1 }
                if k > massimo { massimo = k; x = i; y = j }
            }
        }
        guard massimo > 0 else { return 0 }
        return massimo + comune(a[a.startIndex..<x], b[b.startIndex..<y])
            + comune(a[(x + massimo)..<a.endIndex], b[(y + massimo)..<b.endIndex])
    }

    static func somiglianza(_ a: [Character], _ b: [Character]) -> Double {
        let totale = a.count + b.count
        return totale == 0 ? 0 : 2 * Double(comune(a[...], b[...])) / Double(totale)
    }

    /// - Parameters:
    ///   - provvisorio: sul testo non ancora definitivo valgono solo i nomi esatti e certi.
    ///   - precisione: `severa` esclude i nomi solo somiglianti, `permissiva` ne accetta di più. `normale` è la regola comune alle tre versioni.
    ///   - scritto: per i sottotitoli, dove i nomi sono scritti giusti: solo quelli esatti, compresi i condivisi.
    ///   - comuni: altre parole che valgono come nome solo se scritte come un nome proprio.
    public func cerca(_ testo: String, provvisorio: Bool = false, precisione: Preferenze.Precisione = .normale,
                      scritto: Bool = false, comuni: Set<String> = []) -> [Trovato] {
        let soglia = precisione == .permissiva ? RicercaNomi.sogliaPermissiva : RicercaNomi.soglia
        let minimo = precisione == .permissiva ? 3 : 4
        let caratteri = Array(testo)
        let s = RicercaNomi.segni(caratteri)
        let parole = s.map { $0.normale }
        let fineFrase: Set<Character> = [".", "!", "?", "…"]
        let vocativo: Set<Character> = [",", "!", "?", "."]

        func maiuscola(_ i: Int) -> Bool { s[i].originale.first?.isUppercase ?? false }
        func apre(_ i: Int) -> Bool { i == 0 || caratteri[s[i - 1].fine..<s[i].inizio].contains { fineFrase.contains($0) } }
        // Per parole come "rosa" o "sara": vero solo se sono scritte come un nome proprio
        func nomeProprio(_ i: Int) -> Bool {
            guard maiuscola(i), s[i].originale.lowercased() == parole[i] else { return false }
            if !apre(i) { return true }
            guard let dopo = caratteri[s[i].fine...].first(where: { !$0.isWhitespace }) else { return false }
            return vocativo.contains(dopo)
        }

        // Parole gia' spiegate da una variante certa piu' lunga: "signor Rossi" non vale anche come "Rossi"
        var coperte: [Int: String] = [:]
        for v in voci where !v.condivisa && v.parole.count > 1 && v.parole.count <= parole.count {
            for i in 0...(parole.count - v.parole.count) where Array(parole[i..<(i + v.parole.count)]) == v.parole {
                for k in i..<(i + v.parole.count) { coperte[k] = v.id }
            }
        }

        var trovati: [String: Trovato] = [:]
        var dove: [String: Set<Int>] = [:]
        for v in voci where v.parole.count <= parole.count {
            let n = v.parole.count
            for i in 0...(parole.count - n) {
                if (i..<(i + n)).contains(where: { coperte[$0] != nil && coperte[$0] != v.id }) { continue }
                let pezzo = Array(parole[i..<(i + n)])
                let regola: Regola
                var ambigua = v.condivisa
                if pezzo == v.parole {
                    if n == 1, Vocabolario.comuni.contains(pezzo[0]) || comuni.contains(pezzo[0]), !nomeProprio(i) { continue }
                    regola = .esatto
                } else if scritto || v.unita.count <= 2 || v.condivisa || pezzo.allSatisfy({ vocabolario.contains($0) }) {
                    continue
                } else {
                    let u = pezzo.joined(), chiave = RicercaNomi.suono(u)
                    if v.chiavi.contains(chiave), precisione != .severa || maiuscola(i) {
                        regola = .suono
                    } else if precisione != .severa, v.unita.count > minimo, u.first == v.unita.first,
                              v.chiavi.contains(where: { RicercaNomi.somiglianza(chiave, $0) >= soglia }) {
                        regola = .somiglianza
                        ambigua = !maiuscola(i)
                    } else {
                        continue
                    }
                }
                if provvisorio && (ambigua || regola != .esatto) { continue }
                dove[v.id, default: []].formUnion(i..<(i + n))
                let nuovo = Trovato(id: v.id, regola: regola, ambigua: ambigua,
                                    sentito: String(caratteri[s[i].inizio..<s[i + n - 1].fine]),
                                    inizio: s[i].inizio, fine: s[i + n - 1].fine, parole: n)
                if let vecchio = trovati[v.id], !RicercaNomi.migliore(nuovo, di: vecchio) { continue }
                trovati[v.id] = nuovo
            }
        }
        // "Kate Wyler" è una citazione sola anche se valgono pure "Kate" e "Wyler"
        for (id, posti) in dove { trovati[id]?.citazioni = posti.filter { !posti.contains($0 - 1) }.count }
        return trovati.values.sorted { ($0.inizio, $0.id) < ($1.inizio, $1.id) }
    }

    private static func migliore(_ a: Trovato, di b: Trovato) -> Bool {
        if a.ambigua != b.ambigua { return !a.ambigua }
        if a.regola != b.regola { return a.regola.rawValue > b.regola.rawValue }
        return a.parole > b.parole
    }
}
