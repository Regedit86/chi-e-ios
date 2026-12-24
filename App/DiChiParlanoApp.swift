import SwiftUI

@main
struct DiChiParlanoApp: App {
    @StateObject private var archivio = Archivio()

    var body: some Scene {
        WindowGroup {
            CasaView()
                .environmentObject(archivio)
                .preferredColorScheme(.dark)
                .tint(Colori.giallo)
        }
    }
}

enum Colori {
    static let sfondo = Color(red: 0.051, green: 0.063, blue: 0.078)
    static let piano = Color(red: 0.09, green: 0.11, blue: 0.137)
    static let bordo = Color(red: 0.161, green: 0.192, blue: 0.231)
    static let testo = Color(red: 0.933, green: 0.941, blue: 0.925)
    static let tenue = Color(red: 0.596, green: 0.635, blue: 0.671)
    static let giallo = Color(red: 1, green: 0.851, blue: 0.353)
    static let errore = Color(red: 1, green: 0.608, blue: 0.522)
}
