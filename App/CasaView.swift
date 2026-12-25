import Nucleo
import SwiftUI

struct CasaView: View {
    @EnvironmentObject private var archivio: Archivio
    @State private var testo = ""
    @State private var risultati: [Risultato] = []
    @State private var messaggio = ""
    @State private var errore = false
    @State private var lavoro: Task<Void, Never>?
    @State private var creazione = false
    @State private var percorso: [Titolo] = []
    @State private var impostazioni = false

    var body: some View {
        NavigationStack(path: $percorso) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Che cosa guardi stasera?").font(.largeTitle.weight(.semibold))
                    HStack(spacing: 10) {
                        TextField("Titolo di una serie o di un film", text: $testo)
                            .textFieldStyle(.plain)
                            .padding(12)
                            .background(Colori.piano, in: RoundedRectangle(cornerRadius: 10))
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .onSubmit(cerca)
                        Button("Cerca", action: cerca).buttonStyle(Pieno()).disabled(creazione)
                    }
                    if !messaggio.isEmpty {
                        Text(messaggio).foregroundStyle(errore ? Colori.errore : Colori.tenue)
                    }
                    if !risultati.isEmpty {
                        Text("Scegli quello giusto").font(.headline)
                        ForEach(risultati) { r in
                            Button { crea(r) } label: { Riga(titolo: r.titolo, dettaglio: r.dettaglio, foto: r.immagine) }
                                .buttonStyle(.plain)
                                .disabled(creazione)
                        }
                    }
                    if !archivio.titoli.isEmpty {
                        Text("Già pronti").font(.headline).padding(.top, 8)
                        ForEach(archivio.titoli) { t in
                            NavigationLink(value: t) {
                                Riga(titolo: t.titolo, dettaglio: "\(t.anno) · \(t.personaggi.count) personaggi", foto: t.locandina)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Elimina", systemImage: "trash", role: .destructive) { archivio.elimina(t) }
                            }
                        }
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Colori.sfondo)
            .foregroundStyle(Colori.testo)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Impostazioni", systemImage: "gearshape") { impostazioni = true }
                }
            }
            .sheet(isPresented: $impostazioni) { ImpostazioniView() }
            .navigationDestination(for: Titolo.self) { VisioneView(titolo: $0) }
            .onAppear { archivio.ricarica() }
        }
    }

    private func mostra(_ t: String, errore e: Bool = false) {
        messaggio = t
        errore = e
    }

    private func cerca() {
        let q = testo.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, !creazione else { return }
        lavoro?.cancel()
        risultati = []
        mostra("Cerco")
        lavoro = Task {
            do {
                let r = try await Catalogo.cerca(q)
                guard !Task.isCancelled else { return }
                risultati = r
                mostra(r.isEmpty ? "Nessun risultato. Prova con il titolo originale." : "")
            } catch {
                if !Task.isCancelled { mostra("Ricerca non riuscita: " + error.localizedDescription, errore: true) }
            }
        }
    }

    private func crea(_ r: Risultato) {
        creazione = true
        lavoro = Task {
            do {
                let t = try await Catalogo.crea(r) { mostra($0) }
                archivio.salva(t)
                risultati = []
                testo = ""
                mostra("")
                percorso = [t]
            } catch {
                mostra("Non riuscito: " + error.localizedDescription, errore: true)
            }
            creazione = false
        }
    }
}

private struct Riga: View {
    let titolo: String
    let dettaglio: String
    let foto: String

    var body: some View {
        HStack(spacing: 14) {
            Ritratto(foto: foto, nome: titolo).frame(width: 50, height: 70).clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 2) {
                Text(titolo).fontWeight(.semibold)
                Text(dettaglio).font(.subheadline).foregroundStyle(Colori.tenue).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct Pieno: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Color(red: 0.106, green: 0.086, blue: 0))
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .background(Colori.giallo, in: RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
