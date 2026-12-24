import XCTest
@testable import Nucleo

/// I casi attesi sono generati dalla versione Python: le due devono dare lo stesso risultato.
final class NucleoTests: XCTestCase {
    struct Casi: Decodable {
        struct P: Decodable { let id: String; let personaggio: String; let varianti: [String]; let variantiAmbigue: [String] }
        struct F: Decodable { let testo: String; let attesi: [[String]] }
        let personaggi: [P]
        let frasi: [F]
        let wikitesto: String
        let cast: [[String]]
    }

    func casi() throws -> Casi {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "casi", withExtension: "json"))
        return try JSONDecoder().decode(Casi.self, from: Data(contentsOf: url))
    }

    func testVocabolario() {
        XCTAssertGreaterThan(Vocabolario.italiano.count, 10_000)
    }

    func testVarianti() throws {
        let c = try casi()
        let fatti = Varianti.assegna(c.personaggi.map { Personaggio(id: $0.id, personaggio: $0.personaggio) })
        for (p, atteso) in zip(fatti, c.personaggi) {
            XCTAssertEqual(p.varianti, atteso.varianti, atteso.personaggio)
            XCTAssertEqual(p.variantiAmbigue, atteso.variantiAmbigue, atteso.personaggio)
        }
    }

    func testRicerca() throws {
        let c = try casi()
        let ricerca = RicercaNomi(personaggi: c.personaggi.map {
            Personaggio(id: $0.id, personaggio: $0.personaggio, varianti: $0.varianti, variantiAmbigue: $0.variantiAmbigue)
        })
        for f in c.frasi {
            let trovati = ricerca.cerca(f.testo).map { [$0.id, $0.regola.descrizione, $0.sentito, $0.ambigua ? "forse" : "certo"] }
            XCTAssertEqual(Set(trovati), Set(f.attesi), f.testo)
        }
    }

    func testTestoProvvisorio() {
        let r = RicercaNomi(personaggi: [Personaggio(id: "k", personaggio: "Kate", varianti: ["Kate"])])
        XCTAssertEqual(r.cerca("dov'è Kate", provvisorio: true).count, 1)
        XCTAssertEqual(r.cerca("dov'è Keit", provvisorio: true).count, 0)
        XCTAssertEqual(r.cerca("dov'è Keit").count, 1)
        XCTAssertEqual(r.cerca("").count, 0)
    }

    func testCastWikipedia() throws {
        let c = try casi()
        let righe = Wikitesto.cast(Wikitesto.parametro(c.wikitesto, modelli: ["Film", "FictionTV"], nome: "attori"))
        XCTAssertEqual(righe.map { [$0.attore, $0.pagina ?? "", $0.personaggio] }, c.cast)
    }

    func testDoppioni() {
        let p = Varianti.prepara([Personaggio(personaggio: "Kate Wyler", attore: "Uno"), Personaggio(personaggio: "Kate Wyler", attore: "Due")])
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p[0].attore, "Uno, Due")
        XCTAssertEqual(p[0].id, "01-kate-wyler")
    }
}
