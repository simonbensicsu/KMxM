import XCTest
@testable import Core

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private final class MusicaFalsa: ControlMusica {
    var estado = EstadoMusica()
    var playlist: [UInt64] = [100, 101, 102]
    var responde = true
    var noSuenan: Set<UInt64> = []
    var ordenes: [UInt64?] = []
    var colas: [[UInt64]] = []
    var parada = false
    func esDePlaylist(_ id: UInt64) -> Bool { playlist.contains(id) }
    var inicios: [Double?] = []
    func poner(cancion: UInt64?, inicio: Double?, despuesDe ultima: UInt64?) {
        inicios.append(inicio)
        ordenes.append(cancion)
        let cola = construirCola(playlist: playlist, cancion: cancion, despuesDe: ultima)
        colas.append(cola)
        guard responde, let primera = cola.first else { return }
        estado = noSuenan.contains(primera) ? EstadoMusica() : EstadoMusica(sonando: true, id: primera, titulo: "t\(primera)")
    }
    func parar() { parada = true; estado = EstadoMusica() }
}

private func plan(_ kms: [Double], distancia: Double = 21.1) -> Plan {
    var p = Plan(); p.distanciaKm = distancia; p.playlists = [PlaylistRef(id: 1, nombre: "Base")]
    for (i, km) in kms.enumerated() { p.asignar(CancionRef(id: UInt64(i + 1), titulo: "C\(i + 1)"), km: km) }
    return p
}

final class DisparoTests: XCTestCase {
    private var musica = MusicaFalsa()
    override func setUp() { musica = MusicaFalsa() }

    private func iniciar(_ p: Plan) -> Motor {
        let m = Motor.nueva(plan: p, simulada: false, musica: musica, ahora: t0)
        m.arrancar(ahora: t0); m.pulso(ahora: t0 + 1)
        return m
    }

    func testEmpiezaConLaPlaylist() {
        let m = iniciar(plan([1]))
        XCTAssertEqual(musica.ordenes, [nil])
        XCTAssertNil(m.estado.pendiente)
    }

    func testDisparaAlLlegarYNoAntes() {
        let m = iniciar(plan([1]))
        m.avanzar(metros: 999.9, ahora: t0 + 2)
        XCTAssertEqual(musica.ordenes.count, 1)
        m.avanzar(metros: 0.1, ahora: t0 + 3)
        XCTAssertEqual(musica.ordenes.last, 1)
    }

    func testDecimales() {
        let m = iniciar(plan([20.5]))
        m.avanzar(metros: 20_499, ahora: t0 + 2); XCTAssertEqual(musica.ordenes.count, 1)
        m.avanzar(metros: 1, ahora: t0 + 3); XCTAssertEqual(musica.ordenes.last, 1)
    }

    func testCadaCancionUnaSolaVez() {
        let m = iniciar(plan([1, 2]))
        for i in 0..<3000 { m.avanzar(metros: 1, ahora: t0 + 2 + Double(i)); m.pulso(ahora: t0 + 2 + Double(i)) }
        XCTAssertEqual(musica.ordenes.compactMap { $0 }, [1, 2])
        XCTAssertEqual(m.estado.registro.filter { $0.tipo == .bien }.count, 2)
    }

    func testCancionNuevaInterrumpeLaAnterior() {
        let m = iniciar(plan([1, 1.1]))
        m.avanzar(metros: 1000, ahora: t0 + 2); m.pulso(ahora: t0 + 3)
        m.avanzar(metros: 100, ahora: t0 + 20)
        XCTAssertEqual(musica.ordenes.last, 2)
    }

    func testDosPuntosJuntosPoneElUltimoYAnotaElOtro() {
        let m = iniciar(plan([1, 2]))
        m.avanzar(metros: 2100, ahora: t0 + 2); m.pulso(ahora: t0 + 3)
        XCTAssertEqual(musica.ordenes.compactMap { $0 }, [2])
        XCTAssertTrue(m.estado.registro.contains { $0.tipo == .mal && $0.texto.hasPrefix("C1") })
    }

