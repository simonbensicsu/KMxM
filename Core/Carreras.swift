import Foundation

struct Carrera: Codable, Equatable, Identifiable {
    var id: String
    var nombre: String
    var dia: String            // "2027-03-06"
    var lugar: String
    var pais: String           // código ISO: US, MX, ES…
    var distancias: [Double]   // km; vacío si la fuente no lo dice
    var fuente: String
    var enlace: URL?
}

enum Carreras {
    // MARK: RunSignup (Estados Unidos)

    static func deRunSignup(_ datos: Data, desde: String, hasta: String) throws -> [Carrera] {
        struct R: Decodable { let races: [Caja]? }
        struct Caja: Decodable { let race: Race }
        struct Race: Decodable {
            let race_id: Int; let name: String; let url: String?
            let address: Dir?; let events: [Ev]?
        }
        struct Dir: Decodable { let city: String?; let state: String?; let country_code: String? }
        struct Ev: Decodable { let start_time: String?; let distance: String?; let event_type: String? }
        let tipos: Set = ["running_race", "running_only", "trail_race", "ultra"]
        return (try JSONDecoder().decode(R.self, from: datos).races ?? []).compactMap { caja in
            let r = caja.race
            let eventos = (r.events ?? []).filter { tipos.contains($0.event_type ?? "") }.compactMap { e -> (String, Double?)? in
                guard let d = diaUSA(e.start_time ?? ""), d >= desde, d <= hasta else { return nil }
                return (d, kilometros(e.distance ?? ""))
            }
            guard let dia = eventos.map(\.0).min(), !r.name.lowercased().contains("virtual"),
                  r.address?.city?.lowercased().contains("virtual") != true else { return nil }
            let kms = Set(eventos.filter { $0.0 == dia }.compactMap(\.1)).filter { $0 >= 1.6 }.sorted()
            guard !kms.isEmpty else { return nil }
            return Carrera(id: "rsu-\(r.race_id)", nombre: r.name.trimmingCharacters(in: .whitespaces), dia: dia,
                           lugar: [r.address?.city, r.address?.state].compactMap { $0 }.joined(separator: ", "),
                           pais: r.address?.country_code ?? "US", distancias: kms, fuente: "RunSignup",
                           enlace: r.url.flatMap(URL.init(string:)))
        }
    }

    /// "3/6/2027 08:00" → "2027-03-06"
    static func diaUSA(_ t: String) -> String? {
        let p = t.prefix { $0 != " " }.split(separator: "/").compactMap { Int($0) }
        return p.count == 3 ? String(format: "%04d-%02d-%02d", p[2], p[0], p[1]) : nil
    }

    /// "5K", "13.1 Miles", "5000m" → km con un decimal
    static func kilometros(_ t: String) -> Double? {
        let s = t.lowercased().trimmingCharacters(in: .whitespaces)
        let num = s.prefix { $0.isNumber || $0 == "." }
        guard let v = Double(num) else { return nil }
        let u = s.dropFirst(num.count).trimmingCharacters(in: .whitespaces)
        let km: Double
        if u.hasPrefix("k") { km = v } else if u.hasPrefix("mi") { km = v * 1.609344 }
        else if u == "m" || u.hasPrefix("met") { km = v / 1000 } else { return nil }
        return (km * 10).rounded() / 10
    }

    // MARK: AIMS (calendario mundial, formato iCalendar)

