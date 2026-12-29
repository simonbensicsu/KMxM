import Foundation

struct CancionRef: Codable, Equatable {
    var id: UInt64
    var titulo: String
    var artista = ""
}

struct Punto: Codable, Equatable, Identifiable {
    var id = UUID()
    var km: Double
    var cancion: CancionRef
    /// Segundo de la canción donde empieza (el coro); nil = desde el principio.
    var inicio: Double?
}

/// Audio de un familiar o amigo que suena encima de la música.
struct Mensaje: Codable, Equatable, Identifiable {
    var id = UUID()
    var km: Double
    var nombre: String
    var archivo: String
    var duracion: Double
}

struct PlaylistRef: Codable, Equatable {
    var id: UInt64
    var nombre: String
}

/// Lo que se configura antes de correr.
struct Plan: Codable, Equatable {
    var nombre = "Mi carrera"
    var detalle = ""
    var dia: String?           // "2027-01-01"
    var distanciaKm = 10.0
    var puntos: [Punto] = []
    var mensajes: [Mensaje] = []
    var playlists: [PlaylistRef] = []
    var mezclar = false

    var nombresPlaylists: String { playlists.map(\.nombre).joined(separator: " + ") }

    /// Puntos dentro de la distancia de la carrera, en orden.
    var activos: [Punto] {
        puntos.filter { $0.km > 0 && $0.km <= distanciaKm + 0.0001 }.sorted { $0.km < $1.km }
    }

    var mensajesActivos: [Mensaje] {
        mensajes.filter { $0.km > 0 && $0.km <= distanciaKm + 0.0001 }.sorted { $0.km < $1.km }
    }

    /// Kilómetros enteros más los puntos exactos (ej. 20.5).
    var filas: [Double] {
        let enteros = distanciaKm >= 1 ? (1...Int(distanciaKm + 0.0001)).map(Double.init) : []
        return Set(enteros + activos.map(\.km) + mensajesActivos.map(\.km)).sorted()
    }

    func punto(en km: Double) -> Punto? { puntos.first { abs($0.km - km) < 0.005 } }

    func mensaje(en km: Double) -> Mensaje? { mensajes.first { abs($0.km - km) < 0.005 } }

    mutating func asignar(_ cancion: CancionRef, km: Double, inicio: Double? = nil) {
        quitar(km: km)
        puntos.append(Punto(km: km, cancion: cancion, inicio: inicio))
    }

    mutating func empezar(km: Double, en segundo: Double?) {
        guard let i = puntos.firstIndex(where: { abs($0.km - km) < 0.005 }) else { return }
        puntos[i].inicio = segundo.flatMap { $0 >= 1 ? $0.rounded() : nil }
    }

    mutating func asignar(_ m: Mensaje) { quitarMensaje(km: m.km); mensajes.append(m) }
    mutating func quitarMensaje(km: Double) { mensajes.removeAll { abs($0.km - km) < 0.005 } }

    mutating func quitar(km: Double) { puntos.removeAll { abs($0.km - km) < 0.005 } }

    mutating func mover(de km: Double, a nuevo: Double) {
        guard abs(km - nuevo) >= 0.005 else { return }
        if let p = punto(en: km) { quitar(km: km); asignar(p.cancion, km: nuevo, inicio: p.inicio) }
        if var m = mensaje(en: km) { quitarMensaje(km: km); m.km = nuevo; asignar(m) }
    }

    /// Lee "20.5" o "20,5". Devuelve nil si no es un kilómetro válido para la carrera.
    static func leerKm(_ texto: String, maximo: Double) -> Double? {
        let limpio = texto.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(limpio), v.isFinite else { return nil }
        let km = (v * 100).rounded() / 100
        return km > 0 && km <= maximo + 0.0001 ? km : nil
    }
}

func textoKm(_ km: Double) -> String {
    let c = Int((km * 100).rounded())
    if c % 100 == 0 { return "\(c / 100)" }
    return c % 10 == 0 ? String(format: "%.1f", km) : String(format: "%.2f", km)
}

func textoTiempo(_ s: Double) -> String {
    let t = max(0, Int(s))
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
                     : String(format: "%02d:%02d", t / 60, t % 60)
}

extension Plan {
    private enum Viejas: String, CodingKey { case playlistID, playlistNombre }

    /// Lee también los planes guardados cuando solo se podía elegir una playlist.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nombre = try c.decode(String.self, forKey: .nombre)
        detalle = try c.decode(String.self, forKey: .detalle)
        dia = try c.decodeIfPresent(String.self, forKey: .dia)
        distanciaKm = try c.decode(Double.self, forKey: .distanciaKm)
        puntos = try c.decode([Punto].self, forKey: .puntos)
        mensajes = try c.decodeIfPresent([Mensaje].self, forKey: .mensajes) ?? []
        mezclar = try c.decode(Bool.self, forKey: .mezclar)
        if let p = try c.decodeIfPresent([PlaylistRef].self, forKey: .playlists) { playlists = p } else {
            let v = try decoder.container(keyedBy: Viejas.self)
            if let id = try v.decodeIfPresent(UInt64.self, forKey: .playlistID) {
                playlists = [PlaylistRef(id: id, nombre: try v.decodeIfPresent(String.self, forKey: .playlistNombre) ?? "")]
            }
        }
    }
}
