import PhotosUI
import SwiftUI

/// Se achican porque las fotos se sincronizan completas.
func achicar(_ imagen: UIImage, maximo: CGFloat) -> String? {
  let escala = min(1, maximo / max(imagen.size.width, imagen.size.height))
  let tamano = CGSize(width: imagen.size.width * escala, height: imagen.size.height * escala)
  let formato = UIGraphicsImageRendererFormat()
  formato.scale = 1
  return UIGraphicsImageRenderer(size: tamano, format: formato)
    .jpegData(withCompressionQuality: 0.72) { _ in imagen.draw(in: CGRect(origin: .zero, size: tamano)) }
    .base64EncodedString()
}

func imagen(_ base64: String?) -> UIImage? {
  base64.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:))
}

/// Botón que ofrece sacar una foto o elegirla de la galería.
struct ElegirFoto<Etiqueta: View>: View {
  let maximo: CGFloat
  @Binding var jpg: String?
  @ViewBuilder let etiqueta: Etiqueta

  @State private var preguntando = false
  @State private var camara = false
  @State private var galeria = false
  @State private var elegida: PhotosPickerItem?
  @State private var fallo = false

  var body: some View {
    Button { preguntando = true } label: { etiqueta }
      .confirmationDialog("Foto", isPresented: $preguntando) {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
          Button("Sacar foto") { camara = true }
        }
        Button("Elegir de la galería") { galeria = true }
        if jpg != nil { Button("Quitar foto", role: .destructive) { jpg = nil } }
      }
      .photosPicker(isPresented: $galeria, selection: $elegida, matching: .images)
      .fullScreenCover(isPresented: $camara) {
        Camara { jpg = achicar($0, maximo: maximo) }.ignoresSafeArea()
      }
      .onChange(of: elegida) { _, item in
        guard let item else { return }
        elegida = nil
        Task {
          if let datos = try? await item.loadTransferable(type: Data.self),
            let foto = UIImage(data: datos)
          {
            jpg = achicar(foto, maximo: maximo)
          } else {
            fallo = true
          }
        }
      }
      .alert("No se pudo abrir la foto", isPresented: $fallo) {} message: {
        Text("Prueba con otra o sácala de nuevo.")
      }
  }
}

private struct Camara: UIViewControllerRepresentable {
  let alSacar: (UIImage) -> Void
  @Environment(\.dismiss) private var cerrar

  func makeCoordinator() -> Coordinador { Coordinador(self) }

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let c = UIImagePickerController()
    c.sourceType = .camera
    c.delegate = context.coordinator
    return c
  }
  func updateUIViewController(_ c: UIImagePickerController, context: Context) {}

  final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let camara: Camara
    init(_ camara: Camara) { self.camara = camara }

    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      if let foto = info[.originalImage] as? UIImage { camara.alSacar(foto) }
      camara.cerrar()
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { camara.cerrar() }
  }
}
