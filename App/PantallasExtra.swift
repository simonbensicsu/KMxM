import SwiftUI

struct PantallaBuscar: View {
    @EnvironmentObject var corredor: Corredor
    @Environment(\.dismiss) private var cerrar
    @StateObject private var buscador = Buscador()
    @AppStorage("ciudad") private var ciudad = ""
    @State private var mes = 0
    @State private var filtro: Double?
    @State private var manual = false
    @State private var tarea: Task<Void, Never>?

    private let meses: [Date] = {
        let c = Calendar.current, i = c.dateInterval(of: .month, for: Date())!.start
        return (0..<12).compactMap { c.date(byAdding: .month, value: $0, to: i) }
    }()
    private func nombreMes(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Idioma.locale; f.dateFormat = "LLL yyyy"; return f.string(from: d)
    }
    private func filtrar(_ l: [Carrera]) -> [Carrera] {
        guard let f = filtro else { return l }
        return l.filter { $0.distancias.isEmpty || $0.distancias.contains(f) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField(tr("Ciudad, ej. New York", "City, e.g. New York"), text: $ciudad).submitLabel(.search).onSubmit(buscar).textContentType(.addressCity)
                        Button(tr("Buscar", "Search"), action: buscar).buttonStyle(.borderedProminent).foregroundStyle(Color.tinta)
                    }
                    .listRowBackground(Color.tarjeta)
                    fichas(meses.indices.map { ($0, nombreMes(meses[$0])) }, mes) { mes = $0; if buscador.buscado { buscar() } }
                    fichas([(-1, tr("Todas", "All"))] + distanciasComunes.indices.map { ($0, distanciasComunes[$0].0) },
                           distanciasComunes.firstIndex { $0.1 == filtro } ?? -1) { filtro = $0 < 0 ? nil : distanciasComunes[$0].1 }
                }
                if buscador.buscando { HStack { Spacer(); ProgressView(tr("Buscando carreras…", "Finding races…")); Spacer() }.listRowBackground(Color.clear) }
                if let m = buscador.mensaje { Text(m).foregroundStyle(.orange).listRowBackground(Color.clear) }
                let cerca = filtrar(buscador.cerca), pais = filtrar(buscador.pais)
                if !cerca.isEmpty { Section(tr("Cerca de \(ciudad) (\(cerca.count))", "Near \(ciudad) (\(cerca.count))")) { ForEach(cerca) { fila($0) } }.listRowBackground(Color.tarjeta) }
                if !pais.isEmpty { Section(tr("En el resto del país (\(pais.count))", "Elsewhere in the country (\(pais.count))")) { ForEach(pais) { fila($0) } }.listRowBackground(Color.tarjeta) }
                if buscador.buscado, !buscador.buscando, cerca.isEmpty, pais.isEmpty, buscador.mensaje == nil {
                    Text(tr("No encontré carreras con esos datos. Prueba otro mes o agrega la tuya.", "No races found. Try another month or add your own.")).foregroundStyle(Color.apagado).listRowBackground(Color.clear)
                }
                Section {
                    Button { manual = true } label: { Label(tr("Agregar mi carrera a mano", "Add my race manually"), systemImage: "plus") }
                } footer: {
                    Text(LocalizedStringKey(tr("Fuentes: RunSignup, calendario de AIMS y [RunDida](https://rundida.com) (CC BY 4.0). No están todas las carreras y las fechas pueden cambiar: confirma siempre en la página oficial.", "Sources: RunSignup, the AIMS calendar and [RunDida](https://rundida.com) (CC BY 4.0). Not every race is listed and dates can change: always confirm on the official website.")))
                }
                .listRowBackground(Color.tarjeta)
            }
            .scrollContentBackground(.hidden).background(Color.tinta)
            .navigationTitle(tr("Elegir carrera", "Choose race")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Cerrar", "Close")) { cerrar() } }
            .navigationDestination(isPresented: $manual) { CarreraManual { cerrar() } }
            .task {
                #if DEBUG
                if let c = UserDefaults.standard.string(forKey: "buscar") { ciudad = c; mes = UserDefaults.standard.integer(forKey: "mes"); buscar() }
                #endif
            }
        }
        .preferredColorScheme(.dark)
    }

    private func buscar() {
        tarea?.cancel()
        tarea = Task { await buscador.buscar(ciudad: ciudad, mes: meses[mes]) }
    }

    private func fichas(_ l: [(Int, String)], _ activa: Int, _ accion: @escaping (Int) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack { ForEach(l, id: \.0) { i in Ficha(texto: i.1, activa: i.0 == activa) { accion(i.0) } } }
        }
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowSeparator(.hidden)
    }

    private func fila(_ c: Carrera) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(c.nombre).font(.headline)
            Text([textoDia(c.dia), c.lugar].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.apagado)
            let ds = c.distancias.isEmpty ? distanciasComunes.map(\.1) : c.distancias
            if c.distancias.isEmpty { Text(tr("La fuente no dice la distancia. Toca la tuya:", "The source doesn't list the distance. Tap yours:")).font(.caption).foregroundStyle(.orange) }
            else { Text(tr("Toca tu distancia para elegirla", "Tap your distance to choose it")).font(.caption).foregroundStyle(Color.apagado) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack { ForEach(ds, id: \.self) { d in Ficha(texto: nombreDistancia(d), activa: false) { elegir(c, d) } } }
            }
            HStack {
                if let u = c.enlace { Link(tr("Ver página", "View website"), destination: u) }
                Spacer()
                Text(c.fuente).foregroundStyle(Color.apagado)
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
    }

    private func elegir(_ c: Carrera, _ km: Double) {
        corredor.plan.nombre = c.nombre
        corredor.plan.dia = c.dia; corredor.plan.detalle = ""
        corredor.plan.distanciaKm = km
        cerrar()
    }
}

