import Foundation

public enum Vocabolario {
    /// Parole italiane frequenti: una parola di questo elenco non viene mai scambiata per un nome simile.
    public static let italiano: Set<String> = {
        guard let url = Bundle.module.url(forResource: "parole_it", withExtension: "txt"),
              let testo = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return Set(testo.split(whereSeparator: { $0.isWhitespace }).map(String.init))
    }()

    /// Parole che sono anche nomi: valgono come nome solo con la maiuscola.
    static let comuni = insieme("abate ad ada ah ai al alba allegra amato ambra angelo asia aurora bella ben bianca bianco bruno candida case ce celeste che chi chiara chiaro ci clemente clemenza col con conte corvo costa costanza cui da dai dal dalia dan de dei del di dio diva dolce domenica don dora duca due ed era ero eva fa fai faith falco far fausto felice fiamma fiore forte fortuna fra franco fu gemma gia gino gioia gli gloria grande grazia grillo guido ha hai ho hope il in india io iris la le lea lei leone li libero lina linda lo lola lui luna lupo ma mai mara marchese mare margherita marina massima massimo may me mi mia mie mino mio mira modesto monti ne nei nel nera nero nina nino no noi non norma ok oliva olivo ora ore orso pace page papa park pepe per perla pia pina pino pio placido po poi post primo principe prospero qui re regina rita rocco rosa rossi sa sai sale salvo sam san santo sara se secondo sei serena sereno severo si sia so sole speranza sta stella sto su sua sud sue sul suo te terzo ti tina toro tosca tra tre tu tua tuo un una uno uso va vera verdi vi via viola vittoria vittorio voi will")

    static let onorifici = insieme("agent agente aunt avvocato brother cap capitano capt captain chief col colonel colonnello commissario cpt deputy det detective doc don donna dottor dottoressa dr father fra general generale giudice inspector ispettore judge king lady lieutenant lord lt madame maggiore major miss mr mrs ms nonna nonno officer padre president presidente prince princess principe principessa prof professor professore queen re regina sceriffo senator senatore sergeant sergente sgt sheriff signor signora sindaco sir sister special suor tenente uncle zia zio")

    static let particelle = insieme("de di da del della van von der la le lo el al")

    static let diminutivi: [String: [String]] = [
        "walter": ["Walt"],
        "michael": ["Mike"],
        "thomas": ["Tom", "Tommy"],
        "james": ["Jim", "Jimmy"],
        "william": ["Will", "Bill"],
        "robert": ["Bob", "Bobby"],
        "richard": ["Rick"],
        "edward": ["Eddie"],
        "joseph": ["Joe"],
        "charles": ["Charlie"],
        "daniel": ["Danny"],
        "samuel": ["Sam"],
        "anthony": ["Tony"],
        "elizabeth": ["Liz", "Beth"],
        "katherine": ["Kate"],
        "catherine": ["Cathy"],
        "jennifer": ["Jenny", "Jen"],
        "margaret": ["Maggie"],
        "rebecca": ["Becky"],
        "alexander": ["Alex"],
        "nicholas": ["Nick"],
        "christopher": ["Chris"],
        "matthew": ["Matt"],
        "andrew": ["Andy"],
        "steven": ["Steve"],
        "patricia": ["Pat"]
    ]

    private static func insieme(_ t: String) -> Set<String> { Set(t.split(separator: " ").map(String.init)) }
}
