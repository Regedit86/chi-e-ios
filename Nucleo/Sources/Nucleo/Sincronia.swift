import Foundation

/// Capisce a che punto della puntata siamo, confrontando quello che si sente con i sottotitoli.
///
/// Ogni parola sentita "vota" i punti in cui compare nei sottotitoli. I voti giusti cadono tutti sullo stesso
/// scarto fra orologio e puntata, quelli casuali si disperdono. Così bastano poche parole capite bene.
public final class Sincronia {
    static let ritmo = 2.6          // parole al secondo, per le parole arrivate tutte insieme
    static let memoria = 90.0       // secondi di ascolto che contano
    static let meta = 30.0          // dopo questi secondi un voto vale la metà
    static let tolleranza = 2.5     // differenza ammessa fra due voti concordi
    static let minimo = 14.0        // forza richiesta per agganciarsi
    static let distacco = 1.7       // quanto il punto migliore deve battere il secondo
    static let conferma = 2.0       // secondi di conferma prima di spostarsi dopo una pausa o un salto

    private struct Voto { let ora: Double; let scarto: Double; let peso: Double }

    private let battute: [Battuta]
    private var dove: [String: [Double]] = [:]
    private var coppie: [String: [Double]] = [:]

    private var fissi: [Voto] = []
    private var correnti: [Voto] = []       // la frase in corso, ricalcolata a ogni aggiornamento
    private var tempi: [Double] = []        // quando è arrivata ogni parola della frase in corso
    private var sentite: [Double] = []
    private var ultimaVoce: Double?
    private var scarto: Double?
    private var candidato: (scarto: Double, da: Double)?
    public private(set) var agganciata = false

    public init(_ copione: Copione) {
        battute = copione.battute
        for b in battute {
            let p = Sincronia.radici(copione.detto(b))
            for (i, x) in p.enumerated() {
                let q = b.inizio + (b.fine - b.inizio) * (Double(i) + 0.5) / Double(p.count)
                dove[x, default: []].append(q)
                if i > 0 { coppie[p[i - 1] + " " + x, default: []].append(q) }
            }
        }
    }

    /// "parlato" e "parlano" valgono come la stessa parola.
    static func radici(_ t: String) -> [String] {
        Testo.senzaAccenti(t).split { !($0.isLetter || $0.isNumber) }.map { String($0.prefix(5)) }
    }

    /// Il punto della puntata in secondi, o niente se non è sicuro.
    public func posizione(_ ora: Double) -> Double? { agganciata ? scarto.map { ora + $0 } : nil }

    /// - Parameter testo: tutta la frase in corso, che il motore rimanda più volte finché non è definitiva.
    public func ascolta(_ testo: String, definitivo: Bool, ora: Double) {
        let p = Sincronia.radici(testo)
        let nuove = p.count - tempi.count
        if nuove > 0 {
            let prima = tempi.last ?? -.infinity
            for k in 0..<nuove { tempi.append(max(prima, ora - Double(nuove - 1 - k) / Sincronia.ritmo)) }
            sentite += Array(repeating: ora, count: nuove)
            ultimaVoce = ora
        } else if nuove < 0 {
            tempi.removeLast(-nuove)
        }
        correnti = []
        // Quando il motore si incanta ripete la stessa parola: non è una prova
        for (i, x) in p.enumerated() where i == 0 || x != p[i - 1] {
            vota(dove[x], tempi[i], 5, ora)
            if i > 0 { vota(coppie[p[i - 1] + " " + x], tempi[i], 7, ora) }
        }
        if definitivo {
            fissi += correnti
            correnti = []
            tempi = []
        }
        fissi.removeAll { ora - $0.ora > Sincronia.memoria }
        sentite.removeAll { ora - $0 > 45 }
        valuta(ora)
    }

    /// Da chiamare di continuo: se i sottotitoli prevedono dialoghi e non si sente nessuno, il video è fermo.
    public func controlla(_ ora: Double) {
        guard agganciata, let scarto, let voce = ultimaVoce else { return }
        let da = voce + scarto, a = ora + scarto
        guard a - da > 9 else { return }
        var previsti = 0.0
        for b in battute where b.fine > da && b.inizio < a { previsti += min(b.fine, a) - max(b.inizio, da) }
        if previsti > 9 { sospendi() }
    }

