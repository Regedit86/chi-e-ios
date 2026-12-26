# ChiÈ (DiChiParlano), app iPhone

Mentre guardo un film o una serie alla TV, il telefono ascolta i dialoghi. Quando un personaggio viene **nominato**, compare la scheda con volto, nome e attore. Uso personale, installazione con AltStore.

Rispondi in italiano. Commenti e testi dell'app in italiano.

## Ambiente

- Si lavora su Windows, senza Mac né Xcode: l'app **non si compila in locale**. La verifica è GitHub Actions (`.github/workflows/build.yml`).
- Se la build fallisce: `gh run view --log-failed`, oppure il riassunto degli errori nella pagina della build.
- Non dire che l'app funziona finché la build non è verde e non è stata provata sull'iPhone.

## Struttura

| Percorso | Contenuto |
|---|---|
| `project.yml` | Progetto XcodeGen, comprese le voci di Info.plist |
| `Nucleo/` | Swift puro: ricerca dei nomi, varianti, cast da Wikipedia. Test su Linux |
| `App/Ascolto.swift` | Microfono e trascrizione Apple |
| `App/Catalogo.swift` | TVmaze per le serie, Wikipedia per i film |
| `Nucleo/.../Regia.swift` | Quale scheda sta in primo piano, quando cambia, quanto resta |
| `Nucleo/.../Preferenze.swift` | Tutte le impostazioni. Una voce nuova prende il valore iniziale nelle installazioni esistenti |
| `Nucleo/.../Sottotitoli.swift` | Lettura dei .srt e nomi citati, con il secondo esatto |
| `Nucleo/.../Sincronia.swift` | A che punto della puntata siamo. `Guida` fa scorrere i nomi |
| `App/OpenSubtitles.swift` | Ricerca e download, con chiave personale e account facoltativo |
| `App/SottotitoliView.swift` | Stagione, puntata, download |
| `App/Traduttore.swift` | Traduzione sul telefono, a pezzi, mentre si guarda |
| `App/Visione.swift` | Dal testo riconosciuto alle schede |
| `App/*View.swift` | Schermate |

## Decisioni da rispettare

- Tutto sul telefono: niente LLM, niente servizi a consumo, niente riconoscimento dei volti.
- **Non usare TMDB**: i suoi termini escludono l'uso in applicazioni AI.
- Motore predefinito `DictationTranscriber` con `farField`: accetta i nomi suggeriti (`contextualStrings`, massimo 100). `SpeechTranscriber` li ignora senza dare errori.
- Sul testo provvisorio valgono solo i nomi esatti e certi.
- Una citazione conta una volta sola: il motore rimanda la frase in corso più volte con gli stessi nomi dentro. Il conteggio è in `Regia`, con i test.
- **Chiave, utente e password di OpenSubtitles solo nel portachiavi.** Il repository è pubblico: niente credenziali, sottotitoli o trascrizioni vere, nemmeno nei test.
- Ordine dei sottotitoli: italiano, poi inglese per non udenti tradotto con il framework Translation. Le traduzioni automatiche del sito vengono per ultime.
- Agganciati ai sottotitoli, i nomi sentiti che lì non ci sono valgono solo come "forse".
- Il video fermo si riconosce dal **volume** del microfono dove i sottotitoli prevedono dialoghi: `DictationTranscriber` può restare muto per 10-15 secondi anche se si parla, e tiene aperta la stessa frase per minuti.
- Dopo un'interruzione o un salto valgono solo le parole nuove (`valideDa`).
- Traduzione con `.lowLatency`: quella accurata impiega circa 10 minuti a puntata. Niente servizi con chiavi degli utenti (Azure, Google): l'app potrebbe diventare pubblica.
- Mai salvare l'audio. La trascrizione resta in memoria.
- Bundle ID fisso: `it.brentegani.dichiparlano`.
- `SWIFT_VERSION` 5.0 per scelta. L'SDK è iOS 26: `AnalyzerInputConverter` e `CaptureInputSequenceProvider` sono di iOS 27, non usarli.

## Ricerca dei nomi

La stessa logica esiste in tre versioni: `prova_nomi.py`, `web/nomi.js`, `Nucleo/`. `casi.json` contiene i risultati attesi generati da Python. Se cambi una regola, cambiala ovunque e rigenera i casi. Le precisioni `severa` e `permissiva` esistono solo in Swift: `normale` è la regola comune.

## Possibili passi successivi

- Modello linguistico su misura con la pronuncia dei nomi (`customizedLanguage(modelConfiguration:)`)
- Livello di sicurezza del riconoscimento per scartare i nomi incerti