    func testReintentaSinDetenerLaMedicion() {
        let m = iniciar(plan([1]))
        musica.responde = false; musica.estado = EstadoMusica()
        m.avanzar(metros: 1000, ahora: t0 + 2)
        for i in 3...8 { m.avanzar(metros: 3, ahora: t0 + Double(i)); m.pulso(ahora: t0 + Double(i)) }
        XCTAssertEqual(m.estado.metros, 1018, accuracy: 0.01)
        musica.responde = true
        for i in 9...13 { m.pulso(ahora: t0 + Double(i)) }
        XCTAssertEqual(m.estado.actual?.cancion.id, 1)
        XCTAssertTrue(m.estado.registro.last!.texto.contains("intentos"))
    }

    func testCancionQueNoSuenaVuelveALaPlaylist() {
        let m = iniciar(plan([1]))
        musica.noSuenan = [1]
        m.avanzar(metros: 1000, ahora: t0 + 2)
        for i in 3...40 { m.pulso(ahora: t0 + Double(i)) }
        XCTAssertEqual(musica.ordenes.filter { $0 == 1 }.count, Motor.intentosMaximos)
        XCTAssertTrue(musica.esDePlaylist(musica.estado.id ?? 0))
        XCTAssertTrue(m.estado.registro.contains { $0.texto.contains("NO SONÓ") })
    }

    func testVuelveALaPlaylistYRecuerdaPorDondeIba() {
        let m = iniciar(plan([1, 2]))
        musica.estado.id = 101; m.pulso(ahora: t0 + 2)
        m.avanzar(metros: 1000, ahora: t0 + 3); m.pulso(ahora: t0 + 4)
        XCTAssertEqual(Array(musica.colas.last!.prefix(3)), [1, 102, 100])
        musica.estado = EstadoMusica(sonando: true, id: 102, titulo: "t102"); m.pulso(ahora: t0 + 5)
        XCTAssertNil(m.estado.actual)
        XCTAssertEqual(m.estado.ultimaPlaylist, 102)
    }

    func testPausaNoCuentaDistanciaNiTiempo() {
        let m = iniciar(plan([1]))
        m.avanzar(metros: 500, ahora: t0 + 10); m.pausar(ahora: t0 + 10)
        m.avanzar(metros: 600, ahora: t0 + 50); m.pulso(ahora: t0 + 60)
        XCTAssertEqual(m.estado.metros, 500); XCTAssertEqual(m.estado.segundos, 10, accuracy: 0.01)
        m.continuar(ahora: t0 + 100); m.pulso(ahora: t0 + 105)
        XCTAssertEqual(m.estado.segundos, 15, accuracy: 0.01)
    }

    func testRecuperaSinRepetir() throws {
        var guardado: EstadoCarrera?
        let m = Motor.nueva(plan: plan([1, 2]), simulada: false, musica: musica, ahora: t0)
        m.alGuardar = { guardado = $0 }
        m.arrancar(ahora: t0); m.pulso(ahora: t0 + 1)
        m.avanzar(metros: 1200, ahora: t0 + 300); m.pulso(ahora: t0 + 301)
        let copia = try JSONDecoder().decode(EstadoCarrera.self, from: JSONEncoder().encode(XCTUnwrap(guardado)))
        let nueva = MusicaFalsa()
        nueva.estado = musica.estado
        let r = Motor(estado: copia, musica: nueva)
        r.recuperar(ahora: t0 + 330)
        XCTAssertTrue(nueva.ordenes.isEmpty, "la música ya sonaba: no debe tocarla")
        XCTAssertEqual(r.estado.metros, 1200)
        XCTAssertEqual(r.estado.segundos, 330, accuracy: 0.01)
        r.avanzar(metros: 800, ahora: t0 + 600)
        XCTAssertEqual(nueva.ordenes, [2])
    }

    func testSiSeCierraJustoAlDispararTerminaLaOrden() throws {
        var guardado: EstadoCarrera?
        musica.responde = false
        let m = Motor.nueva(plan: plan([1]), simulada: false, musica: musica, ahora: t0)
        m.alGuardar = { guardado = $0 }
        m.arrancar(ahora: t0); m.avanzar(metros: 1000, ahora: t0 + 30)
        let nueva = MusicaFalsa()
        let r = Motor(estado: guardado!, musica: nueva)
        r.recuperar(ahora: t0 + 40)
        XCTAssertEqual(nueva.ordenes, [1])
    }

