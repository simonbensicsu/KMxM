import MediaPlayer

/// Controla la app Música de Apple. Todo ocurre dentro del teléfono; no usa internet.
final class MusicaApple: ControlMusica {
    private var reproductor: MPMusicPlayerController { MPMusicPlayerController.systemMusicPlayer }
    private var items: [UInt64: MPMediaItem] = [:]
    private var orden: [UInt64] = []
    private var dePlaylist: Set<UInt64> = []

    static var permiso: Bool { MPMediaLibrary.authorizationStatus() == .authorized }

    static func playlists() -> [MPMediaPlaylist] {
        guard permiso else { return [] }
        return (MPMediaQuery.playlists().collections ?? []).compactMap { $0 as? MPMediaPlaylist }.filter { $0.count > 0 }
    }

    /// Busca en la biblioteca y, si no está ahí, dentro de las playlists.
    static func item(_ id: UInt64) -> MPMediaItem? {
        guard permiso else { return nil }
        let filtro = MPMediaPropertyPredicate(value: NSNumber(value: id), forProperty: MPMediaItemPropertyPersistentID)
        return MPMediaQuery(filterPredicates: [filtro]).items?.first
            ?? playlists().lazy.flatMap(\.items).first { $0.persistentID == id }
    }

    /// Se llama una vez al empezar, para que en carrera todo esté ya en memoria.
    func preparar(_ plan: Plan, semilla: UInt64) {
        items = [:]; orden = []
        let todas = plan.playlists.isEmpty ? [] : Self.playlists()
        for ref in plan.playlists {
            for i in todas.first(where: { $0.persistentID == ref.id })?.items ?? [] where !i.isCloudItem && items[i.persistentID] == nil {
                items[i.persistentID] = i; orden.append(i.persistentID)
            }
        }
        if plan.mezclar { var g = Azar(s: semilla); orden.shuffle(using: &g) }
        dePlaylist = Set(orden)
        for p in plan.activos where items[p.cancion.id] == nil { items[p.cancion.id] = Self.item(p.cancion.id) }
    }

    var estado: EstadoMusica {
        let r = reproductor, i = r.nowPlayingItem
        return EstadoMusica(sonando: r.playbackState == .playing, id: i?.persistentID, titulo: i?.title)
    }

    var segundo: Double { reproductor.currentPlaybackTime }

    func esDePlaylist(_ id: UInt64) -> Bool { dePlaylist.contains(id) }

    func poner(cancion: UInt64?, inicio: Double?, despuesDe ultima: UInt64?) {
        let cola = construirCola(playlist: orden, cancion: cancion, despuesDe: ultima).compactMap { items[$0] }
        // Si falta la canción pedida no se pone otra en su lugar: el motor lo anota y vuelve a la playlist.
        guard let primera = cola.first, cancion == nil || primera.persistentID == cancion else { return }
        let r = reproductor
        r.shuffleMode = .off
        r.repeatMode = .none
        let d = MPMusicPlayerMediaItemQueueDescriptor(itemCollection: MPMediaItemCollection(items: cola))
        if cancion != nil, let inicio, inicio < primera.playbackDuration { d.setStartTime(inicio, for: primera) }
        r.setQueue(with: d)
        r.play()
    }

    func parar() { reproductor.pause() }
}