    /// L'ascolto è ripartito: la frase in corso non verrà più chiusa.
    public func nuovaFrase() {
        correnti = []
        tempi = []
    }

    private func sospendi() {
        agganciata = false
        candidato = nil
        fissi = []
        correnti = []
        sentite = []
    }

    private func vota(_ punti: [Double]?, _ quando: Double, _ base: Double, _ ora: Double) {
        guard let punti, punti.count <= 15 else { return }      // le parole che tornano sempre non aiutano
        for q in punti { correnti.append(Voto(ora: quando, scarto: q - quando, peso: base / Double(punti.count))) }
    }

    private func valuta(_ ora: Double) {
        let voti = (fissi + correnti).map { (s: $0.scarto, w: $0.peso * pow(0.5, (ora - $0.ora) / Sincronia.meta)) }.sorted { $0.s < $1.s }
        guard !voti.isEmpty else { return }
        var somme: [(forza: Double, centro: Double)] = []
        var j = 0, totale = 0.0, forza = 0.0, primo = 0, ultimo = 0
        for (i, v) in voti.enumerated() {
            totale += v.w
            while v.s - voti[j].s > 2 * Sincronia.tolleranza { totale -= voti[j].w; j += 1 }
            somme.append((totale, (v.s + voti[j].s) / 2))
            if totale > forza { forza = totale; primo = j; ultimo = i }
        }
        let gruppo = voti[primo...ultimo]
        let centro = gruppo.reduce(0) { $0 + $1.s * $1.w } / gruppo.reduce(0) { $0 + $1.w }
        let secondo = somme.filter { abs($0.centro - centro) > 12 }.map { $0.forza }.max() ?? 0

        if forza >= Sincronia.minimo && forza >= Sincronia.distacco * secondo {
            if let s = scarto, abs(centro - s) < 4 {
                scarto = centro
                agganciata = true
                candidato = nil
            } else if let c = candidato, abs(centro - c.scarto) < 5 {
                if ora - c.da >= Sincronia.conferma {
                    scarto = centro
                    agganciata = true
                    candidato = nil
                    fissi.removeAll { abs($0.scarto - centro) > 8 }
                }
            } else {
                candidato = (centro, ora)
            }
        }
        // Si parla, ma non di questa puntata: pubblicità, un'altra scena o gente nella stanza
        if agganciata, let s = scarto, sentite.count >= 45,
           voti.filter({ abs($0.s - s) <= Sincronia.tolleranza }).reduce(0, { $0 + $1.w }) < 5 { sospendi() }
    }
}

/// Fa scorrere i nomi dei sottotitoli insieme alla puntata.
public final class Guida {
    /// La trascrizione arriva con un po' di ritardo rispetto alla voce.
    static let ritardo = 0.8

    private let sincronia: Sincronia
    private let citazioni: [Citazione]
    private var fino: Double?

    public init(_ copione: Copione, personaggi: [Personaggio]) {
        sincronia = Sincronia(copione)
        citazioni = copione.citazioni(personaggi)
    }

    public var nomi: Int { citazioni.filter { !$0.trovato.ambigua }.count }

    public func posizione(_ ora: Date) -> Double? { sincronia.posizione(ora.timeIntervalSince1970).map { $0 + Guida.ritardo } }

    public func ascolta(_ testo: String, definitivo: Bool, ora: Date) {
        sincronia.ascolta(testo, definitivo: definitivo, ora: ora.timeIntervalSince1970)
    }

    public func nuovaFrase() { sincronia.nuovaFrase() }

    /// I nomi pronunciati dall'ultima volta.
    public func batti(_ ora: Date) -> [Citazione] {
        sincronia.controlla(ora.timeIntervalSince1970)
        guard let p = posizione(ora) else { return [] }
        // Appena agganciati, o dopo un salto, si recuperano solo gli ultimi secondi
        let da = fino.map { abs(p - $0) > 6 ? p - 3 : $0 } ?? p - 3
        guard p > da else { return [] }
        fino = p
        return citazioni.filter { $0.quando > da && $0.quando <= p }
    }

    /// Vero se i sottotitoli nominano questo personaggio qui intorno.
    public func prevede(_ id: String, ora: Date) -> Bool {
        guard let p = posizione(ora) else { return false }
        return citazioni.contains { $0.trovato.id == id && abs($0.quando - p) < 12 }
    }
}