    func testAnotaCadaKilometroUnaVez() {
        let m = iniciar(plan([]))
        for i in 1...700 { m.avanzar(metros: 3, ahora: t0 + 1 + Double(i)); m.pulso(ahora: t0 + 1 + Double(i)) }
        XCTAssertEqual(m.estado.registro.map(\.texto).filter { $0.hasPrefix("Kil") }, ["Kilómetro 1 en 05:35", "Kilómetro 2 en 11:08"])
    }

    func testRegistroEnIngles() {
        UserDefaults.standard.set("en", forKey: "idioma"); defer { UserDefaults.standard.removeObject(forKey: "idioma") }
        let m = iniciar(plan([1]))
        m.avanzar(metros: 1000, ahora: t0 + 300); m.pulso(ahora: t0 + 301)
        XCTAssertEqual(m.estado.registro.map(\.texto), ["Run started", "Base playlist playing", "Kilometer 1 in 05:00", "C1: played in 1 s"])
    }

    func testTerminarSimulacionParaLaMusica() {
        let m = Motor.nueva(plan: plan([1]), simulada: true, musica: musica, ahora: t0)
        m.arrancar(ahora: t0); m.terminar(ahora: t0 + 5)
        XCTAssertTrue(musica.parada); XCTAssertEqual(m.estado.fase, .terminada)
    }

    func testCola() {
        XCTAssertEqual(construirCola(playlist: [1, 2, 3], cancion: 2, despuesDe: 1, minimo: 1), [2, 3, 1])
        XCTAssertEqual(construirCola(playlist: [5], cancion: 5, despuesDe: nil), [5])
        XCTAssertGreaterThanOrEqual(construirCola(playlist: [1, 2], cancion: nil, despuesDe: nil).count, 100)
        XCTAssertEqual(construirCola(playlist: [1, 2, 3], cancion: nil, despuesDe: 99, minimo: 1), [1, 2, 3])
    }
}

final class MedidorTests: XCTestCase {
    /// Punto a `m` metros al norte del origen.
    private func p(_ m: Double, _ s: Double, precision: Double = 5, velocidad: Double = 3, este: Double = 0) -> Muestra {
        Muestra(lat: 40.7 + m / 111_195, lon: -74 + este / (111_195 * cos(40.7 * .pi / 180)), precision: precision,
                velocidad: velocidad, fecha: t0 + s)
    }

    func testKilometroRecto() {
        var m = Medidor(), total = 0.0
        for s in 0...334 { total += m.agregar(p(Double(s) * 3, Double(s))) }
        XCTAssertEqual(total, 1002, accuracy: 12)
    }

    func testKilometroConRuido() {
        var m = Medidor(), total = 0.0, g = Azar(s: 7)
        for s in 0...1000 {
            let n = { Double.random(in: -2...2, using: &g) }
            total += m.agregar(p(Double(s) * 3 + n(), Double(s), precision: 8, este: n()))
        }
        XCTAssertEqual(total, 3000, accuracy: 3000 * 0.02)
    }

    /// Vueltas a una pista de 400 m: los tramos de 10 m no deben recortar las curvas.
    func testPista() {
        var m = Medidor(), total = 0.0
        let r = 400 / (2 * Double.pi)
        for s in 0...1333 { let a = Double(s) * 3 / r; total += m.agregar(p(r * sin(a), Double(s), este: r * cos(a))) }
        XCTAssertEqual(total, 4000, accuracy: 4000 * 0.01)
    }

    func testIgnoraImprecisos() {
        var m = Medidor()
        _ = m.agregar(p(0, 0))
        XCTAssertEqual(m.agregar(p(20, 5, precision: 80)), 0)
        XCTAssertEqual(m.agregar(p(20, 6, precision: -1)), 0)
        XCTAssertEqual(m.descartados, 2)
    }

    func testIgnoraUnSalto() {
        var m = Medidor(), total = 0.0
        for s in 0...100 { total += m.agregar(p(s == 50 ? 900 : Double(s) * 3, Double(s))) }
        XCTAssertEqual(total, 300, accuracy: 12)
    }

    func testSaltoDespuesDeEstarQuieto() {
        var m = Medidor(), total = 0.0
        for s in 0...300 { total += m.agregar(p(0, Double(s), velocidad: 0)) }
        total += m.agregar(p(500, 301))
        XCTAssertEqual(total, 0)
    }

