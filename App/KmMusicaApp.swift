import MediaPlayer
import SwiftUI

@main
struct KmMusicaApp: App {
    @StateObject private var corredor: Corredor
    @AppStorage("idioma") private var idioma = "es"
    @State private var recibido: Recibido?
    @Environment(\.scenePhase) private var fase
    init() {
        #if DEBUG
        _corredor = StateObject(wrappedValue: Demo.corredor())
        #else
        _corredor = StateObject(wrappedValue: Corredor())
        #endif
    }
    var body: some Scene {
        WindowGroup {
            Group {
                if corredor.carrera != nil { PantallaCarrera() } else { PantallaPlan() }
            }
            .id(idioma)   // al cambiar de idioma se redibuja todo; la carrera sigue
            .environment(\.locale, Idioma.locale)
            .environmentObject(corredor)
            .preferredColorScheme(.dark)
            .tint(.lima)
            .onChange(of: fase, initial: true) { if fase == .active { Buzon.ajustes?.set(idioma, forKey: "idioma"); revisarBuzon() } }
            .onChange(of: corredor.carrera == nil) { revisarBuzon() }
            .sheet(item: $recibido, onDismiss: revisarBuzon) { r in
                let filas = corredor.plan.filas
                PantallaMensaje(km: filas.first { corredor.plan.mensaje(en: $0) == nil } ?? filas.first ?? 1, recibido: r.url).environmentObject(corredor).tint(.lima)
            }
            .alert("KMxM", isPresented: Binding(get: { corredor.aviso != nil }, set: { if !$0 { corredor.aviso = nil } })) {
                Button(tr("Entendido", "OK"), role: .cancel) {}
            } message: { Text(corredor.aviso ?? "") }
        }
    }
}

extension KmMusicaApp {
    /// Muestra el audio que llegó desde WhatsApp u otra app. Si estás corriendo, espera a que termines.
    private func revisarBuzon() {
        guard corredor.carrera == nil, recibido == nil, let u = Buzon.primero else { return }
        // Si había otra ventana abierta se cierra; si no, esta no aparecería.
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first?.dismiss(animated: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if recibido == nil { recibido = Recibido(url: u) } }
    }
}

private struct Recibido: Identifiable { let id = UUID(); let url: URL }

extension Color {
    static let lima = Color(red: 0.776, green: 1, blue: 0.239)
    static let tinta = Color(red: 0.055, green: 0.067, blue: 0.086)
    static let tarjeta = Color(red: 0.102, green: 0.122, blue: 0.153)
    static let apagado = Color(red: 0.64, green: 0.68, blue: 0.73)
}

/// Botón principal (lima) o secundario.
struct Boton: ButtonStyle {
    var principal = false
    var alto: CGFloat = 52
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.headline).frame(maxWidth: .infinity, minHeight: alto).padding(.horizontal, 8)
            .foregroundStyle(principal ? Color.tinta : .white)
            .background(principal ? Color.lima : .tarjeta, in: RoundedRectangle(cornerRadius: 14))
            .opacity(c.isPressed ? 0.7 : 1)
    }
}

struct Ficha: View {
    let texto: String, activa: Bool, accion: () -> Void
    var body: some View {
        Button(action: accion) {
            Text(texto).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 40)
                .foregroundStyle(activa ? Color.tinta : .white)
                .background(activa ? Color.lima : .white.opacity(0.13), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(activa ? .isSelected : [])
    }
}

let distanciasComunes: [(String, Double)] = [("5K", 5), ("10K", 10), ("21K", 21.1), ("42K", 42.2)]
func nombreDistancia(_ km: Double) -> String { distanciasComunes.first { $0.1 == km }?.0 ?? "\(textoKm(km)) km" }
func textoDia(_ dia: String) -> String {
    guard let f = Carreras.fecha(dia) else { return dia }
    let d = DateFormatter(); d.locale = Idioma.locale; d.timeZone = TimeZone(identifier: "UTC"); d.dateFormat = tr("d 'de' MMMM yyyy", "MMMM d, yyyy")
    return d.string(from: f)
}
