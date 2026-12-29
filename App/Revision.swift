import MediaPlayer
import UIKit

/// tr("Revisar antes de correr", "Pre-run check").
final class Revision: ObservableObject {
    enum Estado { case bien, mal, atencion, esperando }
    struct Fila: Identifiable { let id: String; var estado: Estado; var detalle: String }

    @Published var filas: [Fila] = []
    @Published var probando = false
    @Published var resultados: [Fila] = []

    private let gps = GPS()
    private var precision: Double?
    private var plan = Plan()
    private var tarea: Task<Void, Never>?

    func empezar(_ plan: Plan) {
        self.plan = plan
        gps.alCambiarPermiso = { [weak self] in self?.gps.encender(fondo: false); self?.actualizar() }
        gps.alRecibir = { [weak self] l in
            guard -l.timestamp.timeIntervalSinceNow < 10 else { return }
            self?.precision = l.horizontalAccuracy; self?.actualizar()
        }
        gps.encender(fondo: false)
        UIDevice.current.isBatteryMonitoringEnabled = true
        actualizar()
    }

    /// Se calcula una vez al abrir; recorrer las playlists en cada punto de GPS sería lento.
    private lazy var filasPlaylists: [Fila] = {
        guard !plan.playlists.isEmpty else {
            return [Fila(id: tr("Playlist base", "Base playlist"), estado: .atencion, detalle: tr("Sin elegir: habrá silencio entre canciones", "Not chosen: silence between songs"))]
        }
        let todas = MusicaApple.playlists()
        return plan.playlists.map { ref in
            guard let p = todas.first(where: { $0.persistentID == ref.id }) else {
                return Fila(id: "Playlist \(ref.nombre)", estado: .mal, detalle: tr("Ya no la encuentro. Elígela otra vez", "Can't find it anymore. Choose it again"))
            }
            let n = p.items.filter { !$0.isCloudItem }.count
            return Fila(id: "Playlist \(ref.nombre)", estado: n == p.count ? .bien : n == 0 ? .mal : .atencion, detalle: tr("\(n) de \(p.count) canciones descargadas", "\(n) of \(p.count) songs downloaded"))
        }
    }()

    func acabar() { tarea?.cancel(); gps.apagar() }

    func pedirPermisos() {
        let negada = MPMediaLibrary.authorizationStatus() == .denied || (!gps.permitido && !gps.sinDecidir)
        if negada, let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u); return }
        MPMediaLibrary.requestAuthorization { _ in
            DispatchQueue.main.async { self.gps.pedirPermiso(); self.actualizar() }
        }
    }

    var faltanPermisos: Bool { !gps.permitido || !MusicaApple.permiso }

    func actualizar() {
        var f: [Fila] = []
        f.append(Fila(id: tr("Permiso de ubicación", "Location permission"), estado: gps.permitido ? (gps.exacto ? .bien : .mal) : .mal,
                      detalle: !gps.permitido ? tr("Falta", "Missing") : gps.exacto ? tr("Listo", "Done") : tr("Activa Ubicación exacta en Configuración", "Turn on Precise Location in Settings")))
        if gps.permitido {
            if let p = precision, p > 0 {
                f.append(Fila(id: tr("Señal de GPS", "GPS signal"), estado: p <= 15 ? .bien : .atencion,
                              detalle: tr("Precisión de \(Int(p.rounded())) m", "Accurate to \(Int(p.rounded())) m") + (p <= 15 ? "" : tr(". Sal a cielo abierto", ". Move to open sky"))))
            } else { f.append(Fila(id: tr("Señal de GPS", "GPS signal"), estado: .esperando, detalle: tr("Buscando…", "Searching…"))) }
        }
        f.append(Fila(id: tr("Permiso de Apple Music", "Apple Music permission"), estado: MusicaApple.permiso ? .bien : .mal, detalle: MusicaApple.permiso ? tr("Listo", "Done") : tr("Falta", "Missing")))
        if MusicaApple.permiso {
            f += filasPlaylists
            let faltan = plan.activos.filter { MusicaApple.item($0.cancion.id) == nil }
            f.append(Fila(id: tr("Canciones programadas", "Songs set"), estado: plan.activos.isEmpty ? .atencion : faltan.isEmpty ? .bien : .mal,
                          detalle: plan.activos.isEmpty ? tr("Ninguna todavía", "None yet") : faltan.isEmpty ? tr("\(plan.activos.count) encontradas", "\(plan.activos.count) found")
                              : tr("No encuentro: ", "Can't find: ") + faltan.map(\.cancion.titulo).joined(separator: ", ")))
        }
        if !plan.mensajesActivos.isEmpty {
            let malos = plan.mensajesActivos.filter { !Voz.sirve($0) }
            f.append(Fila(id: tr("Mensajes de voz", "Voice messages"), estado: malos.isEmpty ? .bien : .mal,
                          detalle: malos.isEmpty ? tr("\(plan.mensajesActivos.count) listos", "\(plan.mensajesActivos.count) ready")
                              : tr("No puedo abrir: ", "Can't open: ") + malos.map(\.nombre).joined(separator: ", ")))
        }
        let b = UIDevice.current.batteryLevel
        if b >= 0 { f.append(Fila(id: tr("Batería", "Battery"), estado: b >= 0.5 ? .bien : .atencion, detalle: "\(Int((b * 100).rounded())) %")) }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            f.append(Fila(id: tr("Modo de bajo consumo", "Low Power Mode"), estado: .atencion, detalle: tr("Apágalo para que el GPS mida mejor", "Turn it off for better GPS")))
        }
        filas = f
    }

    /// Pone unos segundos cada canción. En modo avión, confirma que de verdad están descargadas.
    func probarCanciones() {
        guard !probando else { return }
        probando = true; resultados = []
        let m = MusicaApple()
        m.preparar(plan, semilla: 1)
        tarea = Task { @MainActor in
            var vistas = Set<UInt64>()
            for p in plan.activos where vistas.insert(p.cancion.id).inserted {
                m.poner(cancion: p.cancion.id, inicio: p.inicio, despuesDe: nil)
                var bien = false
                for _ in 0..<16 where !bien {
                    try? await Task.sleep(for: .milliseconds(500))
                    if Task.isCancelled { m.parar(); probando = false; return }
                    let e = m.estado
                    bien = e.sonando && (e.id == p.cancion.id || e.titulo == p.cancion.titulo) && m.segundo > (p.inicio ?? 0) + 1
                }
                resultados.append(Fila(id: p.cancion.titulo, estado: bien ? .bien : .mal, detalle: bien ? tr("Suena", "Plays") : tr("No sonó. Descárgala en Música", "Didn't play. Download it in Music")))
            }
            m.parar()
            probando = false
        }
    }
}
