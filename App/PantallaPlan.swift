import MediaPlayer
import SwiftUI

struct PantallaPlan: View {
    enum Hoja: Identifiable {
        case cancion(Double), inicio(Punto), mensaje(Double), buscar, revisar
        var id: String { switch self { case .cancion(let k): "c\(k)"; case .inicio(let p): "i\(p.id)"; case .mensaje(let k): "m\(k)"; case .buscar: "b"; case .revisar: "r" } }
    }
    @EnvironmentObject var corredor: Corredor
    @AppStorage("idioma") private var idioma = "es"
    @State private var hoja: Hoja?
    @State private var bloque = 0
    @State private var pidiendoKm = false
    @State private var kmTexto = ""
    @State private var kmAnterior: Double?
    @State private var elegirPlaylist = false

    private var filas: [Double] {
        let f = corredor.plan.filas
        guard bloques > 1 else { return f }
        let desde = Double(bloque * 10), hasta = bloque == bloques - 1 ? .infinity : desde + 10
        return f.filter { $0 > desde && $0 <= hasta }
    }
    /// Grupos de 10 km; un resto de hasta 3 km se queda en el último grupo (ej. 11–21.1).
    private var bloques: Int {
        let d = corredor.plan.distanciaKm
        return d > 13 ? Int(d / 10) + (d.truncatingRemainder(dividingBy: 10) > 3 ? 1 : 0) : 1
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(corredor.plan.nombre == "Mi carrera" ? tr("Mi carrera", "My race") : corredor.plan.nombre).font(.title2.bold())
                        Text([corredor.plan.dia.map(textoDia) ?? corredor.plan.detalle, "\(textoKm(corredor.plan.distanciaKm)) km"].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Color.apagado)
                        Button { hoja = .buscar } label: { Label(tr("Elegir carrera", "Choose race"), systemImage: "magnifyingglass") }
                            .buttonStyle(Boton(alto: 46)).padding(.top, 6)
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                }
                Section {
                    Button { abrirPlaylists() } label: {
                        HStack {
                            Image(systemName: "music.note.list").foregroundStyle(Color.lima)
                            VStack(alignment: .leading) {
                                Text(tr("Playlist base", "Base playlist")).font(.caption).foregroundStyle(Color.apagado)
                                Text(corredor.plan.playlists.isEmpty ? tr("Elegir", "Choose") : corredor.plan.nombresPlaylists).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.apagado)
                        }
                    }
                    Toggle(tr("Mezclar la playlist", "Shuffle playlist"), isOn: $corredor.plan.mezclar)
                    Button { hoja = .revisar } label: { Label(tr("Revisar antes de correr", "Pre-run check"), systemImage: "checklist") }
                }
                .listRowBackground(Color.tarjeta)

