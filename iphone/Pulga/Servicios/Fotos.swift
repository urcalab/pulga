import PhotosUI
import SwiftUI

/// Se achican porque las fotos se sincronizan completas. Al dibujarlas de nuevo pierden
/// lo que trae el original, como el lugar donde se sacaron.
func achicar(_ imagen: UIImage, maximo: CGFloat) -> Data {
  let escala = min(1, maximo / max(imagen.size.width, imagen.size.height))
  let tamano = CGSize(width: imagen.size.width * escala, height: imagen.size.height * escala)
  let formato = UIGraphicsImageRendererFormat()
  formato.scale = 1
  return UIGraphicsImageRenderer(size: tamano, format: formato)
    .jpegData(withCompressionQuality: 0.72) { _ in imagen.draw(in: CGRect(origin: .zero, size: tamano)) }
}

func imagen(_ base64: String?) -> UIImage? {
  base64.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:))
}

/// Botón que ofrece sacar una foto o elegirla de la galería.
struct PedirFotos<Etiqueta: View>: View {
  let maximo: CGFloat
  /// Cuántas se pueden elegir de una vez.
  var cuantas = 1
  var quitar: (() -> Void)?
  let alElegir: ([Data]) -> Void
  @ViewBuilder let etiqueta: Etiqueta

  @State private var preguntando = false
  @State private var camara = false
  @State private var galeria = false
  @State private var elegidas: [PhotosPickerItem] = []
  @State private var fallo = false

  var body: some View {
    Button { preguntando = true } label: { etiqueta }
      .confirmationDialog("Foto", isPresented: $preguntando) {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
          Button("Sacar foto") { camara = true }
        }
        Button("Elegir de la galería") { galeria = true }
        if let quitar { Button("Quitar foto", role: .destructive, action: quitar) }
      }
      .photosPicker(
        isPresented: $galeria, selection: $elegidas, maxSelectionCount: cuantas, matching: .images)
      .fullScreenCover(isPresented: $camara) {
        Camara { alElegir([achicar($0, maximo: maximo)]) }.ignoresSafeArea()
      }
      .onChange(of: elegidas) { _, items in
        guard !items.isEmpty else { return }
        elegidas = []
        Task {
          var listas: [Data] = []
          for item in items {
            if let datos = try? await item.loadTransferable(type: Data.self),
              let foto = UIImage(data: datos)
            {
              listas.append(achicar(foto, maximo: maximo))
            }
          }
          if !listas.isEmpty { alElegir(listas) }
          fallo = listas.count < items.count
        }
      }
      .alert("No se pudo abrir la foto", isPresented: $fallo) {} message: {
        Text("Prueba con otra o sácala de nuevo.")
      }
  }
}

/// Una sola foto, guardada dentro del registro.
struct ElegirFoto<Etiqueta: View>: View {
  let maximo: CGFloat
  @Binding var jpg: String?
  @ViewBuilder let etiqueta: Etiqueta

  var body: some View {
    PedirFotos(
      maximo: maximo, quitar: jpg == nil ? nil : { jpg = nil },
      alElegir: { jpg = $0.first?.base64EncodedString() }) { etiqueta }
  }
}

struct Camara: UIViewControllerRepresentable {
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

// MARK: Fotos de lo que se hizo

/// Una foto de algo que se hizo. Si no está en el teléfono la baja; mientras tanto, o si no
/// se puede, queda el recuadro.
struct FotoDeHecho: View {
  let id: String
  /// Con lado, una miniatura cuadrada; sin él, completa.
  var lado: CGFloat?
  @Environment(Pulga.self) private var pulga
  @Environment(\.displayScale) private var densidad
  @State private var foto: UIImage?
  @State private var buscando = true

  var body: some View {
    contenido
      // También cuando vuelve la señal o el otro teléfono termina de subirla.
      .task(id: "\(id) \(pulga.vuelta)") {
        guard foto == nil else { return }
        let completa = await pulga.foto(id).flatMap(UIImage.init(data:))
        if let completa, let lado {
          let medida = lado * densidad * completa.size.width / min(completa.size.width, completa.size.height)
          let alto = medida * completa.size.height / completa.size.width
          foto = await completa.byPreparingThumbnail(ofSize: CGSize(width: medida, height: alto))
        } else {
          foto = completa
        }
        buscando = false
      }
  }

