import CoreLocation

/// Busca carreras en tres fuentes públicas. Solo se usa antes de correr y necesita internet.
@MainActor
final class Buscador: ObservableObject {
    @Published var cerca: [Carrera] = []
    @Published var pais: [Carrera] = []
    @Published var buscando = false
    @Published var mensaje: String?
    @Published var buscado = false
    private static var mundo: [Carrera]?

    func buscar(ciudad: String, mes: Date) async {
        let nombre = ciudad.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nombre.isEmpty else { mensaje = tr("Escribe una ciudad.", "Type a city."); return }
        buscando = true; mensaje = nil; cerca = []; pais = []
        defer { buscando = false; buscado = true }

        guard let lugar = try? await CLGeocoder().geocodeAddressString(nombre).first, let iso = lugar.isoCountryCode else {
            mensaje = tr("No encontré esa ciudad. Revisa el nombre y tu conexión a internet.", "I couldn't find that city. Check the name and your internet connection."); return
        }
        let (desde, hasta) = Self.rango(mes)
        async let local = iso == "US" ? Self.runSignup(lugar, desde, hasta) : []
        async let mundial = Self.mundial()
        let (l, m) = await (local, mundial)
        guard !Task.isCancelled else { return }
        var fallos: [String] = []
        if l == nil { fallos.append("RunSignup") }
        if m == nil { fallos.append(tr("el calendario mundial", "the world calendar")) }
        if !fallos.isEmpty { mensaje = tr("No pude consultar \(fallos.joined(separator: " ni ")). La lista puede estar incompleta.", "Couldn't reach \(fallos.joined(separator: " or ")). The list may be incomplete.") }

        let grandes = (m ?? []).filter { $0.pais == iso && $0.dia >= desde && $0.dia <= hasta }
        let locales = Set((l ?? []).map(\.id))
        let ciudadReal = lugar.locality ?? nombre
        for c in Carreras.unir([grandes, l ?? []]) {
            if locales.contains(c.id) || Carreras.enCiudad(c, nombre) || Carreras.enCiudad(c, ciudadReal) { cerca.append(c) } else { pais.append(c) }
        }
    }

    static func rango(_ mes: Date) -> (String, String) {
        let cal = Calendar.current
        let i = cal.dateInterval(of: .month, for: mes)!
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return (f.string(from: max(i.start, cal.startOfDay(for: Date()))), f.string(from: i.end.addingTimeInterval(-3600)))
    }

    private nonisolated static func bajar(_ url: URL) async -> Data? {
        guard let (d, r) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 25)),
              (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return d
    }

    private nonisolated static func runSignup(_ lugar: CLPlacemark, _ desde: String, _ hasta: String) async -> [Carrera]? {
        var codigo = lugar.postalCode
        if codigo == nil, let l = lugar.location { codigo = try? await CLGeocoder().reverseGeocodeLocation(l).first?.postalCode }
        var q = ["format": "json", "events": "T", "start_date": desde, "end_date": hasta, "results_per_page": "500", "sort": "date ASC"]
        if let codigo { q["zipcode"] = String(codigo.prefix(5)); q["radius"] = "20" }
        else { q["city"] = lugar.locality; q["state"] = lugar.administrativeArea }
        var u = URLComponents(string: "https://api.runsignup.com/rest/races")!
        u.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let d = await bajar(u.url!) else { return nil }
        return try? Carreras.deRunSignup(d, desde: desde, hasta: hasta)
    }

    private static func mundial() async -> [Carrera]? {
        if let mundo { return mundo }
        async let a = bajar(URL(string: "https://aims-worldrunning.org/events.ics")!)
        async let r = bajar(URL(string: "https://rundida.com/api/marathons.json")!)
        let (da, dr) = await (a, r)
        let aims = da.map { Carreras.deAIMS(String(decoding: $0, as: UTF8.self)) }
        let rd = dr.flatMap { try? Carreras.deRunDida($0) }
        guard aims != nil || rd != nil else { return nil }
        let todas = Carreras.unir([rd ?? [], aims ?? []])
        if aims != nil, rd != nil { mundo = todas }
        return todas
    }
}