    func testSeReubicaSinContarElSalto() {
        var m = Medidor(), total = 0.0
        _ = m.agregar(p(5000, 0))   // primer punto equivocado
        for s in 1...60 { total += m.agregar(p(Double(s) * 3, Double(s))) }
        XCTAssertEqual(total, 165, accuracy: 12)
    }

    func testQuietoNoSuma() {
        var m = Medidor(), total = 0.0, g = Azar(s: 3)
        for s in 0...600 { total += m.agregar(p(.random(in: -3...3, using: &g), Double(s), velocidad: 0.1)) }
        XCTAssertEqual(total, 0)
    }

    func testTunel() {
        var m = Medidor(), total = 0.0
        for s in 0...10 { total += m.agregar(p(Double(s) * 3, Double(s))) }
        total += m.agregar(p(330, 110))
        XCTAssertEqual(total, 330, accuracy: 12)
    }

    func testPausaNoCuentaElTraslado() {
        var m = Medidor()
        _ = m.agregar(p(0, 0)); m.reiniciar()
        XCTAssertEqual(m.agregar(p(200, 100)), 0)
    }
}

final class PlanTests: XCTestCase {
    func testFilasYEdicion() {
        var p = plan([1, 7.5], distancia: 10)
        XCTAssertEqual(p.filas.count, 11)
        p.mover(de: 7.5, a: 8.25); XCTAssertEqual(p.activos.map(\.km), [1, 8.25])
        p.asignar(CancionRef(id: 9, titulo: "X"), km: 1); XCTAssertEqual(p.punto(en: 1)?.cancion.id, 9)
        XCTAssertEqual(p.puntos.count, 2)
        p.quitar(km: 1); XCTAssertNil(p.punto(en: 1))
        p.distanciaKm = 5; XCTAssertTrue(p.activos.isEmpty)
    }
    func testLeeUnPlanGuardadoConLaVersionAnterior() throws {
        let viejo = #"{"playlistID":77,"detalle":"","nombre":"M","puntos":[{"cancion":{"titulo":"T","artista":"A","id":226},"id":"19522478-84FC-4CC4-8618-B317B458A543","km":7}],"playlistNombre":"P","mezclar":false,"distanciaKm":21.1}"#
        let p = try JSONDecoder().decode(Plan.self, from: Data(viejo.utf8))
        XCTAssertEqual(p.playlists, [PlaylistRef(id: 77, nombre: "P")]); XCTAssertEqual(p.punto(en: 7)?.cancion.id, 226)
        XCTAssertEqual(try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(p)), p)
    }
    func testLeerKm() {
        XCTAssertEqual(Plan.leerKm("20,5", maximo: 21.1), 20.5)
        XCTAssertEqual(Plan.leerKm(" 21.1 ", maximo: 21.1), 21.1)
        for malo in ["", "x", "0", "-1", "30", "inf"] { XCTAssertNil(Plan.leerKm(malo, maximo: 21.1), malo) }
    }
    func testTextos() {
        XCTAssertEqual([textoKm(3), textoKm(20.5), textoKm(7.25)], ["3", "20.5", "7.25"])
        XCTAssertEqual([textoTiempo(65), textoTiempo(3725)], ["01:05", "1:02:05"])
    }
}