                Section {
                    ForEach(filas, id: \.self) { fila($0) }
                    Button { kmAnterior = nil; kmTexto = ""; pidiendoKm = true } label: { Label(tr("Agregar punto exacto (ej. 20.5)", "Add exact point (e.g. 20.5)"), systemImage: "plus") }
                } header: {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("Canción de cada kilómetro", "Song for each kilometer"))
                        if bloques > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack { ForEach(0..<bloques, id: \.self) { i in
                                    let fin = i == bloques - 1 ? textoKm(corredor.plan.distanciaKm) : "\(i * 10 + 10)"
                                    Ficha(texto: "\(i * 10 + 1)–\(fin)", activa: bloque == i) { bloque = i }
                                } }
                            }
                        }
                    }
                    .textCase(nil).padding(.bottom, 4)
                }
                .listRowBackground(Color.tarjeta)
            }
            .listSectionSpacing(12).contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden).background(Color.tinta)
            .navigationTitle("KMxM").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Idioma / Language", selection: $idioma) { ForEach(Idioma.allCases, id: \.rawValue) { Text($0.nombre).tag($0.rawValue) } }
                    } label: { Image(systemName: "globe") }
                    .accessibilityLabel("Idioma / Language")
                }
                ToolbarItem(placement: .topBarTrailing) { NavigationLink { PantallaHistorial() } label: { Image(systemName: "clock.arrow.circlepath") }.accessibilityLabel(tr("Registro de carreras", "Run history")) }
            }
            .safeAreaInset(edge: .bottom) { botones }
            .onChange(of: corredor.plan.distanciaKm) { bloque = 0 }
            .sheet(item: $hoja) { h in
                switch h {
                case .cancion(let km): Selector { elegir($0, km) }.ignoresSafeArea()
                case .inicio(let p): PantallaInicio(punto: p)
                case .mensaje(let km): PantallaMensaje(km: km)
                case .buscar: PantallaBuscar()
                case .revisar: PantallaRevision()
                }
            }
            .alert(kmAnterior == nil ? tr("Punto exacto", "Exact point") : tr("Cambiar kilómetro", "Change kilometer"), isPresented: $pidiendoKm) {
                TextField(tr("Kilómetro", "Kilometer"), text: $kmTexto).keyboardType(.decimalPad)
                Button(tr("Cancelar", "Cancel"), role: .cancel) {}
                Button(kmAnterior == nil ? tr("Elegir canción", "Choose song") : tr("Guardar", "Save")) { guardarKm() }
                if kmAnterior == nil { Button(tr("Mensaje de voz", "Voice message")) { guardarKm(mensaje: true) } }
            } message: { Text(tr("Un número mayor que 0 y hasta \(textoKm(corredor.plan.distanciaKm)). Acepta decimales.", "A number above 0 and up to \(textoKm(corredor.plan.distanciaKm)). Decimals are fine.")) }
            .sheet(isPresented: $elegirPlaylist) { PantallaPlaylists() }
            #if DEBUG
            .task { if UserDefaults.standard.bool(forKey: "verplaylists") { try? await Task.sleep(for: .seconds(1)); abrirPlaylists() } }
            #endif
        }
    }

    private func fila(_ km: Double) -> some View {
        let p = corredor.plan.punto(en: km), m = corredor.plan.mensaje(en: km), exacto = km != km.rounded()
        return HStack(spacing: 12) {
            Text(textoKm(km)).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(p == nil && m == nil ? .white : Color.lima).frame(width: 56, alignment: .leading)
            VStack(alignment: .leading) {
                Text(p?.cancion.titulo ?? tr("Playlist base", "Base playlist")).foregroundStyle(p == nil ? Color.apagado : .white).lineLimit(2)
                if let a = p?.cancion.artista, !a.isEmpty { Text(a).font(.caption).foregroundStyle(Color.apagado).lineLimit(1) }
                if let i = p?.inicio { extra("forward.end.fill", tr("Empieza en \(textoTiempo(i))", "Starts at \(textoTiempo(i))")) }
                if let m { extra("mic.fill", tr("Mensaje de \(m.nombre)", "Message from \(m.nombre)")) }
            }
            Spacer(minLength: 4)
            if p == nil && m == nil {
                Menu(tr("Ajustar", "Set")) {
                    Button(tr("Elegir canción", "Choose song"), systemImage: "music.note") { abrirSelector(km) }
                    Button(tr("Agregar mensaje de voz", "Add voice message"), systemImage: "mic") { hoja = .mensaje(km) }
                }
                .buttonStyle(.bordered).tint(.white)
                    .accessibilityLabel(tr("Ajustar canción del kilómetro \(textoKm(km))", "Set song for kilometer \(textoKm(km))"))
            } else {
                Menu(tr("Cambiar", "Change")) {
                    Button(p == nil ? tr("Elegir canción", "Choose song") : tr("Elegir otra canción", "Choose another song"), systemImage: "music.note") { abrirSelector(km) }
                    if let p { Button(tr("Empezar en el coro", "Start at the chorus"), systemImage: "forward.end") { conPermiso { hoja = .inicio(p) } } }
                    Button(m == nil ? tr("Agregar mensaje de voz", "Add voice message") : tr("Cambiar mensaje de voz", "Edit voice message"), systemImage: "mic") { hoja = .mensaje(km) }
                    Button(tr("Cambiar kilómetro", "Change kilometer"), systemImage: "ruler") { kmAnterior = km; kmTexto = textoKm(km); pidiendoKm = true }
                    if p != nil || exacto {
                        Button(exacto ? tr("Borrar punto", "Delete point") : tr("Usar playlist base", "Use base playlist"), systemImage: "trash", role: .destructive) {
                            corredor.plan.quitar(km: km)
                            if exacto { corredor.plan.quitarMensaje(km: km) }
                        }
                    }
                }
                .buttonStyle(.bordered).accessibilityLabel(tr("Cambiar canción del kilómetro \(textoKm(km))", "Change song for kilometer \(textoKm(km))"))
            }
        }
    }

    private func extra(_ icono: String, _ texto: String) -> some View {
        HStack(spacing: 5) { Image(systemName: icono).accessibilityHidden(true); Text(texto).lineLimit(1) }.font(.caption).foregroundStyle(Color.lima)
    }

    private var botones: some View {
        HStack {
            Button(tr("Simular", "Simulate")) { corredor.iniciar(simulada: true) }.buttonStyle(Boton())
            Button(tr("Iniciar", "Start")) { corredor.iniciar(simulada: false) }.buttonStyle(Boton(principal: true))
        }
        .padding(.horizontal).padding(.vertical, 10).background(Color.tinta)
    }

    private func conPermiso(_ hacer: @escaping () -> Void) {
        MPMediaLibrary.requestAuthorization { e in
            DispatchQueue.main.async {
                if e == .authorized { hacer() } else { corredor.aviso = tr("Activa Apple Music en Configuración → Apps → KMxM.", "Turn on Apple Music in Settings → Apps → KMxM.") }
            }
        }
    }
    private func abrirSelector(_ km: Double) { conPermiso { hoja = .cancion(km) } }
    private func abrirPlaylists() { conPermiso { elegirPlaylist = true } }

    private func elegir(_ item: MPMediaItem?, _ km: Double) {
        hoja = nil
        guard let item else { return }
        guard MusicaApple.item(item.persistentID) != nil else {
            corredor.aviso = tr("No puedo controlar esa canción. En la app Música, agrégala a tu biblioteca o a una playlist y descárgala.", "I can't control that song. In the Music app, add it to your library or a playlist and download it."); return
        }
        corredor.plan.asignar(CancionRef(id: item.persistentID, titulo: item.title ?? tr("Sin título", "Untitled"), artista: item.artist ?? ""), km: km)
    }

    private func guardarKm(mensaje: Bool = false) {
        guard let km = Plan.leerKm(kmTexto, maximo: corredor.plan.distanciaKm) else {
            corredor.aviso = tr("Escribe un kilómetro entre 0 y \(textoKm(corredor.plan.distanciaKm)), como 20.5.", "Type a kilometer between 0 and \(textoKm(corredor.plan.distanciaKm)), like 20.5."); return
        }
        if let a = kmAnterior { corredor.plan.mover(de: a, a: km) } else if mensaje { hoja = .mensaje(km) } else { abrirSelector(km) }
    }
}

