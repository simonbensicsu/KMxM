import Foundation

struct Muestra: Codable, Equatable {
    var lat: Double
    var lon: Double
    var precision: Double
    /// Metros por segundo; negativa si el GPS no la sabe.
    var velocidad: Double
    var fecha: Date
}

func metrosEntre(_ a: Muestra, _ b: Muestra) -> Double {
    let r = Double.pi / 180
    let dLat = (b.lat - a.lat) * r, dLon = (b.lon - a.lon) * r
    let h = pow(sin(dLat / 2), 2) + cos(a.lat * r) * cos(b.lat * r) * pow(sin(dLon / 2), 2)
    return 2 * 6_371_008.8 * asin(min(1, sqrt(h)))
}

/// Convierte puntos de GPS en metros recorridos, descartando puntos imprecisos, saltos y temblor.
struct Medidor: Codable {
    static let precisionMaxima = 30.0
    static let velocidadMaxima = 9.0   // m/s; más rápido que cualquier corredor de fondo
    static let saltosParaReubicar = 5

    /// Último punto contado; la distancia se suma desde aquí.
    private(set) var ancla: Muestra?
    /// Último punto creíble; sirve para detectar saltos.
    private(set) var ultima: Muestra?
    private var saltos: [Muestra] = []
    private(set) var descartados = 0

    /// Olvida la posición (al pausar) para no contar lo que se camine en pausa.
    mutating func reiniciar() { ancla = nil; ultima = nil; saltos = [] }

    mutating func agregar(_ m: Muestra) -> Double {
        guard m.precision > 0, m.precision <= Self.precisionMaxima else { descartados += 1; return 0 }
        guard let base = ancla, let previa = ultima else { ancla = m; ultima = m; return 0 }
        let dt = m.fecha.timeIntervalSince(previa.fecha)
        guard dt > 0 else { descartados += 1; return 0 }

        // El margen de precisión evita tratar como salto un temblor normal de un segundo a otro.
        let avance = max(0, metrosEntre(previa, m) - previa.precision / 2 - m.precision / 2)
        if avance / dt > Self.velocidadMaxima {
            descartados += 1
            if let s = saltos.last, metrosEntre(s, m) / max(0.5, m.fecha.timeIntervalSince(s.fecha)) > Self.velocidadMaxima {
                saltos = []
            }
            saltos.append(m)
            // Varios puntos seguidos coinciden: la posición nueva es la buena, pero el salto no se cuenta.
            if saltos.count >= Self.saltosParaReubicar { ancla = m; ultima = m; saltos = [] }
            return 0
        }
        saltos = []
        ultima = m

        let d = metrosEntre(base, m)
        if m.velocidad >= 0, m.velocidad < 0.4, d < max(20, m.precision) { return 0 }
        // Tramos de 10 m o más: con tramos cortos el temblor del GPS suma distancia que no existe.
        guard d >= max(10, m.precision) else { return 0 }
        ancla = m
        return d
    }
}
