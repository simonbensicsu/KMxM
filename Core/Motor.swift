import Foundation

struct EstadoMusica: Equatable {
    var sonando = false
    var id: UInt64?
    var titulo: String?
}

/// Lo único que el motor sabe de la música. Hoy lo cumple Apple Music.
protocol ControlMusica: AnyObject {
    var estado: EstadoMusica { get }
    func esDePlaylist(_ id: UInt64) -> Bool
    /// Pone la canción (si hay) y, detrás, la playlist a partir de donde iba.
    /// `inicio` es el segundo donde arranca la canción.
    func poner(cancion: UInt64?, inicio: Double?, despuesDe ultima: UInt64?)
    func parar()
}

/// Reproduce los mensajes de voz encima de la música.
protocol ControlVoz: AnyObject {
    var hablando: Bool { get }
    /// Devuelve false si no pudo empezar.
    func decir(_ m: Mensaje) -> Bool
    func callar()
}

struct Registro: Codable, Equatable, Identifiable {
    enum Tipo: String, Codable { case info, bien, mal }
    var id = UUID()
    var hora: Date
    var km: Double
    var texto: String
    var tipo: Tipo
}

struct Orden: Codable, Equatable {
    var punto: Punto?          // nil = playlist base
    var desde: Date
    var intentos = 0
    var ultimo = Date.distantPast
}

enum Fase: String, Codable { case corriendo, pausada, terminada }

/// Todo lo necesario para seguir la carrera si la app se cierra.
struct EstadoCarrera: Codable, Identifiable {
    var id = UUID()
    var plan: Plan
    var simulada = false
    var inicio: Date
    var fase = Fase.corriendo
    var metros = 0.0
    var segundos = 0.0
    var disparados: Set<UUID> = []
    var pendiente: Orden?
    /// Opcional para poder leer carreras guardadas antes de que existieran los mensajes.
    var porDecir: [Mensaje]?
    var actual: Punto?
    var ultimaPlaylist: UInt64?
    var semilla = UInt64.random(in: 1...UInt64.max)
    var medidor = Medidor()
    var registro: [Registro] = []
    var guardado: Date

    var km: Double { metros / 1000 }
    var siguiente: Punto? { plan.activos.first { !disparados.contains($0.id) } }
}

/// Decide qué canción toca según la distancia. No sabe de GPS, de Garmin ni de Apple Music.
final class Motor {
    static let intentosMaximos = 4
    static let esperaReintento = 5.0

    private(set) var estado: EstadoCarrera
    private let musica: ControlMusica
    private let voz: ControlVoz?
    /// Se llama cuando hay que guardar en el teléfono.
    var alGuardar: ((EstadoCarrera) -> Void)?
    private var ultimoPulso: Date
    private var ultimoGuardado: Date
    private var calladaDesde: Date?

    init(estado: EstadoCarrera, musica: ControlMusica, voz: ControlVoz? = nil) {
        self.estado = estado
        self.musica = musica
        self.voz = voz
        ultimoPulso = estado.guardado
        ultimoGuardado = estado.guardado
    }

    static func nueva(plan: Plan, simulada: Bool, musica: ControlMusica, voz: ControlVoz? = nil, ahora: Date = Date()) -> Motor {
        Motor(estado: EstadoCarrera(plan: plan, simulada: simulada, inicio: ahora, guardado: ahora), musica: musica, voz: voz)
    }

    func arrancar(ahora: Date = Date()) {
        anotar(estado.simulada ? tr("Simulación iniciada", "Simulation started") : tr("Carrera iniciada", "Run started"), .info, ahora)
        if !estado.plan.playlists.isEmpty { estado.pendiente = Orden(punto: nil, desde: ahora) }
        pulso(ahora: ahora)
        guardar(ahora)
    }

    /// Después de que la app se cerró: sigue sin repetir canciones.
    func recuperar(ahora: Date = Date()) {
        anotar(tr("Carrera recuperada", "Run recovered"), .info, ahora)
        if let p = estado.pendiente, p.punto != nil, ahora.timeIntervalSince(p.desde) > 120 {
            fallo(p, ahora); estado.pendiente = nil
        }
        // Un mensaje que llegaría minutos tarde ya no tiene sentido.
        if ahora.timeIntervalSince(estado.guardado) > 120 {
            estado.porDecir?.forEach { anotarMensaje($0, false, ahora) }
            estado.porDecir = nil
        }
        if estado.pendiente == nil, !musica.estado.sonando, estado.fase == .corriendo, !estado.plan.playlists.isEmpty {
            estado.pendiente = Orden(punto: nil, desde: ahora)
        }
        pulso(ahora: ahora)
        guardar(ahora)
    }