  @ViewBuilder private var contenido: some View {
    if let lado {
      Group {
        if let foto {
          Image(uiImage: foto).resizable().scaledToFill()
        } else {
          espera
        }
      }
      .frame(width: lado, height: lado)
      .background(Color.suave)
      .clipShape(.rect(cornerRadius: 14))
      .contentShape(.rect)
    } else if let foto {
      Ampliable(foto: foto)
    } else {
      VStack(spacing: 12) {
        espera
        if !buscando {
          Text("Todavía no llega. Revisa la conexión, o espera a que suba desde el otro teléfono.")
            .foregroundStyle(Color.gris).multilineTextAlignment(.center)
        }
      }
      .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  @ViewBuilder private var espera: some View {
    if buscando { ProgressView() } else { Image(systemName: "photo").foregroundStyle(Color.gris) }
  }
}

/// Se agranda con dos dedos o tocando dos veces.
struct Ampliable: View {
  let foto: UIImage
  @State private var escala = 1.0
  @GestureState private var pellizco = 1.0

  var body: some View {
    GeometryReader { caja in
      ScrollView([.horizontal, .vertical]) {
        Image(uiImage: foto).resizable().scaledToFit()
          .frame(width: caja.size.width * max(1, escala * pellizco))
          .frame(minHeight: caja.size.height)
      }
      .gesture(
        MagnifyGesture().updating($pellizco) { v, e, _ in e = v.magnification }
          .onEnded { escala = min(6, max(1, escala * $0.magnification)) }
      )
      .onTapGesture(count: 2) { withAnimation { escala = escala > 1 ? 1 : 2.5 } }
    }
  }
}

/// Las fotos de algo que se hizo, con el botón para sumar otras al final.
struct TiraFotos: View {
  let ids: [String]
  var agregar: (([Data]) -> Void)?
  var sePuedeQuitar: (String) -> Bool = { _ in true }
  let quitar: (String) -> Void
  @State private var abierta: Abierta?

  private struct Abierta: Identifiable { let id: String }
  private let lado: CGFloat = 104

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 10) {
        ForEach(Array(ids.enumerated()), id: \.element) { i, id in
          Button { abierta = Abierta(id: id) } label: { FotoDeHecho(id: id, lado: lado) }
            .accessibilityLabel("Foto \(i + 1) de \(ids.count)")
        }
        if let agregar { MasFotos(hay: ids.count, lado: lado, alElegir: agregar) }
      }
      .buttonStyle(.plain)
    }
    .scrollIndicators(.hidden)
    .scrollClipDisabled()
    .sheet(item: $abierta) { a in
      VerFoto(id: a.id, quitar: sePuedeQuitar(a.id) ? { quitar(a.id) } : nil)
    }
  }
}

/// El recuadro para sumar fotos. Desaparece al llegar al máximo.
private struct MasFotos: View {
  let hay: Int
  let lado: CGFloat
  let alElegir: ([Data]) -> Void

  var body: some View {
    if hay < FotoHecho.maximas {
      PedirFotos(maximo: FotoHecho.lado, cuantas: FotoHecho.maximas - hay, alElegir: alElegir) {
        VStack(spacing: 6) {
          Image(systemName: "camera.fill").font(.title3)
          Text(hay == 0 ? "Agregar fotos" : "Agregar").font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
        }
        .foregroundStyle(Color.acento)
        .frame(width: lado, height: lado)
        .background(Color.suave, in: .rect(cornerRadius: 14))
      }
    }
  }
}

/// Fotos de algo que todavía no se guarda. Tocar una la quita.
struct FotosNuevas: View {
  @Binding var jpgs: [Data]
  private let lado: CGFloat = 104

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 10) {
        ForEach(Array(jpgs.enumerated()), id: \.element) { i, jpg in
          Button { jpgs.remove(at: i) } label: {
            Image(uiImage: UIImage(data: jpg) ?? UIImage()).resizable().scaledToFill()
              .frame(width: lado, height: lado)
              .clipShape(.rect(cornerRadius: 14))
              .overlay(alignment: .topTrailing) {
                Image(systemName: "xmark.circle.fill").font(.title3)
                  .symbolRenderingMode(.palette).foregroundStyle(.white, Color.tinta).padding(6)
              }
          }
          .accessibilityLabel("Quitar foto \(i + 1) de \(jpgs.count)")
        }
        MasFotos(hay: jpgs.count, lado: lado) { nuevas in
          // La misma foto dos veces no aporta nada.
          jpgs += nuevas.filter { !jpgs.contains($0) }
        }
      }
      .buttonStyle(.plain)
    }
    .scrollIndicators(.hidden)
    .scrollClipDisabled()
  }
}

/// Las primeras fotos, para la lista del día. No se desplaza: ahí el gesto es de la fila.
struct MuestraFotos: View {
  let ids: [String]
  let verTodas: () -> Void
  @State private var abierta: Abierta?

  private struct Abierta: Identifiable { let id: String }
  private static let caben = 4

  var body: some View {
    let sobran = ids.count - Self.caben
    HStack(spacing: 8) {
      ForEach(Array(ids.prefix(Self.caben).enumerated()), id: \.element) { i, id in
        let resto = i == Self.caben - 1 && sobran > 0
        Button { if resto { verTodas() } else { abierta = Abierta(id: id) } } label: {
          FotoDeHecho(id: id, lado: 60)
            .overlay {
              if resto {
                Text("+\(sobran + 1)").font(.headline).foregroundStyle(.white)
                  .frame(maxWidth: .infinity, maxHeight: .infinity)
                  .background(.black.opacity(0.5), in: .rect(cornerRadius: 14))
              }
            }
        }
        .accessibilityLabel(resto ? "Ver las \(ids.count) fotos" : "Foto \(i + 1) de \(ids.count)")
      }
    }
    .buttonStyle(.borderless)
    .sheet(item: $abierta) { VerFoto(id: $0.id, quitar: nil) }
  }
}

private struct VerFoto: View {
  let id: String
  let quitar: (() -> Void)?
  @Environment(\.dismiss) private var cerrar
  @State private var confirmando = false

  var body: some View {
    NavigationStack {
      FotoDeHecho(id: id)
        .navigationTitle("Foto").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          if let quitar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Borrar foto", systemImage: "trash") { confirmando = true }
                .alert("¿Borrar la foto?", isPresented: $confirmando) {
                  Button("Cancelar", role: .cancel) {}
                  Button("Borrar", role: .destructive) {
                    quitar()
                    cerrar()
                  }
                } message: {
                  Text("No se puede recuperar.")
                }
            }
          }
          ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } }
        }
    }
    .presentationBackground(.white)
  }
}
