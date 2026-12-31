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

/// Las que se repiten en la lista: la de la mascota y las de las personas.
@MainActor func retrato(_ base64: String?) -> UIImage? {
  guard let clave = base64 as NSString? else { return nil }
  if let ya = retratos.object(forKey: clave) { return ya }
  let foto = imagen(base64)?.preparingForDisplay()
  if let foto { retratos.setObject(foto, forKey: clave) }
  return foto
}
@MainActor private let retratos: NSCache<NSString, UIImage> = {
  let c = NSCache<NSString, UIImage>()
  c.countLimit = 20
  return c
}()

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
  /// Con lado, recortada y no más grande que eso; sin él, completa.
  var lado: CGFloat?
  /// Recortada, ocupa todo el espacio que le den en vez de un cuadrado.
  var llena = false
  var nombre = "Foto guardada"
  var alAgrandar: (Bool) -> Void = { _ in }
  @Environment(Pulga.self) private var pulga
  @Environment(\.displayScale) private var densidad
  @State private var foto: UIImage?
  @State private var buscando = true

  /// Para que al volver a pasar por la lista no parpadeen.
  private static let vistas: NSCache<NSString, UIImage> = {
    let c = NSCache<NSString, UIImage>()
    c.totalCostLimit = 80_000_000
    return c
  }()
  private var clave: NSString { "\(id) \(lado ?? 0)" as NSString }

  var body: some View {
    contenido
      // También cuando vuelve la señal o el otro teléfono termina de subirla.
      .task(id: "\(id) \(pulga.vuelta)") {
        guard foto == nil else { return }
        if let ya = Self.vistas.object(forKey: clave) { return foto = ya }
        let completa = await pulga.foto(id).flatMap(UIImage.init(data:))
        if let completa, let lado {
          let medida = lado * densidad * completa.size.width / min(completa.size.width, completa.size.height)
          let alto = medida * completa.size.height / completa.size.width
          foto = await completa.byPreparingThumbnail(ofSize: CGSize(width: medida, height: alto))
          if let foto { Self.vistas.setObject(foto, forKey: clave, cost: Int(medida * alto) * 4) }
        } else {
          foto = completa
        }
        buscando = false
      }
  }

  @ViewBuilder private var contenido: some View {
    if let lado {
      Color.suave
        .overlay {
          if let foto = foto ?? Self.vistas.object(forKey: clave) {
            Image(uiImage: foto).resizable().scaledToFill()
          } else {
            espera
          }
        }
        .frame(width: llena ? nil : lado, height: llena ? nil : lado)
        .clipShape(.rect(cornerRadius: 14))
        .contentShape(.rect)
    } else if let foto {
      Ampliable(foto: foto, nombre: nombre, alAgrandar: alAgrandar)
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
struct Ampliable: UIViewRepresentable {
  let foto: UIImage
  var nombre = "Foto guardada"
  var alAgrandar: (Bool) -> Void = { _ in }

  func makeUIView(context: Context) -> Lupa { Lupa(foto) }
  func updateUIView(_ v: Lupa, context: Context) {
    v.vista.accessibilityLabel = nombre
    v.alAgrandar = alAgrandar
  }

  final class Lupa: UIScrollView, UIScrollViewDelegate {
    let vista: UIImageView
    var alAgrandar: (Bool) -> Void = { _ in }
    private var medida = CGSize.zero

    init(_ foto: UIImage) {
      vista = UIImageView(image: foto)
      super.init(frame: .zero)
      delegate = self
      maximumZoomScale = 6
      isScrollEnabled = false
      contentInsetAdjustmentBehavior = .never
      showsHorizontalScrollIndicator = false
      showsVerticalScrollIndicator = false
      vista.isAccessibilityElement = true
      vista.accessibilityTraits = .image
      addSubview(vista)
      let doble = UITapGestureRecognizer(target: self, action: #selector(tocada))
      doble.numberOfTapsRequired = 2
      addGestureRecognizer(doble)
    }
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard medida != bounds.size, let foto = vista.image else { return }
      medida = bounds.size
      zoomScale = 1
      let e = min(medida.width / foto.size.width, medida.height / foto.size.height)
      vista.frame = CGRect(x: 0, y: 0, width: foto.size.width * e, height: foto.size.height * e)
      contentSize = vista.frame.size
      centrar()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { vista }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centrar() }

    private func centrar() {
      let x = max(0, (bounds.width - vista.frame.width) / 2)
      let y = max(0, (bounds.height - vista.frame.height) / 2)
      contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
      // Sin agrandar, el gesto de lado es para pasar a la otra foto.
      if isScrollEnabled != (zoomScale > 1) {
        isScrollEnabled.toggle()
        alAgrandar(isScrollEnabled)
      }
    }

    @objc private func tocada(_ g: UITapGestureRecognizer) {
      if zoomScale > 1 { return setZoomScale(1, animated: true) }
      let p = g.location(in: vista)
      let lado = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
      zoom(
        to: CGRect(
          x: p.x - lado.width / 2, y: p.y - lado.height / 2, width: lado.width, height: lado.height),
        animated: true)
    }
  }
}

/// La foto que se abre. Las demás se ven pasándola hacia el lado.
private struct Abierta: Identifiable { let id: String }

/// Las fotos de algo que se hizo, con el botón para sumar otras al final.
struct TiraFotos: View {
  let ids: [String]
  var agregar: (([Data]) -> Void)?
  var sePuedeQuitar: (String) -> Bool = { _ in true }
  let quitar: (String) -> Void
  @State private var abierta: Abierta?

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
    .sheet(item: $abierta) { VerFotos(ids: ids, actual: $0.id, sePuedeQuitar: sePuedeQuitar, quitar: quitar) }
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

/// Las primeras fotos, a todo el ancho de la lista: una sola, dos lado a lado, o una y dos más
/// al costado. No se desplaza: ahí el gesto es de la fila.
struct MuestraFotos: View {
  let ids: [String]
  @State private var abierta: Abierta?

  var body: some View {
    HStack(spacing: 6) {
      foto(0)
      if ids.count == 2 { foto(1) }
      if ids.count > 2 {
        VStack(spacing: 6) {
          foto(1)
          foto(2, sobran: ids.count - 3)
        }
      }
    }
    .aspectRatio(ids.count == 1 ? 1.25 : 1.5, contentMode: .fit)
    .buttonStyle(.borderless)
    .sheet(item: $abierta) { VerFotos(ids: ids, actual: $0.id) }
  }

  private func foto(_ i: Int, sobran: Int = 0) -> some View {
    Button { abierta = Abierta(id: ids[i]) } label: {
      FotoDeHecho(id: ids[i], lado: 400, llena: true)
        .overlay {
          if sobran > 0 {
            Text("+\(sobran)").font(.title.weight(.heavy)).foregroundStyle(.white)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .background(.black.opacity(0.5), in: .rect(cornerRadius: 14))
          }
        }
    }
    .accessibilityLabel(sobran > 0 ? "Ver las \(ids.count) fotos" : "Foto \(i + 1) de \(ids.count)")
  }
}

/// Una foto completa; hacia los lados están las demás.
private struct VerFotos: View {
  let ids: [String]
  @State var actual: String
  var sePuedeQuitar: (String) -> Bool = { _ in false }
  var quitar: (String) -> Void = { _ in }
  @Environment(\.dismiss) private var cerrar
  @State private var confirmando = false

  private var numero: Int? { ids.firstIndex(of: actual) }

  private func borrar() {
    let i = numero ?? 0
    let borrada = actual
    // Queda a la vista la que sigue, o la anterior si era la última.
    if ids.count > 1 { actual = ids[i + 1 < ids.count ? i + 1 : i - 1] } else { cerrar() }
    quitar(borrada)
  }

  var body: some View {
    NavigationStack {
      PasaFotos(ids: ids, actual: $actual, cerrar: { cerrar() })
        .navigationTitle(ids.count > 1 ? "\((numero ?? 0) + 1) de \(ids.count)" : "Foto")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          if sePuedeQuitar(actual) {
            ToolbarItem(placement: .cancellationAction) {
              Button("Borrar foto", systemImage: "trash") { confirmando = true }
                .alert("¿Borrar la foto?", isPresented: $confirmando) {
                  Button("Cancelar", role: .cancel) {}
                  Button("Borrar", role: .destructive, action: borrar)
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

/// Las fotos, una al lado de la otra. Con el TabView de iOS, después de agrandar una quedaba
/// detenido entre dos.
private struct PasaFotos: View {
  let ids: [String]
  @Binding var actual: String
  let cerrar: () -> Void
  @State private var agrandada = false
  @GestureState(resetTransaction: Transaction(animation: .snappy)) private var corrida: CGFloat = 0

  private func vecina(_ lado: Int) -> String? {
    guard let i = ids.firstIndex(of: actual), ids.indices.contains(i + lado) else { return nil }
    return ids[i + lado]
  }

  private func pasar(_ lado: Int) {
    if let otra = vecina(lado) { withAnimation(.snappy) { actual = otra } }
  }

  /// Cuánto va de lado. Cero si el gesto es más bien hacia abajo.
  private func deLado(_ g: DragGesture.Value) -> CGFloat {
    agrandada || abs(g.translation.width) < abs(g.translation.height) ? 0 : g.translation.width
  }

  var body: some View {
    let i = ids.firstIndex(of: actual) ?? 0
    GeometryReader { caja in
      ZStack {
        ForEach(Array(ids.enumerated()), id: \.element) { n, id in
          // Las de al lado, para que ya estén cuando asoman.
          if abs(n - i) <= 1 {
            FotoDeHecho(
              id: id, nombre: "Foto \(n + 1) de \(ids.count)",
              alAgrandar: { if n == i { agrandada = $0 } }
            )
            .frame(width: caja.size.width, height: caja.size.height)
            .offset(x: CGFloat(n - i) * caja.size.width + corrida)
            .accessibilityHidden(n != i)
          }
        }
      }
      .contentShape(.rect)
      .simultaneousGesture(
        DragGesture()
          .updating($corrida) { g, c, _ in
            let x = deLado(g)
            // En la última apenas se mueve, para que se note que no hay más.
            c = vecina(x < 0 ? 1 : -1) == nil ? x / 4 : x
          }
          .onEnded { g in
            let x = deLado(g)
            if abs(x) > 60 {
              pasar(x < 0 ? 1 : -1)
            } else if x == 0, !agrandada, g.translation.height > 100 {
              // Este gesto le quita a la hoja el suyo de cerrarse hacia abajo.
              cerrar()
            }
          }
      )
      .accessibilityScrollAction { if $0 == .trailing { pasar(1) } else if $0 == .leading { pasar(-1) } }
    }
    .clipped()
    .onChange(of: actual) { agrandada = false }
  }
}
