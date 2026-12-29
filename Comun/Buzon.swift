import Foundation

/// Carpeta que comparten la app y la extensión para compartir.
enum Buzon {
    private static let grupo = Bundle.main.object(forInfoDictionaryKey: "GrupoApp") as? String ?? ""
    static var ajustes: UserDefaults? { UserDefaults(suiteName: grupo) }
    static var carpeta: URL? {
        guard let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: grupo)?.appending(path: "recibidos") else { return nil }
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// El audio que lleva más tiempo esperando.
    static var primero: URL? {
        guard let c = carpeta else { return nil }
        let f = (try? FileManager.default.contentsOfDirectory(at: c, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return f.min { fecha($0) < fecha($1) }
    }
    private static func fecha(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
}