final class CarrerasTests: XCTestCase {
    func testDistancias() {
        XCTAssertEqual(["5K", "13.1 Miles", "26.2 Miles", "5000m", "3.1 Miles"].map(Carreras.kilometros), [5, 21.1, 42.2, 5, 5])
        XCTAssertNil(Carreras.kilometros("None"))
        XCTAssertEqual(Carreras.distanciasDelNombre("Movistar Madrid Medio Maratón"), [21.1])
        XCTAssertEqual(Carreras.distanciasDelNombre("Maratón de Cali"), [42.2])
        XCTAssertEqual(Carreras.distanciasDelNombre("10K Valencia Ibercaja"), [10])
        XCTAssertEqual(Carreras.distanciasDelNombre("Muscat Marathon & Half Marathon"), [21.1, 42.2])
        XCTAssertEqual(Carreras.distanciasDelNombre("La Carrera"), [])
    }
    func testRunSignup() throws {
        let j = #"{"races":[{"race":{"race_id":1,"name":"Media ","url":"https://x.com","address":{"city":"New York","state":"NY","country_code":"US"},"events":[{"start_time":"3/6/2027 08:00","distance":"13.1 Miles","event_type":"running_race"},{"start_time":"3/6/2026 08:00","distance":"5K","event_type":"running_race"}]}},{"race":{"race_id":2,"name":"Swim","events":[{"start_time":"3/6/2027 08:00","distance":"1 Miles","event_type":"swim"}]}}]}"#
        let r = try Carreras.deRunSignup(Data(j.utf8), desde: "2027-03-01", hasta: "2027-03-31")
        XCTAssertEqual(r.count, 1); XCTAssertEqual(r[0].distancias, [21.1]); XCTAssertEqual(r[0].dia, "2027-03-06")
    }
    func testAIMS() {
        let ics = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nDTSTART:20270129\r\nLOCATION:Ruwi Muscat\\, Oman\r\nSUMMARY:Muscat Mara\r\n thon\r\nUID:a1\r\nURL:muscatmarathon.om\r\nEND:VEVENT\r\n"
        let r = Carreras.deAIMS(ics)
        XCTAssertEqual(r.first?.nombre, "Muscat Marathon"); XCTAssertEqual(r.first?.pais, "OM")
        XCTAssertEqual(r.first?.dia, "2027-01-29"); XCTAssertEqual(r.first?.enlace?.absoluteString, "https://muscatmarathon.om")
    }
    func testPaises() {
        XCTAssertEqual(["Mexico", "Spain", "United States of America", "Great Britain", "Hong Kong, China", "Türkiye", "Atlantic Ocean"].map(Carreras.codigoPais),
                       ["MX", "ES", "US", "GB", "HK", "TR", nil])
    }
    func testUneRepetidas() {
        let a = Carrera(id: "1", nombre: "Houston Marathon", dia: "2027-01-17", lugar: "Houston", pais: "US", distancias: [42.2], fuente: "RunDida")
        var b = a; b.id = "2"; b.nombre = "Chevron Houston Marathon"; b.dia = "2027-01-15"; b.distancias = [21.1]
        var c = a; c.id = "3"; c.nombre = "Dallas Marathon"
        let r = Carreras.unir([[a], [b, c]])
        XCTAssertEqual(r.map(\.id).sorted(), ["1", "3"])
        XCTAssertEqual(r.first { $0.id == "1" }?.distancias, [21.1, 42.2])
    }
}

private final class VozFalsa: ControlVoz {
    var hablando = false, puede = true
    var dichos: [String] = []
    func decir(_ m: Mensaje) -> Bool { dichos.append(m.nombre); hablando = puede; return puede }
    func callar() { hablando = false }
}

final class CoroYMensajesTests: XCTestCase {
    private let musica = MusicaFalsa(), voz = VozFalsa()
    private func mensaje(_ km: Double, _ n: String) -> Mensaje { Mensaje(km: km, nombre: n, archivo: "a.m4a", duracion: 5) }
    private func iniciar(_ p: Plan) -> Motor {
        let m = Motor.nueva(plan: p, simulada: true, musica: musica, voz: voz, ahora: t0)
        m.arrancar(ahora: t0); m.pulso(ahora: t0 + 1)
        return m
    }

    func testEmpiezaEnElCoroTambienAlReintentar() {
        var p = plan([1, 2]); p.empezar(km: 1, en: 45)
        let m = iniciar(p)
        musica.responde = false
        m.avanzar(metros: 1000, ahora: t0 + 10); m.pulso(ahora: t0 + 16)
        musica.responde = true
        m.pulso(ahora: t0 + 22); m.pulso(ahora: t0 + 23)
        m.avanzar(metros: 1000, ahora: t0 + 100)
        XCTAssertEqual(musica.inicios, [nil, 45, 45, 45, nil])
    }

    func testMensajeSuenaUnaVezSinTocarLaMusica() {
        var p = plan([]); p.asignar(mensaje(1, "Mamá"))
        let m = iniciar(p), antes = musica.ordenes.count
        m.avanzar(metros: 999, ahora: t0 + 5); XCTAssertEqual(voz.dichos, [])
        m.avanzar(metros: 2, ahora: t0 + 6); XCTAssertEqual(voz.dichos, ["Mamá"])
        voz.hablando = false
        m.avanzar(metros: 500, ahora: t0 + 9); m.pulso(ahora: t0 + 10)
        XCTAssertEqual(voz.dichos, ["Mamá"]); XCTAssertEqual(musica.ordenes.count, antes)
        XCTAssertTrue(m.estado.registro.contains { $0.texto == "Mensaje de Mamá: sonó" && $0.tipo == .bien })
    }

