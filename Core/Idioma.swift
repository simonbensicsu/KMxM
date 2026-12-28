import Foundation

/// Idioma elegido dentro de la app; no depende del idioma del iPhone.
enum Idioma: String, CaseIterable {
    case es, en
    static var actual: Idioma { UserDefaults.standard.string(forKey: "idioma").flatMap(Idioma.init) ?? .es }
    static var locale: Locale { Locale(identifier: actual.rawValue) }
    var nombre: String { self == .es ? "Español" : "English" }
}

func tr(_ es: String, _ en: String) -> String { Idioma.actual == .es ? es : en }