    func avanzar(metros: Double, medidor: Medidor? = nil, ahora: Date = Date()) {
        guard estado.fase == .corriendo else { return }
        if let medidor { estado.medidor = medidor }
        guard metros > 0 else { return }
        let antes = Int(estado.km)
        estado.metros += metros
        // Para comparar después con el reloj.
        if Int(estado.km) > antes {
            let tiempo = estado.segundos + max(0, ahora.timeIntervalSince(ultimoPulso))
            anotar(tr("Kilómetro \(Int(estado.km)) en \(textoTiempo(tiempo))", "Kilometer \(Int(estado.km)) in \(textoTiempo(tiempo))"), .info, ahora)
        }
        let llego = { (id: UUID, km: Double) in !self.estado.disparados.contains(id) && km * 1000 <= self.estado.metros + 0.001 }
        let mensajes = estado.plan.mensajesActivos.filter { llego($0.id, $0.km) }
        let alcanzados = estado.plan.activos.filter { llego($0.id, $0.km) }
        if !mensajes.isEmpty {
            mensajes.forEach { estado.disparados.insert($0.id) }
            estado.porDecir = (estado.porDecir ?? []) + mensajes
            guardar(ahora)
        }
        defer { atenderMensajes(ahora) }
        guard let toca = alcanzados.last else { return }
        // Se marcan antes de poner la música: si la app se cierra aquí, no se repiten.
        alcanzados.forEach { estado.disparados.insert($0.id) }
        for p in alcanzados.dropLast() {
            anotar(tr("\(p.cancion.titulo): saltada, dos puntos llegaron juntos", "\(p.cancion.titulo): skipped, two points came together"), .mal, ahora)
        }
        if let anterior = estado.pendiente, anterior.punto != nil { fallo(anterior, ahora) }
        estado.pendiente = Orden(punto: toca, desde: ahora)
        guardar(ahora)
        atenderPendiente(ahora)
    }

    func pausar(ahora: Date = Date()) {
        guard estado.fase == .corriendo else { return }
        pulso(ahora: ahora)
        estado.fase = .pausada
        estado.medidor.reiniciar()
        anotar(tr("Pausa", "Paused"), .info, ahora)
        guardar(ahora)
    }

    func continuar(ahora: Date = Date()) {
        guard estado.fase == .pausada else { return }
        ultimoPulso = ahora
        estado.fase = .corriendo
        anotar(tr("Continúa", "Resumed"), .info, ahora)
        guardar(ahora)
    }

    func terminar(ahora: Date = Date()) {
        guard estado.fase != .terminada else { return }
        pulso(ahora: ahora)
        if let p = estado.pendiente, p.punto != nil { fallo(p, ahora) }
        estado.porDecir?.forEach { anotarMensaje($0, false, ahora) }
        estado.porDecir = nil
        estado.pendiente = nil
        estado.actual = nil
        estado.fase = .terminada
        anotar(tr("Terminada: \(String(format: "%.2f", estado.km)) km en \(textoTiempo(estado.segundos))", "Finished: \(String(format: "%.2f", estado.km)) km in \(textoTiempo(estado.segundos))"), .info, ahora)
        if estado.simulada { voz?.callar(); musica.parar() }
        guardar(ahora)
    }

    /// Una vez por segundo: tiempo, reintentos y seguimiento de lo que suena.
    func pulso(ahora: Date = Date()) {
        guard estado.fase != .terminada else { return }
        if estado.fase == .corriendo { estado.segundos += max(0, ahora.timeIntervalSince(ultimoPulso)) }
        ultimoPulso = ahora
        atenderPendiente(ahora)
        atenderMensajes(ahora)
        seguirMusica(ahora)
        if ahora.timeIntervalSince(ultimoGuardado) >= 5 { guardar(ahora) }
    }

