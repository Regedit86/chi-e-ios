import Nucleo
import SwiftUI
import UIKit

struct ImpostazioniView: View {
    /// Vero mentre si ascolta: il motore non si può cambiare in corsa.
    private let attivo: Bool
    private let trascrizione: (() -> String)?
    @EnvironmentObject private var impostazioni: Impostazioni
    @Environment(\.dismiss) private var chiudi
    @State private var copiata = false
    @State private var ripristina = false
    @State private var chiave = Portachiavi.leggi(.chiave)
    @State private var utente = Portachiavi.leggi(.utente)
    @State private var password = Portachiavi.leggi(.password)
    @State private var esito = ""
    @State private var provando = false

    init(attivo: Bool = false, trascrizione: (() -> String)? = nil) {
        self.attivo = attivo
        self.trascrizione = trascrizione
    }

    var body: some View {
        NavigationStack {
            Form {
                scheda
                riconoscimento
                schermo
                sottotitoli
                altro
            }
            .navigationTitle("Impostazioni")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
        }
    }

    private var scheda: some View {
        Section {
            Toggle("Fissa fino al prossimo nome", isOn: $impostazioni.valori.fissa)
            if !impostazioni.valori.fissa {
                Stepper("Visibile per \(Int(impostazioni.valori.durata)) secondi", value: $impostazioni.valori.durata, in: 5...120, step: 5)
                Picker("Se il nome viene ridetto", selection: $impostazioni.valori.ripetuto) {
                    Text("Il tempo non riparte").tag(Preferenze.Ripetuto.fermo)
                    Text("Il tempo riparte").tag(Preferenze.Ripetuto.riparte)
                }
            }
            Picker("Se arriva un altro nome", selection: $impostazioni.valori.minimo) {
                Text("Cambia subito").tag(0.0)
                Text("Aspetta 4 secondi").tag(4.0)
            }
            Picker("Foto grande", selection: $impostazioni.valori.foto) {
                Text("Personaggio").tag(Preferenze.Foto.personaggio)
                Text("Attore").tag(Preferenze.Foto.attore)
                Text("Entrambe").tag(Preferenze.Foto.entrambe)
            }
            Picker("Nominati di recente", selection: $impostazioni.valori.recenti) {
                Text("Nessuno").tag(0)
                Text("3").tag(3)
                Text("6").tag(6)
            }
        } header: {
            Text("Scheda")
        } footer: {
            Text("L'attesa evita che la scheda salti da un volto all'altro.")
        }
    }

    @ViewBuilder
    private var riconoscimento: some View {
        Section {
            Picker("Precisione", selection: $impostazioni.valori.precisione) {
                Text("Severa").tag(Preferenze.Precisione.severa)
                Text("Normale").tag(Preferenze.Precisione.normale)
                Text("Permissiva").tag(Preferenze.Precisione.permissiva)
            }
            Picker("Nomi incerti", selection: $impostazioni.valori.incerti) {
                Text("In grande").tag(Preferenze.Incerti.grandi)
                Text("Solo in piccolo").tag(Preferenze.Incerti.piccoli)
                Text("Nascosti").tag(Preferenze.Incerti.nascosti)
            }
            Toggle("Solo personaggi principali", isOn: $impostazioni.valori.soloPrincipali)
        } header: {
            Text("Riconoscimento")
        } footer: {
            Text(notaPrecisione + " " + notaIncerti)
        }
        Section {
            Picker("Motore", selection: $impostazioni.valori.motore) {
                ForEach(Motore.allCases) { Text($0.nome).tag($0) }
            }
            .disabled(attivo)
        } footer: {
            Text(attivo ? "Ferma l'ascolto per cambiare motore." : impostazioni.valori.motore.nota)
        }
    }

    private var notaPrecisione: String {
        switch impostazioni.valori.precisione {
        case .severa: return "Severa: meno errori, ma perde i nomi trascritti male."
        case .normale: return "Normale: accetta anche i nomi trascritti in modo simile."
        case .permissiva: return "Permissiva: trova più nomi, con qualche errore in più."
        }
    }

    private var notaIncerti: String {
        if impostazioni.valori.incerti == .piccoli && impostazioni.valori.recenti == 0 {
            return "I nomi incerti non si vedono, perché i nominati di recente sono disattivati."
        }
        return "Un nome è incerto quando può indicare più personaggi, per esempio un cognome di famiglia."
    }

    private var sottotitoli: some View {
        Section {
            SecureField("Chiave personale (API key)", text: $chiave)
            TextField("Nome utente, facoltativo", text: $utente).autocorrectionDisabled().textInputAutocapitalization(.never)
            SecureField("Password, facoltativa", text: $password)
            Button(provando ? "Controllo" : "Salva e controlla") { provaAccesso() }.disabled(provando || chiave.isEmpty)
            if !esito.isEmpty { Text(esito).font(.footnote) }
            if let pagina = URL(string: "https://www.opensubtitles.com/en/consumers") { Link("Crea la chiave gratuita", destination: pagina) }
        } header: {
            Text("OpenSubtitles")
        } footer: {
            Text("Serve a scaricare i sottotitoli. Con la sola chiave sono 5 al giorno, con il tuo account 20. Chiave e password restano nel portachiavi del telefono.")
        }
    }

    private func provaAccesso() {
        Portachiavi.scrivi(chiave, .chiave)
        Portachiavi.scrivi(utente, .utente)
        Portachiavi.scrivi(password, .password)
        provando = true
        esito = ""
        Task {
            do { esito = try await OpenSubtitles.comune.prova() } catch { esito = error.localizedDescription }
            provando = false
        }
    }

    private var schermo: some View {
        Section {
            Toggle("Modalità sala", isOn: $impostazioni.valori.sala)
            Toggle("Testo grande", isOn: $impostazioni.valori.testoGrande)
            Toggle("Frase ascoltata", isOn: $impostazioni.valori.frase)
            Toggle("Elenco del cast", isOn: $impostazioni.valori.cast)
        } header: {
            Text("Schermo")
        } footer: {
            Text("La modalità sala usa sfondo nero e colori attenuati. Nascondi il cast per evitare anticipazioni.")
        }
    }

    @ViewBuilder
    private var altro: some View {
        Section {
            Toggle("Vibrazione a ogni nuovo volto", isOn: $impostazioni.valori.vibrazione)
        }
        if let trascrizione {
            Section {
                Button(copiata ? "Copiata" : "Copia trascrizione") {
                    UIPasteboard.general.string = trascrizione()
                    copiata = true
                }
            } footer: {
                Text("Le frasi restano solo sul telefono e si cancellano quando esci dal titolo.")
            }
        }
        Section {
            Button("Ripristina i valori iniziali", role: .destructive) { ripristina = true }
                .confirmationDialog("Ripristinare tutte le impostazioni?", isPresented: $ripristina, titleVisibility: .visible) {
                    Button("Ripristina", role: .destructive) {
                        let motore = impostazioni.valori.motore
                        impostazioni.valori = Preferenze()
                        if attivo { impostazioni.valori.motore = motore }
                    }
                }
        } footer: {
            Text("I titoli salvati e i personaggi ignorati non cambiano.")
        }
    }
}
