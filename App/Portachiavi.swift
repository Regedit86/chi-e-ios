import Foundation
import Security

/// Chiave e password restano nel portachiavi del telefono, mai nei file dell'app.
enum Portachiavi {
    enum Voce: String { case chiave = "opensubtitles.chiave", utente = "opensubtitles.utente", password = "opensubtitles.password" }

    private static func base(_ v: Voce) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "it.brentegani.dichiparlano", kSecAttrAccount as String: v.rawValue]
    }

    static func leggi(_ v: Voce) -> String {
        var domanda = base(v)
        domanda[kSecReturnData as String] = true
        var esito: CFTypeRef?
        guard SecItemCopyMatching(domanda as CFDictionary, &esito) == errSecSuccess, let dati = esito as? Data else { return "" }
        return String(data: dati, encoding: .utf8) ?? ""
    }

    static func scrivi(_ testo: String, _ v: Voce) {
        SecItemDelete(base(v) as CFDictionary)
        let pulito = testo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pulito.isEmpty else { return }
        var nuova = base(v)
        nuova[kSecValueData as String] = Data(pulito.utf8)
        nuova[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(nuova as CFDictionary, nil)
    }
}