    private func atenderPendiente(_ ahora: Date) {
        guard var orden = estado.pendiente else { return }
        if orden.intentos > 0, suena(orden) {
            estado.pendiente = nil
            if let p = orden.punto {
                estado.actual = p
                let s = Int(ahora.timeIntervalSince(orden.desde).rounded())
                anotar(tr("\(p.cancion.titulo): sonó en \(s) s", "\(p.cancion.titulo): played in \(s) s") + (orden.intentos > 1 ? tr(" (\(orden.intentos) intentos)", " (\(orden.intentos) attempts)") : ""), .bien, ahora)
            } else {
                estado.actual = nil
                anotar(tr("Playlist base sonando", "Base playlist playing"), .info, ahora)
            }
            guardar(ahora)
            return
        }
        guard ahora.timeIntervalSince(orden.ultimo) >= Self.esperaReintento else { return }
        if orden.intentos >= Self.intentosMaximos {
            fallo(orden, ahora)
            // Si la canción no suena (por ejemplo, no estaba descargada), no se queda en silencio.
            estado.pendiente = orden.punto != nil && !estado.plan.playlists.isEmpty ? Orden(punto: nil, desde: ahora) : nil
            guardar(ahora)
            return
        }
        orden.intentos += 1
        orden.ultimo = ahora
        estado.pendiente = orden
        musica.poner(cancion: orden.punto?.cancion.id, inicio: orden.punto?.inicio, despuesDe: estado.ultimaPlaylist)
    }

    /// Si en el mismo kilómetro hay canción, primero entra la canción y el mensaje suena encima.
    private func atenderMensajes(_ ahora: Date) {
        guard estado.fase == .corriendo, let m = estado.porDecir?.first, estado.pendiente?.punto == nil, voz?.hablando != true else { return }
        // Se quita antes de sonar, igual que las canciones: así nunca se repite.
        estado.porDecir?.removeFirst()
        guardar(ahora)
        anotarMensaje(m, voz?.decir(m) ?? false, ahora)
        guardar(ahora)
    }

    private func anotarMensaje(_ m: Mensaje, _ bien: Bool, _ ahora: Date) {
        anotar(bien ? tr("Mensaje de \(m.nombre): sonó", "Message from \(m.nombre): played")
                    : tr("Mensaje de \(m.nombre): NO SONÓ", "Message from \(m.nombre): DID NOT PLAY"), bien ? .bien : .mal, ahora)
    }

    private func suena(_ orden: Orden) -> Bool {
        let m = musica.estado
        guard m.sonando, let id = m.id else { return false }
        guard let c = orden.punto?.cancion else { return musica.esDePlaylist(id) }
        return id == c.id || (m.titulo != nil && m.titulo == c.titulo)
    }

    private func seguirMusica(_ ahora: Date) {
        guard estado.pendiente == nil else { calladaDesde = nil; return }
        let m = musica.estado
        guard m.sonando, let id = m.id else {
            if m.sonando { return }
            if let desde = calladaDesde {
                if desde != .distantFuture, ahora.timeIntervalSince(desde) > 20 {
                    anotar(tr("La música se detuvo", "Music stopped"), .mal, ahora)
                    calladaDesde = .distantFuture
                }
            } else { calladaDesde = ahora }
            return
        }
        calladaDesde = nil
        if let a = estado.actual {
            if id == a.cancion.id || m.titulo == a.cancion.titulo { return }
            estado.actual = nil
            if musica.esDePlaylist(id) { anotar(tr("Volvió a la playlist base", "Back to base playlist"), .info, ahora) }
        }
        if musica.esDePlaylist(id) { estado.ultimaPlaylist = id }
    }

    private func fallo(_ orden: Orden, _ ahora: Date) {
        let nombre = orden.punto?.cancion.titulo ?? tr("Playlist base", "Base playlist")
        anotar(tr("\(nombre): NO SONÓ tras \(orden.intentos) intentos", "\(nombre): DID NOT PLAY after \(orden.intentos) attempts"), .mal, ahora)
    }

    private func anotar(_ texto: String, _ tipo: Registro.Tipo, _ ahora: Date) {
        estado.registro.append(Registro(hora: ahora, km: estado.km, texto: texto, tipo: tipo))
    }

    private func guardar(_ ahora: Date) {
        estado.guardado = ahora
        ultimoGuardado = ahora
        alGuardar?(estado)
    }
}

/// La canción primero y detrás la playlist desde donde iba. Así vuelve sola a la playlist,
/// aunque el iPhone tuviera la app dormida en ese momento.
func construirCola(playlist: [UInt64], cancion: UInt64?, despuesDe ultima: UInt64?, minimo: Int = 100) -> [UInt64] {
    var resto = playlist
    if let ultima, let i = playlist.firstIndex(of: ultima) {
        resto = Array(playlist[(i + 1)...] + playlist[...i])
    }
    resto.removeAll { $0 == cancion }
    var cola = cancion.map { [$0] } ?? []
    guard !resto.isEmpty else { return cola }
    repeat { cola += resto } while cola.count < minimo   // las playlists cortas se repiten
    return cola
}

/// Mezcla siempre igual con la misma semilla, para que la carrera recuperada siga el mismo orden.
struct Azar: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
