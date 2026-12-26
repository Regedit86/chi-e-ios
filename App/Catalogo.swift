import Foundation
import Nucleo

struct Risultato: Identifiable, Sendable {
    enum Fonte: Sendable { case tvmaze, wikipedia }
    let fonte: Fonte
    let numero: Int
    let titolo: String
    let dettaglio: String
    let immagine: String
    var id: String { "\(fonte)-\(numero)" }
}

struct ErroreCatalogo: LocalizedError {
    let testo: String
    var errorDescription: String? { testo }
}

/// Serie da TVmaze, film da Wikipedia in italiano. Entrambe le fonti sono CC BY-SA 4.0.
enum Catalogo {
    private static let massimoStagioni = 12
    private static let minimoPuntate = 3

    // MARK: rete

    private static func leggi<T: Decodable>(_ tipo: T.Type, _ base: String, _ parametri: [String: String] = [:]) async throws -> T {
        var c = URLComponents(string: base)!
        if !parametri.isEmpty { c.queryItems = parametri.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        // URLComponents lascia il "+" com'è, ma i siti lo leggono come spazio
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = c.url else { throw ErroreCatalogo(testo: "Indirizzo non valido.") }
        var richiesta = URLRequest(url: url, timeoutInterval: 20)
        richiesta.setValue("DiChiParlano/0.3 (app iOS per uso personale)", forHTTPHeaderField: "User-Agent")
        for tentativo in 1...4 {
            let (dati, risposta) = try await URLSession.shared.data(for: richiesta)
            let codice = (risposta as? HTTPURLResponse)?.statusCode ?? 0
            if codice == 200 { return try JSONDecoder().decode(T.self, from: dati) }
            guard [429, 500, 502, 503].contains(codice), tentativo < 4 else {
                throw ErroreCatalogo(testo: "\(url.host ?? "Il sito") ha risposto \(codice).")
            }
            try await Task.sleep(for: .seconds(2 * tentativo))
        }
        throw ErroreCatalogo(testo: "Nessuna risposta.")
    }

    // MARK: TVmaze

    private struct Immagine: Decodable { let medium: String? }
    private struct Rete: Decodable { let name: String? }
    private struct Serie: Decodable {
        let id: Int
        let name: String
        let premiered: String?
        let url: String?
        let image: Immagine?
        let network: Rete?
        let webChannel: Rete?
        var anno: String { String((premiered ?? "").prefix(4)) }
    }
    private struct Trovata: Decodable { let show: Serie }
    private struct Voce: Decodable { let id: Int; let name: String; let image: Immagine?; let gender: String? }
    private struct Parte: Decodable {
        let person: Voce
        let character: Voce
        let seStesso: Bool?
        enum CodingKeys: String, CodingKey { case person, character, seStesso = "self" }
    }
    private struct Stagione: Decodable { let id: Int }
    private struct Puntata: Decodable {
        struct Ospiti: Decodable { let guestcast: [Parte]? }
        let _embedded: Ospiti?
    }

    private static func personaggio(_ p: Parte, principale: Bool) -> Personaggio {
        Personaggio(personaggio: p.seStesso == true ? p.person.name : p.character.name, attore: p.person.name,
                    foto: p.character.image?.medium ?? "", fotoAttore: p.person.image?.medium ?? "", principale: principale, genere: p.person.gender)
    }

    private static func serie(_ q: String) async throws -> [Risultato] {
        try await leggi([Trovata].self, "https://api.tvmaze.com/search/shows", ["q": q]).prefix(6).map { r in
            let s = r.show
            let dettagli = ["Serie TV", s.anno, (s.network ?? s.webChannel)?.name ?? ""].filter { !$0.isEmpty }
            return Risultato(fonte: .tvmaze, numero: s.id, titolo: s.name, dettaglio: dettagli.joined(separator: " · "), immagine: s.image?.medium ?? "")
        }
    }

    private static func creaSerie(_ id: Int, avviso: @MainActor (String) -> Void) async throws -> Titolo {
        let base = "https://api.tvmaze.com/shows/\(id)"
        let s = try await leggi(Serie.self, base)
        let fissi = try await leggi([Parte].self, base + "/cast")
        await avviso("Cerco i personaggi ricorrenti")
        var conta: [String: (parte: Parte, volte: Int, ordine: Int)] = [:]
        do {
            for st in try await leggi([Stagione].self, base + "/seasons").prefix(massimoStagioni) {
                for ep in try await leggi([Puntata].self, "https://api.tvmaze.com/seasons/\(st.id)/episodes", ["embed": "guestcast"]) {
                    for p in ep._embedded?.guestcast ?? [] {
                        let chiave = "\(p.person.id)-\(p.character.id)"
                        var voce = conta[chiave] ?? (parte: p, volte: 0, ordine: conta.count)
                        voce.volte += 1
                        conta[chiave] = voce
                    }
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            print("Personaggi ricorrenti incompleti:", error)
        }
        let ricorrenti = conta.values.filter { $0.volte >= minimoPuntate }
            .sorted { $0.volte != $1.volte ? $0.volte > $1.volte : $0.ordine < $1.ordine }.map { $0.parte }
        return try finisci(s.name, s.anno, "TVmaze", s.url ?? "https://www.tvmaze.com/shows/\(id)", s.image?.medium ?? "",
                          fissi.map { personaggio($0, principale: true) } + ricorrenti.map { personaggio($0, principale: false) })
    }

    // MARK: Wikipedia

    private struct Wiki: Decodable {
        struct Coppia: Decodable { let from: String; let to: String }
        struct Miniatura: Decodable { let source: String }
        struct Pagina: Decodable {
            let pageid: Int?
            let title: String
            let index: Int?
            let description: String?
            let thumbnail: Miniatura?
            let pageprops: [String: String]?
        }
        struct Elenco: Decodable { let pages: [Pagina]?; let normalized: [Coppia]?; let redirects: [Coppia]? }
        struct Analisi: Decodable { let title: String; let wikitext: String }
        let query: Elenco?
        let parse: Analisi?
    }

    private static func wiki(_ p: [String: String]) async throws -> Wiki {
        var tutti = ["format": "json", "formatversion": "2", "action": "query"]
        tutti.merge(p) { _, nuovo in nuovo }
        return try await leggi(Wiki.self, "https://it.wikipedia.org/w/api.php", tutti)
    }

    private static func senzaParentesi(_ t: String) -> String {
        guard t.hasSuffix(")"), let i = t.range(of: " (", options: .backwards) else { return t }
        return String(t[..<i.lowerBound])
    }

    private static func pagine(_ q: String, modello: String, tipo: String) async throws -> [Risultato] {
        let d = try await wiki(["generator": "search", "gsrsearch": "\(q) hastemplate:\(modello)", "gsrlimit": "6", "prop": "description"])
        return (d.query?.pages ?? []).sorted { ($0.index ?? 99) < ($1.index ?? 99) }.compactMap { p in
            guard let id = p.pageid else { return nil }
            let dettagli = [tipo, p.description ?? ""].filter { !$0.isEmpty }
            return Risultato(fonte: .wikipedia, numero: id, titolo: senzaParentesi(p.title), dettaglio: dettagli.joined(separator: " · "), immagine: "")
        }
    }

    private static func creaFilm(_ id: Int, avviso: @MainActor (String) -> Void) async throws -> Titolo {
        guard let p = try await wiki(["action": "parse", "pageid": "\(id)", "prop": "wikitext"]).parse else {
            throw ErroreCatalogo(testo: "Pagina non trovata.")
        }
        let righe = Wikitesto.cast(Wikitesto.parametro(p.wikitext, modelli: ["Film", "FictionTV"], nome: "attori")).prefix(36)
        await avviso("Cerco le foto degli attori")
        var foto: [String: String] = [:]
        let attori = Array(Set(righe.compactMap { $0.pagina }))
        if !attori.isEmpty {
            let q = try await wiki(["titles": attori.joined(separator: "|"), "redirects": "1", "prop": "pageimages", "piprop": "thumbnail",
                                    "pithumbsize": "330", "pilimit": "50", "pilicense": "free"]).query
            let porta = Dictionary((q?.normalized ?? []).map { ($0.from, $0.to) }, uniquingKeysWith: { a, _ in a })
            let rinvii = Dictionary((q?.redirects ?? []).map { ($0.from, $0.to) }, uniquingKeysWith: { a, _ in a })
            let trovate = Dictionary((q?.pages ?? []).map { ($0.title, $0.thumbnail?.source ?? "") }, uniquingKeysWith: { a, _ in a })
            for a in attori {
                let t = porta[a] ?? a
                foto[a] = trovate[rinvii[t] ?? t] ?? ""
            }
        }
        let anno = String(Wikitesto.parametro(p.wikitext, modelli: ["Film"], nome: "anno uscita").filter { $0.isNumber }.prefix(4))
        return try finisci(senzaParentesi(p.title), anno, "Wikipedia", "https://it.wikipedia.org/?curid=\(id)", "", righe.map {
            Personaggio(personaggio: $0.personaggio, attore: $0.attore, fotoAttore: $0.pagina.flatMap { foto[$0] } ?? "")
        })
    }

    // MARK: puntate e codice IMDb

    private struct Riferimenti: Decodable {
        struct Codici: Decodable { let imdb: String? }
        let externals: Codici?
    }
    private struct Uscita: Decodable { let season: Int; let number: Int?; let name: String? }
    private struct Fatti: Decodable {
        struct Fatto: Decodable {
            struct Dato: Decodable { struct Valore: Decodable { let value: String }; let datavalue: Valore? }
            let mainsnak: Dato
        }
        let claims: [String: [Fatto]]
    }

    /// Il numero nella pagina della fonte: .../shows/123/nome oppure ...?curid=123
    private static func numero(_ t: Titolo) throws -> Int {
        let pezzi = t.pagina.components(separatedBy: t.fonte == "TVmaze" ? "/shows/" : "curid=")
        guard pezzi.count > 1, let n = Int(pezzi[1].prefix { $0.isNumber }) else { throw ErroreCatalogo(testo: "Titolo senza riferimento alla fonte.") }
        return n
    }

    static func puntate(_ t: Titolo) async throws -> [Episodio] {
        try await leggi([Uscita].self, "https://api.tvmaze.com/shows/\(numero(t))/episodes").compactMap { u in
            u.number.map { Episodio(stagione: u.season, numero: $0, nome: u.name ?? "") }
        }
    }

    /// Genere degli attori fissi, per i titoli salvati prima della versione 0.3.
    static func generi(_ t: Titolo) async throws -> [String: String] {
        guard t.fonte == "TVmaze" else { return [:] }
        let parti = try await leggi([Parte].self, "https://api.tvmaze.com/shows/\(numero(t))/cast")
        return Dictionary(parti.compactMap { p in p.person.gender.map { (p.person.name, $0) } }, uniquingKeysWith: { a, _ in a })
    }

    static func imdb(_ t: Titolo) async throws -> Int? {
        let codice: String?
        if t.fonte == "TVmaze" {
            codice = try await leggi(Riferimenti.self, "https://api.tvmaze.com/shows/\(numero(t))").externals?.imdb
        } else {
            let pagine = try await wiki(["pageids": "\(numero(t))", "prop": "pageprops", "ppprop": "wikibase_item"]).query?.pages
            guard let voce = pagine?.first?.pageprops?["wikibase_item"] else { return nil }
            codice = try await leggi(Fatti.self, "https://www.wikidata.org/w/api.php",
                                     ["action": "wbgetclaims", "entity": voce, "property": "P345", "format": "json"]).claims["P345"]?.first?.mainsnak.datavalue?.value
        }
        return codice.flatMap { Int($0.filter { $0.isNumber }) }
    }

    // MARK: uso

    static func cerca(_ q: String) async throws -> [Risultato] {
        async let a = esito { try await serie(q) }
        async let b = esito { try await pagine(q, modello: "Film", tipo: "Film") }
        var serieTrovate = await a
        let film = await b
        if serieTrovate.voci.isEmpty { serieTrovate = await esito { try await pagine(q, modello: "FictionTV", tipo: "Serie TV") } }
        var tutti: [Risultato] = []
        for i in 0..<max(serieTrovate.voci.count, film.voci.count) {
            if i < serieTrovate.voci.count { tutti.append(serieTrovate.voci[i]) }
            if i < film.voci.count { tutti.append(film.voci[i]) }
        }
        if tutti.isEmpty, let problema = serieTrovate.errore ?? film.errore { throw problema }
        let chiave = Testo.senzaAccenti(q)
        let uguali = tutti.filter { Testo.senzaAccenti($0.titolo) == chiave }
        return uguali + tutti.filter { Testo.senzaAccenti($0.titolo) != chiave }
    }

    private struct Esito: Sendable { var voci: [Risultato] = []; var errore: ErroreCatalogo? }

    private static func esito(_ lavoro: @Sendable () async throws -> [Risultato]) async -> Esito {
        do { return Esito(voci: try await lavoro()) } catch { return Esito(errore: ErroreCatalogo(testo: error.localizedDescription)) }
    }

    static func crea(_ r: Risultato, avviso: @MainActor (String) -> Void) async throws -> Titolo {
        await avviso("Cerco il cast")
        switch r.fonte {
        case .tvmaze: return try await creaSerie(r.numero, avviso: avviso)
        case .wikipedia: return try await creaFilm(r.numero, avviso: avviso)
        }
    }

    private static func finisci(_ titolo: String, _ anno: String, _ fonte: String, _ pagina: String, _ locandina: String, _ grezzi: [Personaggio]) throws -> Titolo {
        let pronti = Varianti.prepara(grezzi)
        if pronti.isEmpty { throw ErroreCatalogo(testo: "Nessun personaggio trovato per \(titolo).") }
        return Titolo(titolo: titolo, anno: anno, fonte: fonte, pagina: pagina, locandina: locandina, personaggi: pronti)
    }
}
