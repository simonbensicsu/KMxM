import SwiftUI

struct PantallaCarrera: View {
    @EnvironmentObject var corredor: Corredor
    @State private var confirmar = false

    var body: some View {
        if let c = corredor.carrera {
            VStack(spacing: 0) {
                HStack {
                    Label(corredor.senal.isEmpty ? tr("Iniciando", "Starting") : corredor.senal, systemImage: c.simulada ? "figure.run" : "location.fill")
                    Spacer()
                    Text(textoTiempo(c.segundos)).monospacedDigit()
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.apagado)
                Spacer(minLength: 12)
                VStack(spacing: 0) {
                    Text(String(format: "%.2f", c.km)).font(.system(size: 120, weight: .heavy, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(Color.lima)
                    Text(c.fase == .pausada ? tr("EN PAUSA", "PAUSED") : tr("de \(textoKm(c.plan.distanciaKm)) kilómetros", "of \(textoKm(c.plan.distanciaKm)) kilometers")).font(.title3).foregroundStyle(Color.apagado)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 12)
                if let h = corredor.hablando {
                    Label(tr("Mensaje de \(h)", "Message from \(h)"), systemImage: "waveform").font(.headline).foregroundStyle(Color.lima)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
                }
                tarjeta(c)
                proxima(c).padding(.vertical, 20)
                if c.simulada {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Velocidad simulada: \(Int(corredor.velocidad)) km/h", "Simulated speed: \(Int(corredor.velocidad)) km/h")).font(.subheadline)
                        Slider(value: $corredor.velocidad, in: 5...300, step: 5).accessibilityLabel(tr("Velocidad simulada", "Simulated speed"))
                    }
                    .padding(.bottom, 14)
                }
                HStack(spacing: 12) {
                    if c.fase == .pausada {
                        Button(tr("Continuar", "Resume")) { corredor.continuar() }.buttonStyle(Boton(principal: true, alto: 72))
                    } else {
                        Button(tr("Pausar", "Pause")) { corredor.pausar() }.buttonStyle(Boton(principal: true, alto: 72))
                    }
                    Button(tr("Terminar", "Finish")) { confirmar = true }.buttonStyle(Boton(alto: 72))
                }
            }
            .padding(20).background(Color.tinta.ignoresSafeArea())
            .confirmationDialog(tr("¿Terminar la carrera?", "Finish this run?"), isPresented: $confirmar, titleVisibility: .visible) {
                Button(tr("Terminar", "Finish"), role: .destructive) { corredor.terminar() }
                Button(tr("Seguir corriendo", "Keep running"), role: .cancel) {}
            }
        }
    }

    private func tarjeta(_ c: EstadoCarrera) -> some View {
        let programada = c.pendiente?.punto ?? c.actual
        return VStack(alignment: .leading, spacing: 4) {
            Text(c.pendiente?.punto != nil ? tr("Cambiando…", "Changing…") : programada.map { tr("Canción del km \(textoKm($0.km))", "Km \(textoKm($0.km)) song") } ?? tr("Playlist base", "Base playlist"))
                .font(.subheadline.weight(.semibold))
            Text(programada?.cancion.titulo ?? corredor.sonando ?? tr("Nada sonando", "Nothing playing"))
                .font(.system(size: 30, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading).padding(18)
        .foregroundStyle(programada == nil ? .white : Color.tinta)
        .background(programada == nil ? Color.tarjeta : .lima, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private func proxima(_ c: EstadoCarrera) -> some View {
        let sig = c.siguiente
        let antes = c.plan.activos.last { c.disparados.contains($0.id) }?.km ?? 0
        let avance = sig.map { min(1, max(0, (c.km - antes) / max(0.01, $0.km - antes))) } ?? 1
        return VStack(alignment: .leading, spacing: 10) {
            ProgressView(value: avance).tint(.lima).accessibilityHidden(true)
            Text(sig.map { tr("En \(String(format: "%.2f", max(0, $0.km - c.km))) km: \($0.cancion.titulo)", "In \(String(format: "%.2f", max(0, $0.km - c.km))) km: \($0.cancion.titulo)") } ?? tr("No hay más canciones programadas", "No more songs set"))
                .font(.headline).foregroundStyle(Color.apagado).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
