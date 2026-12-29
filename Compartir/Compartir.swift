import AVFoundation
import UIKit
import UniformTypeIdentifiers

/// Recibe un audio desde el menú Compartir de otra app (WhatsApp, Archivos…) y lo deja listo para KMxM.
/// Una extensión no puede abrir la app, así que el kilómetro se elige al entrar en KMxM.
@objc(Compartir)
final class Compartir: UIViewController {
    private let texto = UILabel(), boton = UIButton(configuration: .filled())
    private lazy var ingles = Buzon.ajustes?.string(forKey: "idioma") == "en"
    private func t(_ es: String, _ en: String) -> String { ingles ? en : es }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(red: 0.055, green: 0.067, blue: 0.086, alpha: 1)
        let titulo = UILabel()
        titulo.text = "KMxM"; titulo.font = .systemFont(ofSize: 34, weight: .heavy)
        titulo.textColor = UIColor(red: 0.776, green: 1, blue: 0.239, alpha: 1)
        texto.font = .preferredFont(forTextStyle: .title3); texto.textColor = .white
        texto.numberOfLines = 0; texto.textAlignment = .center
        texto.text = t("Recibiendo el audio…", "Receiving audio…")
        boton.configuration?.title = t("Listo", "Done")
        boton.configuration?.baseBackgroundColor = titulo.textColor; boton.configuration?.baseForegroundColor = .black
        boton.configuration?.buttonSize = .large
        boton.addAction(UIAction { [weak self] _ in self?.extensionContext?.completeRequest(returningItems: nil) }, for: .touchUpInside)
        let pila = UIStackView(arrangedSubviews: [titulo, texto, boton])
        pila.axis = .vertical; pila.spacing = 24; pila.alignment = .center
        pila.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pila)
        NSLayoutConstraint.activate([pila.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                                     pila.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
                                     pila.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28)])
        recibir()
    }

    private func recibir() {
        let adjuntos = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        // Sirve para saber cómo entrega el audio cada app si algo falla.
        Buzon.ajustes?.set(adjuntos.map { $0.registeredTypeIdentifiers.joined(separator: ", ") }, forKey: "ultimosTipos")
        guard let a = adjuntos.first else { mostrar(false); return }
        let tipos = a.registeredTypeIdentifiers
        let audio = tipos.first { UTType($0)?.conforms(to: .audio) == true }
        if audio == nil, tipos.contains(UTType.fileURL.identifier) {
            a.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { dato, _ in
                self.guardar((dato as? URL) ?? (dato as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }, a.suggestedName)
            }
        } else if let tipo = audio ?? tipos.first {
            // El archivo temporal se borra al salir de este bloque: hay que copiarlo aquí mismo.
            a.loadFileRepresentation(forTypeIdentifier: tipo) { u, _ in self.guardar(u, a.suggestedName) }
        } else { mostrar(false) }
    }

    private func guardar(_ origen: URL?, _ nombre: String?) {
        guard let origen, let carpeta = Buzon.carpeta else { mostrar(false); return }
        let acceso = origen.startAccessingSecurityScopedResource()
        defer { if acceso { origen.stopAccessingSecurityScopedResource() } }
        let propia = [origen.pathExtension, nombre.map { ($0 as NSString).pathExtension } ?? ""].first { !$0.isEmpty && $0 != "data" }
        for ext in [propia, "opus", "m4a"].compactMap({ $0 }) {
            let destino = carpeta.appending(path: "\(UUID().uuidString).\(ext)")
            guard (try? FileManager.default.copyItem(at: origen, to: destino)) != nil else { continue }
            if let r = try? AVAudioPlayer(contentsOf: destino), r.duration > 0.3 { mostrar(true); return }
            try? FileManager.default.removeItem(at: destino)
        }
        mostrar(false)
    }

    private func mostrar(_ bien: Bool) {
        DispatchQueue.main.async {
            self.texto.text = bien ? self.t("¡Audio recibido!\nAhora abre KMxM para elegir en qué kilómetro suena.", "Audio received!\nNow open KMxM to choose its kilometer.")
                                   : self.t("No pude abrir ese archivo como audio.", "I couldn't open that file as audio.")
        }
    }
}
