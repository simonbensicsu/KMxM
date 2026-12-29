import SwiftUI

/// Une todo: plan, motor, fuente de distancia, música y lo guardado en el teléfono.
final class Corredor: ObservableObject {
    @Published var plan: Plan { didSet { if plan != oldValue { Guardado.escribir(plan, "plan.json") } } }
    @Published private(set) var carrera: EstadoCarrera?
    @Published private(set) var historial: [EstadoCarrera]
    @Published private(set) var senal = ""
    @Published private(set) var sonando: String?
    @Published var aviso: String?
    @Published var velocidad = 60.0 { didSet { (fuente as? FuenteSimulada)?.kmPorHora = velocidad } }

    let musica: ControlMusica
    let voz = Voz()
    /// De quién es el mensaje que suena ahora.
    @Published private(set) var hablando: String?
    private var motor: Motor?
    private var fuente: FuenteDistancia?
    private var reloj: Timer?
    var alTerminar: (() -> Void)?

    init(musica: ControlMusica = MusicaApple(), recuperar: Bool = true) {
        self.musica = musica
        plan = Guardado.leer("plan.json") ?? Plan()
        historial = Guardado.leer("historial.json") ?? []
        if recuperar { recuperarCarrera() }
    }

    func iniciar(simulada: Bool, con otro: Plan? = nil) {
        guard carrera == nil else { return }
        let p = otro ?? plan
        guard !p.playlists.isEmpty || !p.activos.isEmpty || !p.mensajesActivos.isEmpty else {
            aviso = tr("Elige una playlist base o ajusta la canción de algún kilómetro.", "Choose a base playlist or set a song for a kilometer."); return
        }
        guard musica is MusicaApple == false || MusicaApple.permiso else {
            aviso = tr("Falta el permiso de Apple Music. Ábrelo en Revisar antes de correr.", "Apple Music permission is missing. Open Pre-run check."); return
        }
        guard simulada || GPS().permitido else {
            aviso = tr("Falta el permiso de ubicación. Ábrelo en Revisar antes de correr.", "Location permission is missing. Open Pre-run check."); return
        }
        let m = Motor.nueva(plan: p, simulada: simulada, musica: musica, voz: voz)
        conectar(m)
        m.arrancar()
        carrera = m.estado
    }

    private func recuperarCarrera() {
        guard var e: EstadoCarrera = Guardado.leer("carrera.json") else { return }
        if e.fase == .terminada || Date().timeIntervalSince(e.guardado) > 3 * 3600 {
            if e.fase != .terminada {
                e.fase = .terminada
                e.registro.append(Registro(hora: e.guardado, km: e.km, texto: tr("La app se cerró y no se volvió a abrir a tiempo", "The app closed and wasn't reopened in time"), tipo: .mal))
            }
            archivar(e)
            return
        }
        let m = Motor(estado: e, musica: musica, voz: voz)
        conectar(m)
        m.recuperar()
        carrera = m.estado
        aviso = tr("Recuperé tu carrera en \(String(format: "%.2f", m.estado.km)) km.", "Your run was recovered at \(String(format: "%.2f", m.estado.km)) km.")
    }

    private func conectar(_ m: Motor) {
        let e = m.estado
        (musica as? MusicaApple)?.preparar(e.plan, semilla: e.semilla)
        m.alGuardar = { Guardado.escribir($0, "carrera.json") }
        let f: FuenteDistancia = e.simulada ? FuenteSimulada(kmPorHora: velocidad, enPausa: e.fase == .pausada)
                                            : FuenteGPS(medidor: e.medidor, enPausa: e.fase == .pausada)
        f.alAvanzar = { [weak self, weak m] metros, medidor in
            guard let self, let m else { return }
            m.avanzar(metros: metros, medidor: medidor)
            self.carrera = m.estado
        }
        motor = m; fuente = f
        f.iniciar()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.pulso() }
        RunLoop.main.add(t, forMode: .common)
        reloj = t
    }

    private func pulso() {
        guard let motor else { return }
        motor.pulso()
        carrera = motor.estado
        senal = fuente?.senal ?? ""
        hablando = voz.actual?.nombre
        let e = musica.estado
        sonando = e.sonando ? e.titulo : nil
    }

    func pausar() { motor?.pausar(); fuente?.pausar(); carrera = motor?.estado }
    func continuar() { motor?.continuar(); fuente?.continuar(); carrera = motor?.estado }

    func terminar() {
        guard let motor else { return }
        reloj?.invalidate(); reloj = nil
        fuente?.terminar(); fuente = nil
        motor.terminar()
        archivar(motor.estado)
        self.motor = nil
        carrera = nil
        alTerminar?()
    }

    private func archivar(_ e: EstadoCarrera) {
        historial.insert(e, at: 0)
        historial = Array(historial.prefix(50))
        Guardado.escribir(historial, "historial.json")
        Guardado.borrar("carrera.json")
    }

    func borrarHistorial(_ i: IndexSet) {
        historial.remove(atOffsets: i)
        Guardado.escribir(historial, "historial.json")
    }
}

enum Guardado {
    static let carpeta: URL = {
        let u = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static func leer<T: Decodable>(_ nombre: String) -> T? {
        (try? Data(contentsOf: carpeta.appending(path: nombre))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    /// Se puede escribir también con el iPhone bloqueado.
    static func escribir<T: Encodable>(_ v: T, _ nombre: String) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        try? d.write(to: carpeta.appending(path: nombre), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func borrar(_ nombre: String) { try? FileManager.default.removeItem(at: carpeta.appending(path: nombre)) }
}
