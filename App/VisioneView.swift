import Nucleo
import SwiftUI
import UIKit

struct VisioneView: View {
    @EnvironmentObject private var archivio: Archivio
    @StateObject private var visione: Visione
    @StateObject private var ascolto = Ascolto()
    @AppStorage("motore") private var motore = Motore.dettatura
    @AppStorage("durata") private var durata = 30.0
    @State private var aperto: Personaggio?
    @State private var impostazioni = false

    init(titolo: Titolo) { _visione = StateObject(wrappedValue: Visione(titolo: titolo)) }

    var body: some View {
        GeometryReader { spazio in
            let largo = spazio.size.width > spazio.size.height
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TimelineView(.periodic(from: .now, by: 0.5)) { tempo in
                        scena(tempo.date, largo: largo, spazio: spazio.size)
                    }
                    .frame(minHeight: largo ? max(200, spazio.size.height - 70) : 300, alignment: largo ? .leading : .topLeading)
                    Divider()
                    Text(visione.frase)
                        .font(.title3)
                        .multilineTextAlignment(.center)
                        .lineLimit(largo ? 1 : 3, reservesSpace: true)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity)
                    griglia
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(Colori.sfondo)
        .foregroundStyle(Colori.testo)
        .navigationTitle(visione.titolo.titolo)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if ascolto.fase == .attivo {
                ToolbarItem(placement: .topBarTrailing) { Livello(valore: ascolto.livello) }
                ToolbarItem(placement: .topBarTrailing) { Button("Ferma") { ascolto.ferma() } }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Impostazioni", systemImage: "gearshape") { impostazioni = true }
            }
        }
        .sheet(item: $aperto) { p in
            SchedaView(personaggio: p) { visione.aggiorna(p, nomi: $0, archivio: archivio) }
        }
        .sheet(isPresented: $impostazioni) {
            ImpostazioniView(motore: $motore, durata: $durata, attivo: ascolto.fase != .fermo) { trascrizione }
        }
        .onAppear { ascolto.ricevi = { [weak visione = self.visione] testo, definitivo in visione?.ricevi(testo, definitivo: definitivo) } }
        .onDisappear { ascolto.ferma() }
    }

    private var trascrizione: String {
        "\(visione.titolo.titolo), app nativa, motore \(motore.nome)\n" + visione.diario.joined(separator: "\n")
    }

    // MARK: scena

    @ViewBuilder
    private func scena(_ ora: Date, largo: Bool, spazio: CGSize) -> some View {
        let vivi = visione.nominati.filter { ora.timeIntervalSince($0.quando) < durata }
        let capo = vivi.first { !$0.trovato.ambigua } ?? vivi.first
        let altri = Array((vivi.filter { $0.id != capo?.id } + visione.nominati.filter { ora.timeIntervalSince($0.quando) >= durata }).prefix(largo ? 3 : 4))
        let disposizione = largo ? AnyLayout(HStackLayout(alignment: .center, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        VStack(alignment: .leading, spacing: 16) {
            if ascolto.fase != .attivo { avvio }
            disposizione {
                if let capo, let p = visione.personaggio(capo.id) {
                    principale(capo, p, ora, altezza: largo ? max(150, min(spazio.height - 90, 300)) : spazio.width * 0.58)
                } else if ascolto.fase == .attivo {
                    Text(visione.nominati.isEmpty ? "Quando qualcuno viene nominato, il suo volto compare qui." : "Nessun nome negli ultimi secondi.")
                        .font(.title2)
                        .foregroundStyle(Colori.tenue)
                }
                if largo { Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(altri) { n in
                        if let p = visione.personaggio(n.id) { piccolo(n, p, spento: ora.timeIntervalSince(n.quando) >= durata) }
                    }
                }
                .frame(maxWidth: largo ? 210 : .infinity, alignment: .leading)
            }
        }
    }

    private func principale(_ n: Nominato, _ p: Personaggio, _ ora: Date, altezza: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 18) {
            Ritratto(foto: p.volto, nome: p.personaggio)
                .frame(width: altezza * 5 / 7, height: altezza)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 10) {
                Text(p.personaggio).font(.system(size: 40, weight: .semibold)).minimumScaleFactor(0.45).lineLimit(3)
                HStack(spacing: 10) {
                    if !p.foto.isEmpty { Ritratto(foto: p.fotoAttore, nome: p.attore).frame(width: 40, height: 40).clipShape(Circle()) }
                    Text(p.attore).lineLimit(2)
                }
                Text("\(n.trovato.ambigua ? "Forse: sentito" : "Sentito") «\(n.trovato.sentito)»").font(.subheadline).foregroundStyle(Colori.tenue)
                ProgressView(value: max(0, min(1, 1 - ora.timeIntervalSince(n.quando) / durata))).accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { aperto = p }
        .accessibilityAddTraits(.isButton)
    }

    private func piccolo(_ n: Nominato, _ p: Personaggio, spento: Bool) -> some View {
        Button { aperto = p } label: {
            HStack(spacing: 12) {
                Ritratto(foto: p.volto, nome: p.personaggio).frame(width: 46, height: 62).clipShape(RoundedRectangle(cornerRadius: 7))
                    .grayscale(spento ? 1 : 0)
                VStack(alignment: .leading) {
                    Text(p.personaggio).fontWeight(.semibold).lineLimit(2)
                    Text(n.trovato.ambigua && !spento ? "forse, per «\(n.trovato.sentito)»" : p.attore).font(.footnote).foregroundStyle(Colori.tenue).lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .opacity(spento ? 0.7 : 1)
    }

    @ViewBuilder
    private var avvio: some View {
        VStack(alignment: .leading, spacing: 14) {
            if case .preparo(let che) = ascolto.fase {
                HStack(spacing: 12) { ProgressView(); Text(che).foregroundStyle(Colori.tenue) }
                Button("Annulla") { ascolto.ferma() }
            } else {
                Text("Appoggia il telefono vicino alla TV.").font(.title3).foregroundStyle(Colori.tenue)
                Button("Ascolta") { ascolto.avvia(nomi: visione.suggeriti, motore: motore) }.buttonStyle(Pieno())
            }
            if let e = ascolto.errore { Text(e).foregroundStyle(Colori.errore) }
        }
        .padding(.top, 10)
    }

    // MARK: cast

    private var griglia: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tutti i personaggi").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14, alignment: .top)], alignment: .leading, spacing: 18) {
                ForEach(visione.titolo.personaggi) { p in
                    Button { aperto = p } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Ritratto(foto: p.volto, nome: p.personaggio).aspectRatio(5 / 7, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(p.personaggio).font(.subheadline.weight(.semibold))
                            Text(p.attore).font(.footnote).foregroundStyle(Colori.tenue)
                        }
                        .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let pagina = URL(string: visione.titolo.pagina) {
                Link("Cast e foto da \(visione.titolo.fonte), licenza CC BY-SA 4.0. Le foto di Wikimedia Commons hanno licenze proprie.", destination: pagina)
                    .font(.footnote)
                    .foregroundStyle(Colori.tenue)
                    .multilineTextAlignment(.leading)
            }
        }
    }
}

private struct Livello: View {
    let valore: Float

    var body: some View {
        let v = CGFloat(min(1, valore.squareRoot() * 2))
        HStack(spacing: 3) {
            ForEach([0.6, 1, 0.8, 0.45], id: \.self) { (peso: Double) in
                Capsule().fill(Colori.giallo).frame(width: 4, height: 4 + 16 * v * CGFloat(peso))
            }
        }
        .frame(width: 30, height: 22)
        .animation(.easeOut(duration: 0.2), value: v)
        .accessibilityLabel("In ascolto")
    }
}

private struct SchedaView: View {
    let personaggio: Personaggio
    let salva: ([String]) -> Void
    @Environment(\.dismiss) private var chiudi
    @State private var nomi = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: 14) {
                        if !personaggio.foto.isEmpty { riquadro(personaggio.foto, "Nella serie") }
                        if !personaggio.fotoAttore.isEmpty || personaggio.foto.isEmpty { riquadro(personaggio.fotoAttore, "L'attore") }
                    }
                    Text(personaggio.attore)
                }
                Section {
                    TextField("Nomi separati da virgola", text: $nomi, axis: .vertical).autocorrectionDisabled()
                } header: {
                    Text("Nomi che lo fanno comparire")
                } footer: {
                    Text("Togli un nome se compare per sbaglio. Aggiungine uno se viene sempre scritto in un altro modo.")
                }
            }
            .navigationTitle(personaggio.personaggio)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { chiudi() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        salva(nomi.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
                        chiudi()
                    }
                }
            }
        }
        .onAppear { nomi = personaggio.nomi.joined(separator: ", ") }
    }

    private func riquadro(_ foto: String, _ testo: String) -> some View {
        VStack(alignment: .leading) {
            Ritratto(foto: foto, nome: personaggio.personaggio).frame(width: 130, height: 182).clipShape(RoundedRectangle(cornerRadius: 10))
            Text(testo).font(.footnote).foregroundStyle(Colori.tenue)
        }
    }
}

private struct ImpostazioniView: View {
    @Binding var motore: Motore
    @Binding var durata: Double
    let attivo: Bool
    let trascrizione: () -> String
    @Environment(\.dismiss) private var chiudi
    @State private var copiata = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Riconoscimento", selection: $motore) {
                        ForEach(Motore.allCases) { Text($0.nome).tag($0) }
                    }
                    .disabled(attivo)
                } footer: {
                    Text(attivo ? "Ferma l'ascolto per cambiare motore." : motore.nota)
                }
                Section {
                    Stepper("Scheda visibile per \(Int(durata)) secondi", value: $durata, in: 10...120, step: 10)
                }
                Section {
                    Button(copiata ? "Copiata" : "Copia trascrizione") {
                        UIPasteboard.general.string = trascrizione()
                        copiata = true
                    }
                } footer: {
                    Text("Le frasi restano solo sul telefono e si cancellano quando esci dal titolo.")
                }
            }
            .navigationTitle("Impostazioni")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
        }
    }
}
