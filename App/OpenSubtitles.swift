import Foundation
import Nucleo

struct Episodio: Hashable, Sendable {
    let stagione: Int
    let numero: Int
    let nome: String
    var sigla: String { "S\(stagione) E\(numero)" }
}

struct Versione: Identifiable, Hashable, Sendable {
    let id: Int             // numero del file su OpenSubtitles
    let lingua: String
    let nome: String
    let automatica: Bool    // tradotta da una macchina
    let nonUdenti: Bool
    let scaricati: Int
    let affidabile: Bool

    /// Prima l'italiano vero, poi l'inglese completo, che il telefono sa tradurre.
    var punti: Int {
        var p = lingua == "it" ? 1000 : 500
        if automatica { p -= 700 }
        if lingua != "it" && nonUdenti { p += 60 }
        if affidabile { p += 40 }
        return p + min(scaricati / 100, 50)
    }
}

/// Il servizio per programmi di OpenSubtitles.com. La chiave è personale: la mette l'utente nelle impostazioni.
actor OpenSubtitles {
    static let comune = OpenSubtitles()
    private static let agente = "DiChiParlano v0.4"
    private var gettone: (utente: String, valore: String, casa: String, quando: Date)?

    private struct Risposta: Decodable {
        struct Voce: Decodable {
            struct File: Decodable { let file_id: Int; let file_name: String? }
            struct Dati: Decodable {
                let language: String?
                let download_count: Int?
                let hearing_impaired: Bool?
                let from_trusted: Bool?
                let foreign_parts_only: Bool?
                let ai_translated: Bool?
                let machine_translated: Bool?
                let release: String?
                let files: [File]?
            }
            let attributes: Dati
        }
        let data: [Voce]
    }
    private struct Ingresso: Decodable { let token: String; let base_url: String? }
    private struct Scarico: Decodable { let link: String; let remaining: Int? }
    private struct Messaggio: Decodable { let message: String?; let errors: [String]? }

    private func chiedi<T: Decodable>(_ tipo: T.Type, _ percorso: String, casa: String = "api.opensubtitles.com", parametri: [String: String] = [:],
                                      corpo: [String: Any]? = nil, gettone: String? = nil) async throws -> T {
        let chiave = Portachiavi.leggi(.chiave)
        guard !chiave.isEmpty else { throw ErroreCatalogo(testo: "Manca la chiave di OpenSubtitles. Aggiungila in Impostazioni.") }
        var c = URLComponents(string: "https://\(casa)/api/v1/\(percorso)")
        // Il servizio vuole i parametri in ordine alfabetico, altrimenti rimanda altrove
        if !parametri.isEmpty { c?.queryItems = parametri.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = c?.url else { throw ErroreCatalogo(testo: "Indirizzo non valido.") }
        var r = URLRequest(url: url, timeoutInterval: 25)
        r.setValue(chiave, forHTTPHeaderField: "Api-Key")
        r.setValue(OpenSubtitles.agente, forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let gettone { r.setValue("Bearer " + gettone, forHTTPHeaderField: "Authorization") }
        if let corpo {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: corpo)
        }
        let (dati, risposta) = try await URLSession.shared.data(for: r)
        let codice = (risposta as? HTTPURLResponse)?.statusCode ?? 0
        guard codice == 200 else {
            let m = try? JSONDecoder().decode(Messaggio.self, from: dati)
            throw ErroreCatalogo(testo: OpenSubtitles.spiega(codice, percorso, m?.message ?? m?.errors?.first))
        }
        do { return try JSONDecoder().decode(T.self, from: dati) } catch { throw ErroreCatalogo(testo: "OpenSubtitles ha risposto in un modo inatteso.") }
    }

    private static func spiega(_ codice: Int, _ percorso: String, _ messaggio: String?) -> String {
        switch codice {
        case 401 where percorso == "login": return "Nome utente o password di OpenSubtitles non validi."
        case 401: return "OpenSubtitles rifiuta il download. Attiva \"Allow anonymous downloads\" per la tua chiave, oppure aggiungi il tuo account in Impostazioni."
        case 403: return "La chiave di OpenSubtitles non è valida. Controllala in Impostazioni."
        case 406: return "Hai raggiunto il limite di download di oggi. " + (messaggio ?? "")
        case 429: return "Troppe richieste. Riprova tra qualche secondo."
        default: return "OpenSubtitles ha risposto \(codice). " + (messaggio ?? "")
        }
    }

    /// Entra con l'account, se c'è. Il permesso vale un giorno.
    private func entra() async throws -> (valore: String, casa: String)? {
        let utente = Portachiavi.leggi(.utente), password = Portachiavi.leggi(.password)
        guard !utente.isEmpty, !password.isEmpty else { gettone = nil; return nil }
        if let g = gettone, g.utente == utente, g.quando.timeIntervalSinceNow > -20 * 3600 { return (g.valore, g.casa) }
        let r = try await chiedi(Ingresso.self, "login", corpo: ["username": utente, "password": password])
        let casa = r.base_url.flatMap { $0.hasSuffix("opensubtitles.com") ? $0 : nil } ?? "api.opensubtitles.com"
        gettone = (utente, r.token, casa, Date())
        return (r.token, casa)
    }

    /// Controlla chiave e account senza scaricare nulla.
    func prova() async throws -> String {
        gettone = nil
        _ = try await chiedi(Risposta.self, "subtitles", parametri: ["languages": "en", "query": "matrix"])
        return try await entra() == nil ? "Chiave valida: 5 sottotitoli al giorno." : "Chiave e account validi."
    }

    func cerca(imdb: Int?, titolo: String, anno: String, puntata: Episodio?) async throws -> [Versione] {
        var p = ["languages": "en,it"]
        if let puntata {
            p["season_number"] = "\(puntata.stagione)"
            p["episode_number"] = "\(puntata.numero)"
            if let imdb { p["parent_imdb_id"] = "\(imdb)" } else { p["query"] = titolo.lowercased() }
        } else if let imdb {
            p["imdb_id"] = "\(imdb)"
        } else {
            p["query"] = titolo.lowercased()
            p["type"] = "movie"
            if !anno.isEmpty { p["year"] = anno }
        }
        let r = try await chiedi(Risposta.self, "subtitles", parametri: p)
        return r.data.compactMap { v -> Versione? in
            let a = v.attributes
            guard a.foreign_parts_only != true, let file = a.files, file.count == 1, let lingua = a.language?.lowercased(), ["it", "en"].contains(lingua) else { return nil }
            return Versione(id: file[0].file_id, lingua: lingua, nome: a.release ?? file[0].file_name ?? "", automatica: a.ai_translated == true || a.machine_translated == true,
                            nonUdenti: a.hearing_impaired == true, scaricati: a.download_count ?? 0, affidabile: a.from_trusted == true)
        }.sorted { ($0.punti, $0.id) > ($1.punti, $1.id) }
    }

    func scarica(_ v: Versione) async throws -> [Battuta] {
        let accesso = try await entra()
        let r = try await chiedi(Scarico.self, "download", casa: accesso?.casa ?? "api.opensubtitles.com",
                                 corpo: ["file_id": v.id, "sub_format": "srt"], gettone: accesso?.valore)
        guard let url = URL(string: r.link), url.scheme == "https" else { throw ErroreCatalogo(testo: "Indirizzo del file non valido.") }
        let (dati, risposta) = try await URLSession.shared.data(from: url)
        guard (risposta as? HTTPURLResponse)?.statusCode == 200 else { throw ErroreCatalogo(testo: "Il file non si scarica. Prova un'altra versione.") }
        let b = Copione.leggi(dati)
        guard b.count > 20 else { throw ErroreCatalogo(testo: "Il file è vuoto o rovinato. Prova un'altra versione.") }
        return b
    }
}