/// Se pueden elegir varias; suenan en el orden en que se tocan.
struct PantallaPlaylists: View {
    private struct Fila: Identifiable { let id: UInt64, nombre: String, total: Int, descargadas: Int }
    @EnvironmentObject var corredor: Corredor
    @Environment(\.dismiss) private var cerrar
    // La lista se carga aquí mismo: si venía de la otra pantalla, se abría vacía.
    @State private var filas: [Fila]?

    var body: some View {
        NavigationStack {
            List {
                if let filas, !filas.isEmpty {
                    Section {
                        ForEach(filas) { fila($0) }
                    } footer: { Text(tr("Toca una o varias. Suenan en el orden en que las tocas, o mezcladas si activas Mezclar. En la carrera solo suenan las canciones descargadas.", "Tap one or more. They play in the order you tap them, or mixed if Shuffle is on. Only downloaded songs play during a run.")) }
                    .listRowBackground(Color.tarjeta)
                }
            }
            .scrollContentBackground(.hidden).background(Color.tinta)
            .overlay {
                if filas == nil { ProgressView() }
                else if filas?.isEmpty == true { ContentUnavailableView(tr("No hay playlists", "No playlists"), systemImage: "music.note.list", description: Text(tr("Crea una en la app Música y descárgala.", "Create one in the Music app and download it."))) }
            }
            .navigationTitle(tr("Tus playlists", "Your playlists")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Listo", "Done")) { cerrar() } }
            .task {
                filas = MusicaApple.playlists().map { p in
                    Fila(id: p.persistentID, nombre: p.name ?? tr("Sin nombre", "Untitled"), total: p.count, descargadas: p.items.filter { !$0.isCloudItem }.count)
                }
                .sorted { $0.descargadas > $1.descargadas }
                #if DEBUG
                Guardado.escribir(filas!.map { "\($0.nombre) | \($0.descargadas)/\($0.total) | \(corredor.plan.playlists.map(\.id).contains($0.id))" }, "diag1.json")
                #endif
            }
        }
        .preferredColorScheme(.dark)
    }

    private func fila(_ p: Fila) -> some View {
        let puesto = corredor.plan.playlists.firstIndex { $0.id == p.id }
        return Button {
            if let puesto { corredor.plan.playlists.remove(at: puesto) }
            else { corredor.plan.playlists.append(PlaylistRef(id: p.id, nombre: p.nombre)) }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(p.nombre).foregroundStyle(.white)
                    Text(tr("\(p.descargadas) de \(p.total) canciones descargadas", "\(p.descargadas) of \(p.total) songs downloaded")).font(.caption)
                        .foregroundStyle(p.descargadas == p.total ? Color.apagado : .orange)
                }
                Spacer()
                Image(systemName: puesto.map { "\($0 + 1).circle.fill" } ?? "circle").font(.title2)
                    .foregroundStyle(puesto == nil ? Color.apagado : .lima)
            }
        }
        .accessibilityAddTraits(puesto == nil ? [] : .isSelected)
    }
}

struct Selector: UIViewControllerRepresentable {
    let alElegir: (MPMediaItem?) -> Void
    func makeUIViewController(context: Context) -> MPMediaPickerController {
        let c = MPMediaPickerController(mediaTypes: .music)
        c.showsCloudItems = false
        c.allowsPickingMultipleItems = false
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: MPMediaPickerController, context: Context) {}
    func makeCoordinator() -> Coordinador { Coordinador(alElegir) }
    final class Coordinador: NSObject, MPMediaPickerControllerDelegate {
        let alElegir: (MPMediaItem?) -> Void
        init(_ a: @escaping (MPMediaItem?) -> Void) { alElegir = a }
        func mediaPicker(_ p: MPMediaPickerController, didPickMediaItems c: MPMediaItemCollection) { alElegir(c.items.first) }
        func mediaPickerDidCancel(_ p: MPMediaPickerController) { alElegir(nil) }
    }
}