struct CarreraManual: View {
    @EnvironmentObject var corredor: Corredor
    let listo: () -> Void
    @State private var nombre = ""
    @State private var km = "10"
    @State private var conFecha = false
    @State private var fecha = Date()
    private var valor: Double? { Plan.leerKm(km, maximo: 300) }

    var body: some View {
        Form {
            TextField(tr("Nombre de la carrera", "Race name"), text: $nombre)
            Section(tr("Distancia en kilómetros", "Distance in kilometers")) {
                TextField(tr("Ej. 21.1", "E.g. 21.1"), text: $km).keyboardType(.decimalPad)
                HStack { ForEach(distanciasComunes, id: \.1) { d in Ficha(texto: d.0, activa: valor == d.1) { km = textoKm(d.1) } } }
                if valor == nil { Text(tr("Escribe un número mayor que 0.", "Type a number above 0.")).foregroundStyle(.orange) }
            }
            Section { Toggle(tr("Poner fecha", "Add date"), isOn: $conFecha); if conFecha { DatePicker(tr("Fecha", "Date"), selection: $fecha, displayedComponents: .date) } }
            Button(tr("Usar esta carrera", "Use this race")) {
                guard let valor else { return }
                let n = nombre.trimmingCharacters(in: .whitespaces)
                corredor.plan.nombre = n.isEmpty ? "Mi carrera" : n
                let f = Calendar.current.dateComponents([.year, .month, .day], from: fecha)
                corredor.plan.dia = conFecha ? String(format: "%04d-%02d-%02d", f.year!, f.month!, f.day!) : nil
                corredor.plan.detalle = ""
                corredor.plan.distanciaKm = valor
                listo()
            }
            .buttonStyle(Boton(principal: true)).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        .navigationTitle("Mi carrera")
    }
}

struct PantallaRevision: View {
    @EnvironmentObject var corredor: Corredor
    @Environment(\.dismiss) private var cerrar
    @StateObject private var revision = Revision()

