import XCTest
@testable import Nucleo

final class RegiaTests: XCTestCase {
    let zero = Date(timeIntervalSince1970: 1_000_000)
    let ricerca = RicercaNomi(personaggi: [
        Personaggio(id: "kate", personaggio: "Kate Wyler", varianti: ["Kate Wyler", "Kate"], variantiAmbigue: ["Wyler"]),
        Personaggio(id: "hal", personaggio: "Hal Wyler", varianti: ["Hal Wyler", "Hal"], variantiAmbigue: ["Wyler"]),
        Personaggio(id: "stuart", personaggio: "Stuart Hayford", varianti: ["Stuart Hayford", "Stuart", "Hayford"])
    ])

    func regia(_ cambia: (inout Preferenze) -> Void = { _ in }) -> Regia {
        var p = Preferenze()
        cambia(&p)
        return Regia(preferenze: p)
    }

    func senti(_ r: inout Regia, _ testo: String, _ s: Double, definitivo: Bool = false) {
        r.ricevi(ricerca.cerca(testo, provvisorio: !definitivo), definitivo: definitivo, ora: zero + s)
    }

    func inizio(_ r: Regia) -> Double? { r.scheda.map { $0.inizio.timeIntervalSince(zero) } }

    func testFraseLungaNonRiparte() {
        for modo in Preferenze.Ripetuto.allCases {
            var r = regia { $0.ripetuto = modo }
            for i in 0...40 { senti(&r, "ho visto Kate ieri" + String(repeating: " e poi", count: i), Double(i) / 2) }
            senti(&r, "Ho visto Kate ieri e poi", 21, definitivo: true)
            XCTAssertEqual(inizio(r), 0, "\(modo)")
            r.aggiorna(zero + 31)
            XCTAssertNil(r.scheda)
        }
    }

    func testFraseAncoraApertaDopoLaScadenza() {
        var r = regia()
        for i in 0...50 { senti(&r, "ho visto Kate ieri" + String(repeating: " e poi", count: i), Double(i)) }
        XCTAssertNil(r.scheda)
        senti(&r, "ho visto Kate ieri e poi e poi e adesso Kate", 51)
        XCTAssertEqual(inizio(r), 51)
    }

    func testNomeRidetto() {
        var fermo = regia(), riparte = regia { $0.ripetuto = .riparte }
        for t in [("Kate vieni", 0.0), ("Dove vai Kate", 12.0)] {
            senti(&fermo, t.0, t.1, definitivo: true)
            senti(&riparte, t.0, t.1, definitivo: true)
        }
        XCTAssertEqual(inizio(fermo), 0)
        XCTAssertEqual(inizio(riparte), 12)
    }

    func testCitazioneRimessaNellaFraseDopo() {
        var r = regia { $0.ripetuto = .riparte }
        senti(&r, "ciao Kate senti anche Kate", 0)
        senti(&r, "Ciao Kate.", 2, definitivo: true)
        senti(&r, "senti anche Kate", 2.5)
        XCTAssertEqual(inizio(r), 0)
    }

    func testAttesaPrimaDelCambio() {
        var r = regia()
        senti(&r, "Kate e Stuart", 0)
        XCTAssertEqual(r.scheda?.trovato.id, "kate")
        r.aggiorna(zero + 3)
        XCTAssertEqual(r.scheda?.trovato.id, "kate")
        r.aggiorna(zero + 4)
        XCTAssertEqual(r.scheda?.trovato.id, "stuart")
        XCTAssertEqual(r.recenti.map { $0.id }, ["stuart", "kate"])

        var subito = regia { $0.minimo = 0 }
        senti(&subito, "Kate", 0)
        senti(&subito, "Kate e Stuart", 1)
        XCTAssertEqual(subito.scheda?.trovato.id, "stuart")
    }

    func testSchedaFissa() {
        var r = regia { $0.fissa = true }
        senti(&r, "Kate", 0, definitivo: true)
        r.aggiorna(zero + 5000)
        XCTAssertEqual(r.scheda?.trovato.id, "kate")
        senti(&r, "Stuart", 5001, definitivo: true)
        XCTAssertEqual(r.scheda?.trovato.id, "stuart")
    }

    func testIncerti() {
        var piccoli = regia(), nascosti = regia { $0.incerti = .nascosti }, grandi = regia { $0.incerti = .grandi }
        for f in [("La signora Wyler", 0.0)] {
            senti(&piccoli, f.0, f.1, definitivo: true)
            senti(&nascosti, f.0, f.1, definitivo: true)
            senti(&grandi, f.0, f.1, definitivo: true)
        }
        XCTAssertNil(piccoli.scheda)
        XCTAssertEqual(piccoli.recenti.count, 2)
        XCTAssertNil(nascosti.scheda)
        XCTAssertTrue(nascosti.recenti.isEmpty)
        XCTAssertNotNil(grandi.scheda)
    }

    func testCitazioni() {
        XCTAssertEqual(ricerca.cerca("Kate Wyler è qui").first { $0.id == "kate" }?.citazioni, 1)
        XCTAssertEqual(ricerca.cerca("Kate è qui, chiama Kate").first?.citazioni, 2)
    }

    func testPrecisione() {
        func trova(_ t: String, _ p: Preferenze.Precisione) -> Int { ricerca.cerca(t, precisione: p).count }
        XCTAssertEqual(trova("chiama Keit", .severa), 1)
        XCTAssertEqual(trova("chiama keit", .severa), 0)
        XCTAssertEqual(trova("chiama keit", .normale), 1)
        XCTAssertEqual(trova("chiama Steward", .severa), 0)
        XCTAssertEqual(trova("chiama Steward", .permissiva), 1)
    }

    func testTogli() {
        var r = regia()
        senti(&r, "Kate", 0)
        r.togli("kate")
        XCTAssertNil(r.scheda)
        XCTAssertTrue(r.recenti.isEmpty)
    }

    func testPreferenze() throws {
        var p = Preferenze()
        p.durata = 45
        p.incerti = .grandi
        p.sala = true
        XCTAssertEqual(Preferenze.leggi(try JSONEncoder().encode(p)), p)
        let parziali = Preferenze.leggi(Data(#"{"durata":60,"incerti":"boh","vecchia":1}"#.utf8))
        XCTAssertEqual(parziali.durata, 60)
        XCTAssertEqual(parziali.incerti, .piccoli)
        XCTAssertEqual(Preferenze.leggi(Data()), Preferenze())
    }

    func testTitoloDellaPrimaVersione() throws {
        let vecchio = #"{"slug":"a","titolo":"A","anno":"","fonte":"","pagina":"","locandina":"","personaggi":[{"id":"1","personaggio":"K","attore":"","foto":"","fotoAttore":"","varianti":[],"variantiAmbigue":[]}]}"#
        XCTAssertEqual(try JSONDecoder().decode(Titolo.self, from: Data(vecchio.utf8)).principali, ["1"])
    }
}
