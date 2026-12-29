import Combine
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Elegir en qué segundo empieza una canción, por ejemplo en el coro.
struct PantallaInicio: View {
    @EnvironmentObject var corredor: Corredor
    @Environment(\.dismiss) private var cerrar
    let punto: Punto
    @State private var segundo: Double
    @State private var sonandoEn: Double?
    @State private var musica = MusicaApple()
    private let reloj = Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()

    init(punto: Punto) { self.punto = punto; _segundo = State(initialValue: punto.inicio ?? 0) }

    private var limite: Double { max(1, (MusicaApple.item(punto.cancion.id)?.playbackDuration ?? 240) - 10) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text(punto.cancion.titulo).font(.title3.bold()).multilineTextAlignment(.center).lineLimit(2)
                VStack(spacing: 0) {
                    Text(textoTiempo(segundo)).font(.system(size: 72, weight: .heavy, design: .rounded)).monospacedDigit().foregroundStyle(Color.lima)
                    Text(segundo < 1 ? tr("Desde el principio", "From the beginning") : tr("La canción empieza aquí", "The song starts here")).foregroundStyle(Color.apagado)
                }
                Slider(value: $segundo, in: 0...limite, step: 1).accessibilityLabel(tr("Segundo de inicio", "Start time"))
                HStack { ForEach([-5.0, -1, 1, 5], id: \.self) { d in
                    Button(d > 0 ? "+\(Int(d)) s" : "−\(Int(-d)) s") { segundo = min(limite, max(0, segundo + d)) }.buttonStyle(Boton(alto: 44))
                } }
                Button(sonandoEn == nil ? tr("Escuchar desde aquí", "Listen from here") : tr("Escuchar otra vez desde \(textoTiempo(segundo))", "Listen again from \(textoTiempo(segundo))")) {
                    musica.poner(cancion: punto.cancion.id, inicio: segundo, despuesDe: nil)
                }
                .buttonStyle(Boton())
                if let s = sonandoEn {
                    Button(tr("¡Aquí empieza! (\(textoTiempo(s)))", "It starts here! (\(textoTiempo(s)))")) { segundo = min(limite, s.rounded(.down)) }.buttonStyle(Boton())
                    Text(tr("Toca el botón cuando oigas el coro.", "Tap the button when you hear the chorus.")).font(.footnote).foregroundStyle(Color.apagado)
                }
                Spacer()
                Button(tr("Guardar", "Save")) { corredor.plan.empezar(km: punto.km, en: segundo); cerrar() }.buttonStyle(Boton(principal: true))
            }
            .padding(20).background(Color.tinta.ignoresSafeArea())
            .navigationTitle(tr("Empezar en el coro", "Start at the chorus")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { cerrar() } } }
        }
        .preferredColorScheme(.dark)
        .onAppear { var p = Plan(); p.distanciaKm = punto.km; p.puntos = [punto]; musica.preparar(p, semilla: 1) }
        .onReceive(reloj) { _ in
            let e = musica.estado
            sonandoEn = e.sonando && e.id == punto.cancion.id ? musica.segundo : nil
        }
        .onDisappear { if sonandoEn != nil { musica.parar() } }
    }
}

/// Grabar o traer un audio para un kilómetro.
struct PantallaMensaje: View {
    @EnvironmentObject var corredor: Corredor
    @Environment(\.dismiss) private var cerrar
    @State private var km: Double
    /// Audio que llegó desde otra app, como WhatsApp. Falta elegir el kilómetro.
    private let recibido: URL?
    @StateObject private var grabador = Grabador()
    @StateObject private var voz = Voz()
    @State private var nombre = ""
    @State private var archivo: String?
    @State private var duracion = 0.0
    @State private var trayendo = false
    @State private var error: String?
    @State private var guardado = false

    init(km: Double, recibido: URL? = nil) { _km = State(initialValue: km); self.recibido = recibido }

    private var anterior: Mensaje? { corredor.plan.mensaje(en: km) }

