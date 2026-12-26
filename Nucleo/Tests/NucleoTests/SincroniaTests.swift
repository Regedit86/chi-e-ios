import XCTest
@testable import Nucleo

/// Testi inventati: nel repository non entra nessun sottotitolo vero.
final class SincroniaTests: XCTestCase {
    struct Dado: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return s ^ (s >> 29) }
    }
    static let parole = Array(Vocabolario.italiano.filter { $0.count > 2 }.sorted().prefix(6000))
    let zero = Date(timeIntervalSince1970: 1_700_000_000)
    let kate = Personaggio(id: "kate", personaggio: "Kate Wyler", varianti: ["Kate Wyler", "Kate"], variantiAmbigue: ["Wyler"], genere: "Female")
    let hal = Personaggio(id: "hal", personaggio: "Hal Wyler", varianti: ["Hal Wyler", "Hal"], variantiAmbigue: ["Wyler"], genere: "Male")

    func puntata(_ d: inout Dado) -> [Battuta] {
        var t = 5.0, b: [Battuta] = []
        while t < 900 {
            let p = (0..<Int.random(in: 3...9, using: &d)).map { _ in Self.parole.randomElement(using: &d)! }
            let durata = Double(p.count) / 2.6
            b.append(Battuta(inizio: t, fine: t + durata, testo: p.joined(separator: " ")))
            t += durata + Double.random(in: 0.2...2, using: &d)
        }
        return b
    }

    /// Fa sentire le battute da un certo punto, con metà delle parole diverse. `spostata` è l'orologio meno la puntata.
    func senti(_ g: Guida, _ b: [Battuta], _ da: Double, _ a: Double, spostata: Double, suono: Bool = false, _ d: inout Dado) -> [String] {
        var nomi: [String] = [], ora = da + spostata
        for x in b where x.inizio >= da && x.fine <= a {
            var detto: [String] = []
            let p = x.testo.split(separator: " ").map(String.init)
            for (i, w) in p.enumerated() {
                detto.append(Bool.random(using: &d) ? w : Self.parole.randomElement(using: &d)!)
                let quando = x.inizio + spostata + Double(i + 1) / 2.6
                while ora < quando { if suono { g.suono(0.05, ora: zero + ora) }; nomi += g.batti(zero + ora).map { $0.trovato.id }; ora += 0.25 }
                g.ascolta(detto.joined(separator: " "), definitivo: i == p.count - 1, ora: zero + quando)
            }
        }
        return nomi
    }

    func testAggancioPausaESalto() {
        for seme in 1...6 as ClosedRange<UInt64> {
            var d = Dado(s: seme)
            let b = puntata(&d), g = Guida(Copione(id: "x", nome: "", lingua: "it", fonte: "", battute: b), personaggi: [])
            _ = senti(g, b, 200, 260, spostata: 1000, &d)
            XCTAssertEqual(g.posizione(zero + 1260) ?? -1, 260, accuracy: 2.5, "aggancio \(seme)")
            // Video fermo per un minuto: smette di mostrare nomi
            for i in 0..<240 { _ = g.batti(zero + 1260 + Double(i) / 4) }
            XCTAssertNil(g.posizione(zero + 1320), "pausa \(seme)")
            _ = senti(g, b, 262, 310, spostata: 1060, &d)
            XCTAssertEqual(g.posizione(zero + 1370) ?? -1, 310, accuracy: 2.5, "ripresa \(seme)")
            // Salto in avanti senza pausa
            _ = senti(g, b, 600, 660, spostata: 770, &d)
            XCTAssertEqual(g.posizione(zero + 1430) ?? -1, 660, accuracy: 2.5, "salto \(seme)")
        }
    }

    /// L'iPhone tiene aperta la stessa frase per minuti: dopo un salto le parole vecchie non devono riportare indietro.
    func testSaltoDentroLaStessaFrase() {
        for seme in 1...6 as ClosedRange<UInt64> {
            var d = Dado(s: seme)
            var b = puntata(&d)
            let k = b.firstIndex { $0.inizio > 312 }!
            b[k] = Battuta(inizio: b[k].inizio, fine: b[k].fine, testo: b[k].testo + " Kate")
            let g = Guida(Copione(id: "x", nome: "", lingua: "it", fonte: "", battute: b), personaggi: [kate])
            var detto = "", nomi: [String] = [], ora = 100.0
            // Da 100 a 145, poi 15 secondi senza parole ma con il suono acceso, poi il video è a 300
            for (da, a, spostata) in [(100.0, 145.0, 0.0), (300.0, 345.0, -140.0)] {
                for x in b where x.inizio >= da && x.fine <= a {
                    let p = x.testo.split(separator: " ").map(String.init)
                    for (i, w) in p.enumerated() where w == "Kate" || Bool.random(using: &d) {
                        let quando = x.inizio + spostata + Double(i + 1) / 2.6
                        while ora < quando { g.suono(0.05, ora: zero + ora); nomi += g.batti(zero + ora).map { $0.trovato.id }; ora += 0.25 }
                        detto += " " + w
                        g.ascolta(detto, definitivo: false, ora: zero + quando)
                    }
                }
            }
            XCTAssertEqual(g.posizione(zero + ora) ?? -1, ora + 140, accuracy: 2.5, "seme \(seme)")
            XCTAssertEqual(nomi, ["kate"], "seme \(seme)")
        }
    }

    func testMotoreMutoNonEPausa() {
        var d = Dado(s: 3)
        let b = puntata(&d), g = Guida(Copione(id: "x", nome: "", lingua: "it", fonte: "", battute: b), personaggi: [])
        _ = senti(g, b, 200, 260, spostata: 0, suono: true, &d)
        // Nessuna parola per 15 secondi, ma la TV si sente: resta agganciata
        for i in 0..<60 { let t = zero + 260 + Double(i) / 4; g.ascolta("", definitivo: false, ora: t); g.suono(0.05, ora: t); _ = g.batti(t) }
        XCTAssertNotNil(g.posizione(zero + 275))
        // Poi silenzio vero: in pochi secondi se ne accorge
        var fermo = 0.0
        while g.posizione(zero + 275 + fermo) != nil, fermo < 60 { g.suono(0.002, ora: zero + 275 + fermo); _ = g.batti(zero + 275 + fermo); fermo += 0.25 }
        XCTAssertLessThan(fermo, 9)
    }

    func testTraduzioneInCorso() {
        var d = Dado(s: 5)
        let b = puntata(&d)
        var c = Copione(id: "x", nome: "", lingua: "en", fonte: "", battute: b.map { Battuta(inizio: $0.inizio, fine: $0.fine, testo: "nothing here") })
        let g = Guida(c, personaggi: [])
        _ = senti(g, b, 100, 130, spostata: 0, &d)
        XCTAssertNil(g.posizione(zero + 130))
        for i in c.battute.indices { c.battute[i].tradotto = b[i].testo }
        g.aggiorna(c, personaggi: [])
        _ = senti(g, b, 130, 170, spostata: 0, &d)
        XCTAssertEqual(g.posizione(zero + 170) ?? -1, 170, accuracy: 2.5)
    }

    func testNomiAggiuntiInItaliano() {
        let p = Personaggio(id: "pm", personaggio: "Nicol", varianti: ["Nicol", "primo ministro"])
        let c = Copione(id: "x", nome: "", lingua: "en", fonte: "", battute: [
            Battuta(inizio: 0, fine: 1, testo: "The prime minister is here", tradotto: "Il primo ministro è qui"),
            Battuta(inizio: 2, fine: 3, testo: "Nicol!", tradotto: "Nicol!")])
        XCTAssertEqual(c.citazioni([p]).map { $0.trovato.id }, ["pm", "pm"])
    }

    func testAltroDialogoNonAggancia() {
        var d = Dado(s: 99)
        let b = puntata(&d), altra = puntata(&d)
        let g = Guida(Copione(id: "x", nome: "", lingua: "it", fonte: "", battute: b), personaggi: [])
        _ = senti(g, altra, 100, 400, spostata: 0, &d)
        XCTAssertNil(g.posizione(zero + 400))
    }

    func testNomiAlMomentoGiusto() {
        var d = Dado(s: 7)
        var b = puntata(&d)
        let i = b.firstIndex { $0.inizio > 300 }!, j = b.firstIndex { $0.inizio > 340 }!
        b[i] = Battuta(inizio: b[i].inizio, fine: b[i].fine, testo: b[i].testo + " Kate")
        b[j] = Battuta(inizio: b[j].inizio, fine: b[j].fine, testo: b[j].testo + " Hal")
        let g = Guida(Copione(id: "x", nome: "", lingua: "it", fonte: "", battute: b), personaggi: [kate, hal])
        XCTAssertEqual(g.nomi, 2)
        XCTAssertEqual(senti(g, b, 200, 330, spostata: 50, &d), ["kate"])
        XCTAssertEqual(senti(g, b, 330, 380, spostata: 50, &d), ["hal"])
        XCTAssertTrue(g.prevede("hal", ora: zero + 395))
        XCTAssertFalse(g.prevede("kate", ora: zero + 395))
    }

    func testLetturaSrt() {
        let srt = "\u{FEFF}1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>- [Kate] Ciao.</i>\r\n- HAL: Eccomi!\r\n\r\n2\r\n00:01:00,000 --> 00:01:02,000\r\n[musica]\r\n\r\n3\r\n01:00:00,000 --> 01:00:01,000\r\nAdvertise at www.OpenSubtitles.org\r\n\r\n4\r\n01:00:05,000 --> 01:00:06,000\r\nMr. Wyler?"
        XCTAssertEqual(Copione.leggi(srt), [Battuta(inizio: 1, fine: 2.5, testo: "Ciao. Eccomi!"), Battuta(inizio: 3605, fine: 3606, testo: "Mr. Wyler?")])
        XCTAssertEqual(Copione.leggi(Data("perché".utf8)), [])
        XCTAssertEqual(Copione.leggi(Data("1\n00:00:01,000 --> 00:00:02,000\nCos".utf8) + Data([0xEC, 0x20, 0xE8])).first?.testo, "Così è")
    }

    func citati(_ testo: String, _ p: [Personaggio], lingua: String = "en") -> [String] {
        Copione(id: "x", nome: "", lingua: lingua, fonte: "", battute: [Battuta(inizio: 0, fine: 1, testo: testo)])
            .citazioni(p).map { $0.trovato.id + ($0.trovato.ambigua ? "?" : "") }.sorted()
    }

    func testCognomiConTitolo() {
        XCTAssertEqual(citati("Mr. Wyler is here", [kate, hal]), ["hal"])
        XCTAssertEqual(citati("La signora Wyler è qui", [kate, hal], lingua: "it"), ["kate"])
        XCTAssertEqual(citati("Ambassador Wyler is here", [kate, hal]), ["hal?", "kate?"])
        XCTAssertEqual(citati("Kate Wyler is here", [kate, hal]), ["kate"])
        var ignoto = kate
        ignoto.genere = nil
        XCTAssertEqual(citati("Mrs. Wyler is here", [ignoto, hal]), ["kate"])
        XCTAssertEqual(citati("Mr. Wyler is here", [ignoto, hal]), ["hal"])
    }

    func testParoleInglesiComuni() {
        let will = Personaggio(id: "will", personaggio: "William", varianti: ["William", "Will"])
        XCTAssertEqual(citati("Will you come? I will.", [will]), [])
        XCTAssertEqual(citati("Listen, Will, come here", [will]), ["will"])
        XCTAssertEqual(citati("Kates and halls", [kate, hal]), [])
    }

    func testCopionePronto() {
        var c = Copione(id: "x", nome: "", lingua: "en", fonte: "", battute: [Battuta(inizio: 0, fine: 1, testo: "Hello")])
        XCTAssertFalse(c.pronto)
        c.battute[0].tradotto = "Ciao"
        XCTAssertTrue(c.pronto)
        XCTAssertEqual(try? JSONDecoder().decode(Copione.self, from: JSONEncoder().encode(c)), c)
    }
}
