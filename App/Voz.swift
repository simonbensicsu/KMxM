import AVFoundation

/// Reproduce mensajes guardados en el iPhone. Mientras suenan, iOS baja la música y luego la sube.
final class Voz: NSObject, ObservableObject, ControlVoz, AVAudioPlayerDelegate {
    static let carpeta: URL = {
        let u = Guardado.carpeta.appending(path: "mensajes")
        // Se tienen que poder leer con el iPhone bloqueado.
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true,
                                                 attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return u
    }()
    static func url(_ archivo: String) -> URL { carpeta.appending(path: archivo) }
    static func sirve(_ m: Mensaje) -> Bool { duracion(url(m.archivo)) != nil }
    static func duracion(_ u: URL) -> Double? { (try? AVAudioPlayer(contentsOf: u)).flatMap { $0.duration > 0.3 ? $0.duration : nil } }

    @Published private(set) var actual: Mensaje?
    private var reproductor: AVAudioPlayer?
    var hablando: Bool { reproductor != nil }

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(interrumpido), name: AVAudioSession.interruptionNotification, object: nil)
    }

    func decir(_ m: Mensaje) -> Bool {
        callar()
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.playback, mode: .default, options: [.duckOthers])
            try s.setActive(true)
            let r = try AVAudioPlayer(contentsOf: Self.url(m.archivo))
            r.delegate = self
            guard r.play() else { soltar(); return false }
            reproductor = r; actual = m
            return true
        } catch { soltar(); return false }
    }

    func callar() {
        guard reproductor != nil else { return }
        reproductor?.stop()
        soltar()
    }

    /// Al soltar la sesión, la música recupera su volumen.
    private func soltar() {
        reproductor = nil; actual = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully: Bool) { if p === reproductor { soltar() } }
    @objc private func interrumpido(_ n: Notification) {
        let tipo = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
        if tipo == .began { DispatchQueue.main.async { self.callar() } }   // por ejemplo, una llamada
    }
}

/// Graba un mensaje con el micrófono del iPhone.
final class Grabador: NSObject, ObservableObject, AVAudioRecorderDelegate {
    static let maximo = 60.0
    @Published private(set) var grabando = false
    @Published private(set) var segundos = 0.0
    private var grabadora: AVAudioRecorder?
    private var reloj: Timer?
    private var listo: ((URL?) -> Void)?

    /// `listo` recibe el audio, o nil si no hubo permiso o falló.
    func empezar(_ listo: @escaping (URL?) -> Void) {
        AVAudioApplication.requestRecordPermission { si in
            DispatchQueue.main.async { if si { self.grabar(listo) } else { listo(nil) } }
        }
    }

    private func grabar(_ listo: @escaping (URL?) -> Void) {
        let u = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
        let ajustes: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
                                      AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue]
        do {
            try AVAudioSession.sharedInstance().setCategory(.record)
            try AVAudioSession.sharedInstance().setActive(true)
            let g = try AVAudioRecorder(url: u, settings: ajustes)
            g.delegate = self
            guard g.record(forDuration: Self.maximo) else { cerrar(); listo(nil); return }
            grabadora = g; self.listo = listo; grabando = true; segundos = 0
            reloj = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.segundos = self?.grabadora?.currentTime ?? 0 }
        } catch { cerrar(); listo(nil) }
    }

    func parar() { grabadora?.stop() }
    func cancelar() { listo = nil; grabadora?.stop() }

    func audioRecorderDidFinishRecording(_ g: AVAudioRecorder, successfully bien: Bool) {
        let aviso = listo, u = g.url
        cerrar()
        aviso?(bien ? u : nil)
    }

    private func cerrar() {
        reloj?.invalidate(); reloj = nil; grabadora = nil; listo = nil; grabando = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