    func testCancionYMensajeJuntosPrimeroLaCancion() {
        var p = plan([1]); p.asignar(mensaje(1, "Mamá"))
        let m = iniciar(p)
        m.avanzar(metros: 1000, ahora: t0 + 5)
        XCTAssertEqual(musica.ordenes.last, 1); XCTAssertEqual(voz.dichos, [])
        m.pulso(ahora: t0 + 6); XCTAssertEqual(voz.dichos, ["Mamá"])
    }

    func testSiLaCancionFallaElMensajeSuenaIgual() {
        var p = plan([1]); p.asignar(mensaje(1, "Mamá")); musica.noSuenan = [1]
        let m = iniciar(p)
        m.avanzar(metros: 1000, ahora: t0 + 5)
        for s in 6...40 { m.pulso(ahora: t0 + Double(s)) }
        XCTAssertEqual(voz.dichos, ["Mamá"])
    }

    func testMensajesEnFila() {
        var p = plan([]); p.asignar(mensaje(1, "A")); p.asignar(mensaje(1.01, "B"))
        let m = iniciar(p)
        m.avanzar(metros: 1100, ahora: t0 + 5); m.pulso(ahora: t0 + 6); XCTAssertEqual(voz.dichos, ["A"])
        voz.hablando = false; m.pulso(ahora: t0 + 7); XCTAssertEqual(voz.dichos, ["A", "B"])
    }

    func testMensajeQueNoAbreSeAnota() {
        var p = plan([]); p.asignar(mensaje(1, "Mamá")); voz.puede = false
        let m = iniciar(p); m.avanzar(metros: 1000, ahora: t0 + 5); m.pulso(ahora: t0 + 6)
        XCTAssertEqual(voz.dichos, ["Mamá"])
        XCTAssertTrue(m.estado.registro.contains { $0.texto == "Mensaje de Mamá: NO SONÓ" && $0.tipo == .mal })
    }

    func testRecuperarNoRepiteElMensaje() throws {
        var p = plan([]); p.asignar(mensaje(1, "Mamá"))
        let m = iniciar(p); m.avanzar(metros: 1000, ahora: t0 + 5)
        let e = try JSONDecoder().decode(EstadoCarrera.self, from: JSONEncoder().encode(m.estado))
        voz.hablando = false
        let otra = Motor(estado: e, musica: musica, voz: voz)
        otra.recuperar(ahora: t0 + 20); otra.avanzar(metros: 100, ahora: t0 + 21)
        XCTAssertEqual(voz.dichos, ["Mamá"])
    }

    func testPlanAntiguoSinMensajesNiCoro() throws {
        let j = #"{"nombre":"X","detalle":"","distanciaKm":10,"mezclar":false,"playlists":[],"puntos":[{"id":"A8B7DFF3-FEE5-4143-B113-DFC8FA0C591F","km":1,"cancion":{"id":7,"titulo":"T","artista":"A"}}]}"#
        let p = try JSONDecoder().decode(Plan.self, from: Data(j.utf8))
        XCTAssertNil(p.puntos[0].inicio); XCTAssertEqual(p.mensajes, [])
    }

    func testMoverYFilas() throws {
        var p = plan([3]); p.empezar(km: 3, en: 45.4); p.asignar(mensaje(3, "Mamá")); p.asignar(mensaje(7.5, "B"))
        XCTAssertTrue(p.filas.contains(7.5))
        p.mover(de: 3, a: 4.5)
        XCTAssertEqual(p.punto(en: 4.5)?.inicio, 45); XCTAssertEqual(p.mensaje(en: 4.5)?.nombre, "Mamá"); XCTAssertNil(p.mensaje(en: 3))
        p.empezar(km: 4.5, en: 0); XCTAssertNil(p.punto(en: 4.5)?.inicio)
        XCTAssertEqual(try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(p)), p)
    }
}
