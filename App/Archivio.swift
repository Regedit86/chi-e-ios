import CryptoKit
import Nucleo
import SwiftUI
import UIKit

/// I titoli salvati: un file JSON ciascuno, visibile nell'app File.
@MainActor
final class Archivio: ObservableObject {
    @Published private(set) var titoli: [Titolo] = []
    private let cartella = URL.documentsDirectory.appending(path: "titoli", directoryHint: .isDirectory)

    init() { ricarica() }

    func ricarica() {
        let file = (try? FileManager.default.contentsOfDirectory(at: cartella, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func data(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        titoli = file.filter { $0.pathExtension == "json" }.sorted { data($0) > data($1) }
            .compactMap { u in (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(Titolo.self, from: $0) } }
    }

    func salva(_ t: Titolo) {
        let codifica = JSONEncoder()
        codifica.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
            try codifica.encode(t).write(to: file(t), options: .atomic)
        } catch {
            print("Titolo non salvato:", error)
        }
        ricarica()
    }

    func elimina(_ t: Titolo) {
        try? FileManager.default.removeItem(at: file(t))
        try? FileManager.default.removeItem(at: cartella(t))
        ricarica()
    }

    // MARK: sottotitoli

    private func cartella(_ t: Titolo) -> URL { URL.documentsDirectory.appending(path: "sottotitoli/" + t.slug, directoryHint: .isDirectory) }
    private func file(_ c: Copione, di t: Titolo) -> URL { cartella(t).appending(path: Testo.slug(c.id) + ".json") }

    func copioni(_ t: Titolo) -> [Copione] {
        let file = (try? FileManager.default.contentsOfDirectory(at: cartella(t), includingPropertiesForKeys: nil)) ?? []
        return file.filter { $0.pathExtension == "json" }
            .compactMap { u in (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(Copione.self, from: $0) } }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    func salva(_ c: Copione, di t: Titolo) {
        do {
            try FileManager.default.createDirectory(at: cartella(t), withIntermediateDirectories: true)
            try JSONEncoder().encode(c).write(to: file(c, di: t), options: .atomic)
        } catch {
            print("Sottotitoli non salvati:", error)
        }
    }

    func elimina(_ c: Copione, di t: Titolo) { try? FileManager.default.removeItem(at: file(c, di: t)) }

    private func file(_ t: Titolo) -> URL { cartella.appending(path: t.slug + ".json") }
}

/// Foto scaricate una volta sola e conservate sul telefono.
actor Foto {
    static let comune = Foto()
    private var memoria: [String: UIImage] = [:]
    private let cartella = URL.cachesDirectory.appending(path: "foto", directoryHint: .isDirectory)

    func immagine(_ indirizzo: String) async -> UIImage? {
        if let gia = memoria[indirizzo] { return gia }
        guard let url = URL(string: indirizzo.replacingOccurrences(of: "http://", with: "https://")), url.scheme == "https" else { return nil }
        let nome = SHA256.hash(data: Data(indirizzo.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = cartella.appending(path: nome)
        if let dati = try? Data(contentsOf: file), let i = UIImage(data: dati) {
            memoria[indirizzo] = i
            return i
        }
        guard let (dati, risposta) = try? await URLSession.shared.data(from: url),
              (risposta as? HTTPURLResponse)?.statusCode == 200, let i = UIImage(data: dati) else { return nil }
        try? FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
        try? dati.write(to: file)
        memoria[indirizzo] = i
        return i
    }
}

struct Ritratto: View {
    let foto: String
    let nome: String
    @State private var immagine: UIImage?

    var body: some View {
        Colori.bordo
            .overlay {
                if let immagine {
                    Image(uiImage: immagine).resizable().scaledToFill()
                } else {
                    Text(iniziali).font(.title2.weight(.semibold)).foregroundStyle(Colori.tenue)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: foto) {
                immagine = nil
                if !foto.isEmpty { immagine = await Foto.comune.immagine(foto) }
            }
    }

    private var iniziali: String {
        String(nome.split(separator: " ").compactMap { $0.first(where: { $0.isLetter }) }.prefix(2)).uppercased()
    }
}