    static func deAIMS(_ texto: String) -> [Carrera] {
        let unido = texto.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
        return unido.components(separatedBy: "BEGIN:VEVENT").dropFirst().compactMap { bloque in
            var c: [String: String] = [:]
            for linea in bloque.split(separator: "\n") {
                guard let i = linea.firstIndex(of: ":") else { continue }
                let clave = String(linea[..<i].prefix { $0 != ";" })
                if c[clave] == nil {
                    c[clave] = linea[linea.index(after: i)...].replacingOccurrences(of: "\\,", with: ",")
                        .replacingOccurrences(of: "\\;", with: ";").trimmingCharacters(in: .whitespaces)
                }
            }
            guard let nombre = c["SUMMARY"], !nombre.isEmpty, let f = c["DTSTART"], f.count >= 8 else { return nil }
            let d = Array(f.prefix(8))
            let lugar = c["LOCATION"] ?? ""
            let web = c["URL"].flatMap { $0.isEmpty ? nil : URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) }
            return Carrera(id: c["UID"] ?? nombre + f, nombre: nombre,
                           dia: "\(String(d[0..<4]))-\(String(d[4..<6]))-\(String(d[6..<8]))",
                           lugar: lugar, pais: codigoPais(lugar) ?? "", distancias: distanciasDelNombre(nombre),
                           fuente: "AIMS", enlace: web)
        }
    }

    static func distanciasDelNombre(_ nombre: String) -> [Double] {
        var n = simple(nombre), r = Set<Double>()
        for medio in ["half marathon", "halfmarathon", "medio maraton", "media maraton", "mitja marato", "mezza maratona",
                      "maia maratona", "meia maratona", "halbmarathon", "semi marathon", "half"] where n.contains(medio) {
            r.insert(21.1); n = n.replacingOccurrences(of: medio, with: " ")
        }
        if n.contains("marat") { r.insert(42.2) }
        for palabra in n.split(whereSeparator: { !$0.isNumber && !$0.isLetter && $0 != "." }) {
            let num = palabra.prefix { $0.isNumber || $0 == "." }
            guard let v = Double(num), ["k", "km"].contains(palabra.dropFirst(num.count)), v >= 1, v <= 300 else { continue }
            r.insert(v == 21 ? 21.1 : v == 42 ? 42.2 : v)
        }
        return r.sorted()
    }

    // MARK: RunDida (maratones, CC BY 4.0)

    static func deRunDida(_ datos: Data) throws -> [Carrera] {
        struct R: Decodable { let active: [M] }
        struct M: Decodable { let id: String; let name: [String: String]; let date: String; let city: String; let country: String; let url: String? }
        return try JSONDecoder().decode(R.self, from: datos).active.compactMap { m in
            guard var nombre = m.name["en"], m.date.count >= 10 else { return nil }
            if let r = nombre.range(of: #"^\d{4} "#, options: .regularExpression) { nombre.removeSubrange(r) }
            return Carrera(id: "rd-\(m.id)", nombre: nombre, dia: String(m.date.prefix(10)), lugar: m.city,
                           pais: m.country, distancias: [42.2], fuente: "RunDida", enlace: m.url.flatMap(URL.init(string:)))
        }
    }

    // MARK: Unir y filtrar

    static func simple(_ t: String) -> String {
        t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).lowercased()
            .replacingOccurrences(of: "-", with: " ")
    }

    private static let comunes: Set<String> = ["the", "de", "la", "el", "di", "of", "and", "half", "marathon", "maraton", "marato",
                                               "maratona", "medio", "media", "international", "internacional", "run", "race", "city"]
    private static func claves(_ t: String) -> Set<String> {
        Set(simple(t).split { !$0.isLetter }.map(String.init)).subtracting(comunes)
    }

    /// Quita repetidas entre fuentes: mismo país, fechas a dos días o menos y nombre parecido.
    static func unir(_ listas: [[Carrera]]) -> [Carrera] {
        var r: [Carrera] = []
        for lista in listas {
            let previas = r.count
            for c in lista {
                let k = claves(c.nombre)
                if let i = r[..<previas].firstIndex(where: { o in
                    let ko = claves(o.nombre)
                    return o.pais == c.pais && abs(dias(o.dia, c.dia)) <= 2 && !k.isEmpty && !ko.isEmpty
                        && (k.isSubset(of: ko) || ko.isSubset(of: k))
                }) {
                    r[i].distancias = Set(r[i].distancias + c.distancias).sorted()
                } else { r.append(c) }
            }
        }
        return r.sorted { ($0.dia, $0.nombre) < ($1.dia, $1.nombre) }
    }

    static func dias(_ a: String, _ b: String) -> Int {
        guard let x = fecha(a), let y = fecha(b) else { return .max / 2 }
        return Int((y.timeIntervalSince(x) / 86400).rounded())
    }

    static func fecha(_ dia: String) -> Date? {
        let p = dia.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        return c.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    static func enCiudad(_ c: Carrera, _ ciudad: String) -> Bool {
        let b = simple(ciudad)
        return !b.isEmpty && (simple(c.lugar).contains(b) || simple(c.nombre).contains(b))
    }

    private static let paises: [String: String] = {
        var r: [String: String] = [:]
        for region in Locale.Region.isoRegions where region.identifier.count == 2 {
            if let n = Locale(identifier: "en_US").localizedString(forRegionCode: region.identifier) { r[simple(n)] = region.identifier }
        }
        for (n, c) in ["united states of america": "US", "usa": "US", "great britain": "GB", "wales": "GB", "scotland": "GB",
                       "england": "GB", "chinese taipei": "TW", "taiwan": "TW", "republic of china": "TW", "korea": "KR", "south korea": "KR",
                       "czech republic": "CZ", "turkiye": "TR", "turkey": "TR", "uae": "AE", "republic of south africa": "ZA",
                       "hong kong": "HK", "madeira": "PT", "texas": "US"] { r[n] = c }
        return r
    }()

    static func codigoPais(_ lugar: String) -> String? {
        let partes = lugar.split(separator: ",").map { simple($0.trimmingCharacters(in: .whitespaces)) }
        return partes.first { $0 == "hong kong" }.flatMap { paises[$0] } ?? partes.reversed().lazy.compactMap { paises[$0] }.first
    }
}