    var body: some View {
        NavigationStack {
            Form {
                if recibido != nil {
                    Section {
                        Picker(tr("Kilómetro", "Kilometer"), selection: $km) { ForEach(corredor.plan.filas, id: \.self) { Text(textoKm($0)).tag($0) } }
                    } header: { Text(tr("¿En qué kilómetro suena?", "At which kilometer?")) } footer: {
                        if let a = anterior { Text(tr("Reemplazará el mensaje de \(a.nombre).", "It will replace the message from \(a.nombre).")).foregroundStyle(.orange) }
                    }
                }
                Section(tr("¿De quién es?", "Who is it from?")) { TextField(tr("Ej. Mamá", "E.g. Mom"), text: $nombre) }
                Section {
                    if let archivo {
                        Button { oir(archivo) } label: {
                            Label(voz.actual == nil ? tr("Escuchar (\(textoTiempo(duracion)))", "Listen (\(textoTiempo(duracion)))") : tr("Parar", "Stop"), systemImage: voz.actual == nil ? "play.fill" : "stop.fill")
                        }
                    }
                    Button { grabador.grabando ? grabador.parar() : grabar() } label: {
                        Label(grabador.grabando ? tr("Parar de grabar (\(textoTiempo(grabador.segundos)))", "Stop recording (\(textoTiempo(grabador.segundos)))")
                              : archivo == nil ? tr("Grabar", "Record") : tr("Grabar otra vez", "Record again"), systemImage: grabador.grabando ? "stop.circle.fill" : "mic.fill")
                            .foregroundStyle(grabador.grabando ? .red : .lima)
                    }
                    Button { voz.callar(); trayendo = true } label: { Label(tr("Traer un audio de Archivos", "Import from Files"), systemImage: "folder") }.disabled(grabador.grabando)
                    if let error { Text(error).foregroundStyle(.orange) }
                } footer: {
                    Text(tr("Para usar una nota de voz de WhatsApp, ábrela en WhatsApp y compártela con KMxM. Durante la carrera la música baja, suena el mensaje y la música vuelve a subir.", "To use a WhatsApp voice note, open WhatsApp and share it with KMxM. During the run the music gets quieter, the message plays, and the music comes back up."))
                }
                if recibido == nil, anterior != nil {
                    Button(tr("Borrar mensaje", "Delete message"), role: .destructive) { corredor.plan.quitarMensaje(km: km); limpiar(); cerrar() }
                }
            }
            .scrollContentBackground(.hidden).background(Color.tinta)
            .navigationTitle(recibido != nil ? tr("Audio recibido", "Shared audio") : tr("Mensaje del km \(textoKm(km))", "Km \(textoKm(km)) message")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { cerrar() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Guardar", "Save")) { guardar() }.disabled(archivo == nil || grabador.grabando) }
            }
            .fileImporter(isPresented: $trayendo, allowedContentTypes: [.audio] + ["opus", "ogg"].compactMap { UTType(filenameExtension: $0) }) { r in
                guard case .success(let u) = r else { return }
                let acceso = u.startAccessingSecurityScopedResource()
                defer { if acceso { u.stopAccessingSecurityScopedResource() } }
                recibir(u)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if let recibido, archivo == nil { recibir(recibido); try? FileManager.default.removeItem(at: recibido) }
            else if archivo == nil, let a = anterior { nombre = a.nombre; archivo = a.archivo; duracion = a.duracion } }
        .onDisappear { grabador.cancelar(); voz.callar(); if !guardado { limpiar() } }
    }

    private func oir(_ archivo: String) {
        if voz.actual != nil { voz.callar(); return }
        if !voz.decir(Mensaje(km: km, nombre: nombre, archivo: archivo, duracion: duracion)) { error = tr("No pude reproducirlo.", "I couldn't play it.") }
    }

    private func grabar() {
        voz.callar(); error = nil
        grabador.empezar { u in
            guard let u else { error = tr("No pude grabar. Activa el micrófono en Configuración → Apps → KMxM.", "I couldn't record. Turn on the microphone in Settings → Apps → KMxM."); return }
            recibir(u)
            try? FileManager.default.removeItem(at: u)
        }
    }

    private func recibir(_ u: URL) {
        error = nil
        let nuevo = UUID().uuidString + "." + (u.pathExtension.isEmpty ? "m4a" : u.pathExtension)
        do {
            try FileManager.default.copyItem(at: u, to: Voz.url(nuevo))
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: Voz.url(nuevo).path)
        } catch { self.error = tr("No pude copiar ese audio.", "I couldn't copy that audio."); return }
        guard let d = Voz.duracion(Voz.url(nuevo)) else {
            try? FileManager.default.removeItem(at: Voz.url(nuevo))
            error = tr("El iPhone no puede abrir ese tipo de audio. Prueba con otro o grábalo aquí.", "iPhone can't open that kind of audio. Try another one or record it here."); return
        }
        archivo = nuevo; duracion = d
    }

    private func guardar() {
        guard let archivo else { return }
        let n = nombre.trimmingCharacters(in: .whitespaces)
        corredor.plan.asignar(Mensaje(km: km, nombre: n.isEmpty ? tr("alguien especial", "someone special") : n, archivo: archivo, duracion: duracion))
        guardado = true
        limpiar()
        cerrar()
    }

    /// Borra los audios que ya no usa el plan.
    private func limpiar() {
        let usados = Set(corredor.plan.mensajes.map(\.archivo))
        for a in (try? FileManager.default.contentsOfDirectory(atPath: Voz.carpeta.path)) ?? [] where !usados.contains(a) {
            try? FileManager.default.removeItem(at: Voz.url(a))
        }
    }
}
