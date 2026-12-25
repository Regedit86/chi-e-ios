import Foundation

public enum Motore: String, Codable, CaseIterable, Identifiable, Sendable {
    case dettatura, conversazione
    public var id: String { rawValue }
}

/// Le scelte dell'utente, uguali per tutti i titoli.
public struct Preferenze: Codable, Equatable, Sendable {
    public enum Ripetuto: String, Codable, CaseIterable, Sendable { case fermo, riparte }
    public enum Foto: String, Codable, CaseIterable, Sendable { case personaggio, attore, entrambe }
    public enum Precisione: String, Codable, CaseIterable, Sendable { case severa, normale, permissiva }
    public enum Incerti: String, Codable, CaseIterable, Sendable { case grandi, piccoli, nascosti }

    public var motore = Motore.dettatura
    // Scheda
    public var ripetuto = Ripetuto.fermo
    public var durata = 30.0
    public var fissa = false
    /// Secondi che una scheda resta comunque, prima di lasciare il posto a un altro nome.
    public var minimo = 4.0
    public var foto = Foto.personaggio
    public var recenti = 3
    // Riconoscimento
    public var precisione = Precisione.normale
    public var incerti = Incerti.piccoli
    public var soloPrincipali = false
    // Schermo
    public var frase = true
    public var sala = false
    public var testoGrande = false
    public var cast = true
    // Altro
    public var vibrazione = false

    public init() {}

    /// Legge le preferenze salvate. Le voci che mancano, per esempio dopo un aggiornamento, prendono il valore iniziale.
    public static func leggi(_ dati: Data) -> Preferenze {
        guard let salvate = (try? JSONSerialization.jsonObject(with: dati)) as? [String: Any],
              let base = try? JSONEncoder().encode(Preferenze()),
              let iniziali = (try? JSONSerialization.jsonObject(with: base)) as? [String: Any] else { return Preferenze() }
        var tutte = iniziali
        for (chiave, valore) in salvate where iniziali[chiave] != nil {
            var prova = tutte
            prova[chiave] = valore
            if decodifica(prova) != nil { tutte = prova }
        }
        return decodifica(tutte) ?? Preferenze()
    }

    private static func decodifica(_ voci: [String: Any]) -> Preferenze? {
        (try? JSONSerialization.data(withJSONObject: voci)).flatMap { try? JSONDecoder().decode(Preferenze.self, from: $0) }
    }
}