    var body: some View {
        NavigationStack {
            List {
                Section { ForEach(revision.filas) { fila($0) } }
                if revision.faltanPermisos { Button(tr("Dar permisos", "Grant permissions")) { revision.pedirPermisos() }.buttonStyle(Boton(principal: true)).listRowBackground(Color.clear) }
                Section {
                    Text(tr("El iPhone no siempre dice la verdad sobre lo descargado. Para estar seguro: activa el modo avión, apaga el wifi y pulsa el botón. Sonará un momento cada canción.", "iPhone doesn't always report downloads correctly. To be sure, turn on airplane mode, turn off Wi-Fi and tap the button. Each song will play briefly."))
                    Button(revision.probando ? tr("Probando…", "Testing…") : tr("Probar mis canciones", "Test my songs")) { revision.probarCanciones() }.disabled(revision.probando || corredor.plan.activos.isEmpty)
                    ForEach(revision.resultados) { fila($0) }
                } header: { Text(tr("¿Están descargadas?", "Are they downloaded?")) }
                Section(tr("Recuerda", "Remember")) {
                    Label(tr("Descarga también la playlist base en la app Música", "Download your base playlist in the Music app too"), systemImage: "arrow.down.circle")
                    Label(tr("Inicia con la app abierta; después puedes bloquear la pantalla", "Start with the app open; then you can lock the screen"), systemImage: "lock")
                    Label(tr("No cierres la app deslizándola hacia arriba", "Don't swipe the app closed"), systemImage: "hand.raised")
                }
            }
            .navigationTitle(tr("Revisar antes de correr", "Pre-run check")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Cerrar", "Close")) { cerrar() } }
            .onAppear { revision.empezar(corredor.plan) }
            .onDisappear { revision.acabar() }
        }
        .preferredColorScheme(.dark)
    }

    private func fila(_ f: Revision.Fila) -> some View {
        let (icono, color): (String, Color) = switch f.estado {
        case .bien: ("checkmark.circle.fill", .lima)
        case .mal: ("xmark.circle.fill", .red)
        case .atencion: ("exclamationmark.triangle.fill", .orange)
        case .esperando: ("hourglass", .apagado)
        }
        return HStack {
            Image(systemName: icono).foregroundStyle(color).frame(width: 28)
            VStack(alignment: .leading) { Text(f.id); Text(f.detalle).font(.subheadline).foregroundStyle(Color.apagado) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PantallaHistorial: View {
    @EnvironmentObject var corredor: Corredor
    var body: some View {
        List {
            ForEach(corredor.historial) { c in
                NavigationLink { detalle(c) } label: {
                    VStack(alignment: .leading) {
                        Text(c.plan.nombre + (c.simulada ? tr(" (simulación)", " (simulation)") : "")).font(.headline)
                        Text("\(fecha(c.inicio)) · \(String(format: "%.2f", c.km)) km · \(textoTiempo(c.segundos))").font(.subheadline).foregroundStyle(Color.apagado)
                    }
                }
            }
            .onDelete { corredor.borrarHistorial($0) }
        }
        .overlay { if corredor.historial.isEmpty { ContentUnavailableView(tr("Sin carreras todavía", "No runs yet"), systemImage: "figure.run", description: Text(tr("Aquí verás cada cambio de canción.", "You'll see every song change here."))) } }
        .navigationTitle(tr("Registro", "History"))
    }

    private func fecha(_ d: Date) -> String { d.formatted(.dateTime.day().month().hour().minute().locale(Idioma.locale)) }

    private func detalle(_ c: EstadoCarrera) -> some View {
        List(c.registro) { r in
            HStack(alignment: .top) {
                Image(systemName: r.tipo == .bien ? "checkmark.circle.fill" : r.tipo == .mal ? "xmark.circle.fill" : "circle.fill")
                    .foregroundStyle(r.tipo == .bien ? Color.lima : r.tipo == .mal ? .red : .apagado)
                VStack(alignment: .leading) {
                    Text(r.texto)
                    Text("km \(String(format: "%.2f", r.km)) · \(r.hora.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(Color.apagado)
                }
            }
        }
        .navigationTitle(c.plan.nombre).navigationBarTitleDisplayMode(.inline)
        .toolbar { ShareLink(item: texto(c)) }
    }

    private func texto(_ c: EstadoCarrera) -> String {
        c.registro.map { "\($0.hora.formatted(date: .omitted, time: .standard)) | km \(String(format: "%.2f", $0.km)) | \($0.texto)" }.joined(separator: "\n")
    }
}
