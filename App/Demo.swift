#if DEBUG
import UIKit

/// Solo para probar desde la Mac con argumentos de arranque. No existe en la versión final.
///   -demo plan|carrera   datos de ejemplo, sin Apple Music
///   -autosim 1           simulación corta con la música real y termina sola
enum Demo {
    static func corredor() -> Corredor {
        let d = UserDefaults.standard
        if let modo = d.string(forKey: "demo") {
            let c = Corredor(musica: MusicaDemo(), recuperar: false)
            var p = Plan(nombre: tr("Media Maratón de Ejemplo", "Sample City Half Marathon"), dia: "2027-04-24", distanciaKm: 21.1)
            p.playlists = [PlaylistRef(id: 1, nombre: tr("Correr fuerte", "Tempo run")), PlaylistRef(id: 2, nombre: "Run")]
            for (i, k) in [1, 3, 7.5, 20.5].enumerated() { p.asignar(CancionRef(id: UInt64(i + 1), titulo: tr("Canción de prueba \(i + 1)", "Sample song \(i + 1)"), artista: tr("Artista", "Artist")), km: k) }
            p.empezar(km: 1, en: 45)
            p.asignar(Mensaje(km: 3, nombre: tr("Mamá", "Mom"), archivo: "demo.m4a", duracion: 6))
            if modo == "carrera" { c.velocidad = 150; c.iniciar(simulada: true, con: p) } else { c.plan = p }
            return c
        }
        let c = Corredor()
        if c.plan.playlists.isEmpty, let v = d.string(forKey: "playlist").flatMap({ UInt64($0) }), MusicaApple.permiso {
            // Trae la playlist que ya habías elegido en la app de prueba.
            if let p = MusicaApple.playlists().first(where: { $0.persistentID == v }) { c.plan.playlists = [PlaylistRef(id: v, nombre: p.name ?? "")] }
        }
        if d.bool(forKey: "autosim") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { autosim(c) } }
        return c
    }

    private static func autosim(_ c: Corredor) {
        // Si la carrera se recuperó sola, solo espera el final.
        if c.carrera == nil { empezar(c) }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            guard let e = c.carrera else { t.invalidate(); return }
            anotar(c)
            if e.km >= 1.6 { c.terminar(); t.invalidate() }
        }
    }

    private static var traza: [String] = []
    private static func anotar(_ c: Corredor) {
        let m = c.musica as? MusicaApple, e = c.musica.estado
        traza.append("\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) km \(String(format: "%.2f", c.carrera?.km ?? 0)) | \(e.titulo ?? "-") \(e.sonando) s=\(String(format: "%.1f", m?.segundo ?? -1)) | voz \(c.voz.actual?.nombre ?? "-") | app \(UIApplication.shared.applicationState.rawValue) bloqueado \(!UIApplication.shared.isProtectedDataAvailable)")
        Guardado.escribir(traza, "traza.json")
    }

    private static func empezar(_ c: Corredor) {
        var p = Plan(nombre: "Prueba automática", detalle: "", distanciaKm: 5)
        p.playlists = c.plan.playlists
        let d = UserDefaults.standard
        let pl = MusicaApple.playlists().first { $0.persistentID == p.playlists.first?.id }
        let titulo = d.string(forKey: "nombre") ?? ""
        let una = pl?.items.first { $0.title == titulo } ?? pl?.items.dropFirst(5).first
        let otra = pl?.items.dropFirst(9).first { $0.persistentID != una?.persistentID }
        if let una { p.asignar(CancionRef(id: una.persistentID, titulo: una.title ?? "?"), km: 0.5, inicio: 45) }
        if let otra { p.asignar(CancionRef(id: otra.persistentID, titulo: otra.title ?? "?"), km: 1.25) }
        // El audio se copia desde la Mac a la carpeta de mensajes.
        p.asignar(Mensaje(km: 0.5, nombre: "Prueba 1", archivo: "prueba.m4a", duracion: 3))
        p.asignar(Mensaje(km: 0.9, nombre: "Prueba 2", archivo: "prueba.m4a", duracion: 3))
        c.velocidad = d.double(forKey: "kmh") > 0 ? d.double(forKey: "kmh") : 60
        c.iniciar(simulada: true, con: p)
    }
}

final class MusicaDemo: ControlMusica {
    var estado = EstadoMusica()
    func esDePlaylist(_ id: UInt64) -> Bool { id == 100 }
    func poner(cancion: UInt64?, inicio: Double?, despuesDe: UInt64?) {
        estado = EstadoMusica(sonando: true, id: cancion ?? 100, titulo: cancion == nil ? tr("Canción de la playlist", "Playlist song") : tr("Programada", "Sample song"))
        if cancion != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.estado = EstadoMusica(sonando: true, id: 100, titulo: tr("Canción de la playlist", "Playlist song")) } }
    }
    func parar() { estado = EstadoMusica() }
}
#endif
