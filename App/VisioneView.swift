import Nucleo
import SwiftUI
import Translation
import UIKit

struct VisioneView: View {
    @EnvironmentObject private var archivio: Archivio
    @StateObject private var visione: Visione
    @StateObject private var ascolto = Ascolto()
    @StateObject private var traduttore = Traduttore()
    @EnvironmentObject private var impostazioni: Impostazioni
    @Environment(\.scenePhase) private var fase
    @State private var aperto: Personaggio?
    @State private var apriImpostazioni = false
    @State private var apriSottotitoli = false
    private var scelte: Preferenze { impostazioni.valori }

    init(titolo: Titolo) { _visione = StateObject(wrappedValue: Visione(titolo: titolo)) }

    private var cornice: some View {
        GeometryReader { spazio in
            let largo = spazio.size.width > spazio.size.height
            contenuto(largo: largo, spazio: spazio.size)
        }
        .dynamicTypeSize(scelte.testoGrande ? DynamicTypeSize.accessibility1... : DynamicTypeSize.xSmall...)
        .background(scelte.sala ? Color.black : Colori.sfondo)
        .foregroundStyle(Colori.testo)
        .navigationTitle(visione.titolo.titolo)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if ascolto.fase == .attivo {
                ToolbarItem(placement: .topBarTrailing) { Livello(valore: ascolto.livello) }
                ToolbarItem(placement: .topBarTrailing) { Button("Ferma") { ascolto.ferma() } }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Impostazioni", systemImage: "gearshape") { apriImpostazioni = true }
            }
        }
        .sheet(item: $aperto) { p in
            SchedaView(personaggio: p) { visione.aggiorna(p, nomi: $0, ignorato: $1, archivio: archivio) }
        }
        .sheet(isPresented: $apriImpostazioni) {
            ImpostazioniView(attivo: ascolto.fase != .fermo) { trascrizione }
        }
        .sheet(isPresented: $apriSottotitoli) {
            SottotitoliView(titolo: visione.titolo, scelto: visione.copione?.id) { scegli($0) }
        }
    }

    var body: some View {
        cornice
            .sensoryFeedback(trigger: visione.scheda?.trovato.id) { _, nuovo in
                scelte.vibrazione && nuovo != nil ? SensoryFeedback.impact(weight: .light) : nil
            }
            .onChange(of: impostazioni.valori, initial: true) { _, nuove in visione.preferenze = nuove }
            .onChange(of: ascolto.fase) { _, fase in if fase == .attivo { visione.nuovaFrase() } }
            .task {
                while !Task.isCancelled {
                    visione.batti()
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            .onChange(of: fase) { _, nuova in
                // iOS ferma la traduzione quando si esce dall'app: al ritorno riprende da dove era
                if nuova == .active, traduttore.interrotta, let c = visione.copione { traduttore.avvia(c) }
            }
            .translationTask(traduttore.configurazione) { sessione in await traduttore.traduci(sessione) }
            .onAppear {
                visione.riprendi(archivio)
                traduttore.annota = { [weak visione = self.visione] riga in visione?.annota(riga) }
                traduttore.ricevi = { [weak visione = self.visione, archivio] c in
                    guard let visione else { return }
                    archivio.salva(c, di: visione.titolo)
                    visione.aggiorna(c)
                }
                if let c = visione.copione, traduttore.stato.isEmpty { traduttore.avvia(c) }
            }
            .task { await visione.completaGeneri(archivio) }
            .onAppear { ascolto.ricevi = { [weak visione = self.visione] testo, definitivo in visione?.ricevi(testo, definitivo: definitivo) } }
            .onAppear { ascolto.suono = { [weak visione = self.visione] livello in visione?.suono(livello) } }
            .onDisappear { ascolto.ferma() }
    }

    private func contenuto(largo: Bool, spazio: CGSize) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TimelineView(.periodic(from: .now, by: 0.5)) { tempo in
                    scena(tempo.date, largo: largo, spazio: spazio)
                }
                .frame(minHeight: largo ? max(200, spazio.height - 70) : 300, alignment: largo ? .leading : .topLeading)
                if ascolto.fase == .attivo, visione.copione != nil { statoSincronia }
                if scelte.frase {
                    Divider()
                    Text(visione.frase)
                        .font(.title3)
                        .multilineTextAlignment(.center)
                        .lineLimit(largo ? 1 : 3, reservesSpace: true)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity)
                }
                if scelte.cast { griglia }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .opacity(scelte.sala ? 0.65 : 1)
    }

    private func scegli(_ c: Copione?) {
        visione.scegli(c)
        traduttore.ferma()
        guard let c, !c.pronto else { return }
        Task {
            // iOS può chiedere di scaricare le lingue: prima deve chiudersi la schermata dei sottotitoli
            try? await Task.sleep(for: .milliseconds(700))
            if visione.copione?.id == c.id { traduttore.avvia(c) }
        }
    }

    private var trascrizione: String {
        "\(visione.titolo.titolo)\(visione.copione.map { ", " + $0.nome + ", " + ($0.italiano ? "sottotitoli italiani" : "sottotitoli tradotti") } ?? ""), app nativa, motore \(scelte.motore.nome), precisione \(scelte.precisione.rawValue)\n" + visione.diario.joined(separator: "\n")
    }

    // MARK: scena

    @ViewBuilder
    private func scena(_ ora: Date, largo: Bool, spazio: CGSize) -> some View {
        let altri = Array(visione.recenti.filter { $0.id != visione.scheda?.trovato.id }.prefix(scelte.recenti))
        let colonne = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .leading), count: scelte.recenti > 3 ? 2 : 1)
        let disposizione = largo ? AnyLayout(HStackLayout(alignment: .center, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        VStack(alignment: .leading, spacing: 16) {
            if ascolto.fase != .attivo { avvio }
            disposizione {
                if let scheda = visione.scheda, let p = visione.personaggio(scheda.trovato.id) {
                    principale(scheda, p, ora, largo: largo, altezza: largo ? max(150, min(spazio.height - 90, 300)) : spazio.width * 0.58)
                } else if ascolto.fase == .attivo {
                    Text(visione.recenti.isEmpty ? "Quando qualcuno viene nominato, il suo volto compare qui." : "Nessun nome negli ultimi secondi.")
                        .font(.title2)
                        .foregroundStyle(Colori.tenue)
                }
                if largo { Spacer(minLength: 0) }
                if !altri.isEmpty {
                    LazyVGrid(columns: colonne, alignment: .leading, spacing: 10) {
                        ForEach(altri) { n in
                            if let p = visione.personaggio(n.id) { piccolo(n, p, spento: ora.timeIntervalSince(n.quando) >= scelte.durata) }
                        }
                    }
                    .frame(maxWidth: largo ? (colonne.count == 1 ? 210 : 300) : .infinity, alignment: .leading)
                }
            }
        }
    }

    private func principale(_ s: Regia.Scheda, _ p: Personaggio, _ ora: Date, largo: Bool, altezza: CGFloat) -> some View {
        let due = scelte.foto == .entrambe && !p.foto.isEmpty && !p.fotoAttore.isEmpty
        let altezza = due && largo ? altezza * 0.7 : altezza
        // In verticale due foto non lasciano spazio al nome di fianco: va sotto
        let disposizione = due && !largo ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
        return disposizione {
            HStack(spacing: 12) {
                foto(due ? p.foto : volto(p), p.personaggio, altezza)
                if due { foto(p.fotoAttore, p.attore, altezza) }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(p.personaggio)
                    .font(.system(size: scelte.testoGrande ? 56 : 40, weight: .semibold))
                    .minimumScaleFactor(0.45)
                    .lineLimit(3)
                HStack(spacing: 10) {
                    if scelte.foto == .personaggio && !p.foto.isEmpty {
                        Ritratto(foto: p.fotoAttore, nome: p.attore).frame(width: 40, height: 40).clipShape(Circle())
                    }
                    Text(p.attore).lineLimit(2)
                }
                Text("\(s.trovato.daSottotitoli ? "Nominato come" : s.trovato.ambigua ? "Forse: sentito" : "Sentito") «\(s.trovato.sentito)»").font(.subheadline).foregroundStyle(Colori.tenue)
                if !scelte.fissa {
                    ProgressView(value: max(0, min(1, 1 - ora.timeIntervalSince(s.inizio) / scelte.durata))).accessibilityHidden(true)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { aperto = p }
        .accessibilityAddTraits(.isButton)
    }

    private func foto(_ indirizzo: String, _ nome: String, _ altezza: CGFloat) -> some View {
        Ritratto(foto: indirizzo, nome: nome)
            .frame(width: altezza * 5 / 7, height: altezza)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    /// La foto da mostrare secondo le impostazioni, o l'altra se manca.
    private func volto(_ p: Personaggio) -> String {
        scelte.foto == .attore && !p.fotoAttore.isEmpty ? p.fotoAttore : p.volto
    }

    private func piccolo(_ n: Regia.Recente, _ p: Personaggio, spento: Bool) -> some View {
        Button { aperto = p } label: {
            HStack(spacing: 12) {
                Ritratto(foto: volto(p), nome: p.personaggio).frame(width: 46, height: 62).clipShape(RoundedRectangle(cornerRadius: 7))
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
                sceltaSottotitoli
                Button("Ascolta") { ascolto.avvia(nomi: visione.suggeriti, motore: scelte.motore) }.buttonStyle(Pieno())
            }
            if let e = ascolto.errore { Text(e).foregroundStyle(Colori.errore) }
        }
        .padding(.top, 10)
    }

    private var sceltaSottotitoli: some View {
        Button { apriSottotitoli = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "captions.bubble").foregroundStyle(Colori.giallo)
                VStack(alignment: .leading, spacing: 2) {
                    Text(visione.copione?.nome ?? "Sottotitoli").fontWeight(.semibold).lineLimit(2)
                    Text(notaSottotitoli).font(.footnote).foregroundStyle(Colori.tenue)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Colori.piano, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var notaSottotitoli: String {
        if visione.copione == nil { return "Scegli la puntata: i nomi saranno più precisi" }
        if traduttore.interrotta { return "Traduzione interrotta: tocca e scegli di nuovo la puntata" }
        return traduttore.stato.isEmpty ? "Tocca per cambiare puntata" : traduttore.stato + ". Puoi già iniziare"
    }

    private var statoSincronia: some View {
        Button { apriSottotitoli = true } label: {
            HStack(spacing: 8) {
                Image(systemName: visione.sincronizzato ? "checkmark.circle.fill" : "magnifyingglass")
                    .foregroundStyle(visione.sincronizzato ? Colori.giallo : Colori.tenue)
                Text(traduttore.stato.isEmpty ? visione.stato : visione.stato + " · " + traduttore.stato).font(.footnote).foregroundStyle(Colori.tenue)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: cast

    private var griglia: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tutti i personaggi").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14, alignment: .top)], alignment: .leading, spacing: 18) {
                ForEach(visione.titolo.personaggi) { p in
                    Button { aperto = p } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Ritratto(foto: volto(p), nome: p.personaggio).aspectRatio(5 / 7, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(p.personaggio).font(.subheadline.weight(.semibold))
                            Text(p.ignorato == true ? "Ignorato" : p.attore).font(.footnote).foregroundStyle(Colori.tenue)
                        }
                        .opacity(p.ignorato == true ? 0.5 : 1)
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
    let salva: ([String], Bool) -> Void
    @Environment(\.dismiss) private var chiudi
    @State private var nomi = ""
    @State private var ignorato = false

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
                Section {
                    Toggle("Ignora questo personaggio", isOn: $ignorato)
                } footer: {
                    Text("Non comparirà più in questo titolo, finché non lo riattivi da qui.")
                }
            }
            .navigationTitle(personaggio.personaggio)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { chiudi() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        salva(nomi.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }, ignorato)
                        chiudi()
                    }
                }
            }
        }
        .onAppear {
            nomi = personaggio.nomi.joined(separator: ", ")
            ignorato = personaggio.ignorato == true
        }
    }

    private func riquadro(_ foto: String, _ testo: String) -> some View {
        VStack(alignment: .leading) {
            Ritratto(foto: foto, nome: personaggio.personaggio).frame(width: 130, height: 182).clipShape(RoundedRectangle(cornerRadius: 10))
            Text(testo).font(.footnote).foregroundStyle(Colori.tenue)
        }
    }
}
