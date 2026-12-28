import CoreLocation

/// De dónde sale la distancia. Para usar el Garmin (versión 2) basta con otra clase que cumpla esto.
protocol FuenteDistancia: AnyObject {
    /// Metros nuevos y, si la fuente lo usa, el estado del medidor para poder recuperarlo.
    var alAvanzar: ((Double, Medidor?) -> Void)? { get set }
    var senal: String { get }
    func iniciar()
    func pausar()
    func continuar()
    func terminar()
}

/// Mantiene el GPS encendido con la pantalla bloqueada. Eso también mantiene viva la app.
final class GPS: NSObject, CLLocationManagerDelegate {
    private let gestor = CLLocationManager()
    var alRecibir: ((CLLocation) -> Void)?
    var alCambiarPermiso: (() -> Void)?

    override init() {
        super.init()
        gestor.delegate = self
        gestor.activityType = .fitness
        gestor.desiredAccuracy = kCLLocationAccuracyBest
        gestor.pausesLocationUpdatesAutomatically = false
    }

    var permitido: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(gestor.authorizationStatus) }
    var sinDecidir: Bool { gestor.authorizationStatus == .notDetermined }
    var exacto: Bool { gestor.accuracyAuthorization == .fullAccuracy }
    func pedirPermiso() { gestor.requestWhenInUseAuthorization() }

    func encender(fondo: Bool) {
        guard permitido else { return }
        gestor.allowsBackgroundLocationUpdates = fondo
        gestor.showsBackgroundLocationIndicator = fondo
        gestor.startUpdatingLocation()
    }

    func apagar() {
        gestor.stopUpdatingLocation()
        gestor.allowsBackgroundLocationUpdates = false
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { alCambiarPermiso?() }
    func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { l.forEach { alRecibir?($0) } }
    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

final class FuenteGPS: FuenteDistancia {
    var alAvanzar: ((Double, Medidor?) -> Void)?
    private let gps = GPS()
    private var medidor: Medidor
    private var enPausa: Bool
    private var ultima: CLLocation?

    init(medidor: Medidor, enPausa: Bool) { self.medidor = medidor; self.enPausa = enPausa }

    var senal: String {
        guard let u = ultima, -u.timestamp.timeIntervalSinceNow < 15, u.horizontalAccuracy > 0 else { return tr("Buscando GPS", "Finding GPS") }
        return u.horizontalAccuracy <= 15 ? tr("GPS bueno", "GPS good") : u.horizontalAccuracy <= Medidor.precisionMaxima ? tr("GPS regular", "GPS fair") : tr("GPS débil", "GPS weak")
    }

    func iniciar() {
        let desde = Date()
        gps.alRecibir = { [weak self] l in
            // Al encender, iOS puede entregar una posición vieja guardada.
            guard let self, l.timestamp.timeIntervalSince(desde) > -5 else { return }
            self.ultima = l
            guard !self.enPausa else { return }
            let m = self.medidor.agregar(Muestra(lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                                                 precision: l.horizontalAccuracy, velocidad: l.speed, fecha: l.timestamp))
            self.alAvanzar?(m, self.medidor)
        }
        gps.encender(fondo: true)
    }
    // En pausa el GPS sigue encendido; si se apagara, iOS dormiría la app.
    func pausar() { enPausa = true; medidor.reiniciar() }
    func continuar() { enPausa = false }
    func terminar() { gps.apagar() }
}

/// Carrera de mentira para probar en casa.
final class FuenteSimulada: FuenteDistancia {
    var alAvanzar: ((Double, Medidor?) -> Void)?
    var kmPorHora: Double
    private let gps = GPS()   // solo para que siga con la pantalla bloqueada
    private var reloj: Timer?
    private var ultimo = Date()
    private var enPausa: Bool

    init(kmPorHora: Double, enPausa: Bool) { self.kmPorHora = kmPorHora; self.enPausa = enPausa }
    var senal: String { tr("Simulación", "Simulation") }

    func iniciar() {
        ultimo = Date()
        gps.encender(fondo: true)
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let ahora = Date(), dt = min(2, ahora.timeIntervalSince(self.ultimo))
            self.ultimo = ahora
            if !self.enPausa { self.alAvanzar?(self.kmPorHora / 3.6 * dt, nil) }
        }
        RunLoop.main.add(t, forMode: .common)
        reloj = t
    }
    func pausar() { enPausa = true }
    func continuar() { enPausa = false }
    func terminar() { reloj?.invalidate(); reloj = nil; gps.apagar() }
}
