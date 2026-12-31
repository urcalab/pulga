import PhotosUI
import SwiftUI

/// Dónde se va a ver la foto.
enum Marco {
  /// En un círculo: la mascota y las personas.
  case redondo
  case manada
  /// En una lista o sola: la forma la elige quien la sube.
  case libre
}

enum Forma: CaseIterable {
  case completa, cuadrada, horizontal, vertical

  var nombre: String {
    switch self {
    case .completa: "Completa"
    case .cuadrada: "Cuadrada"
    case .horizontal: "Horizontal"
    case .vertical: "Vertical"
    }
  }
  var icono: String {
    switch self {
    case .completa: "photo"
    case .cuadrada: "square"
    case .horizontal: "rectangle"
    case .vertical: "rectangle.portrait"
    }
  }
  /// Ancho dividido en alto. Nulo si es la de la foto.
  var proporcion: CGFloat? {
    switch self {
    case .completa: nil
    case .cuadrada: 1
    case .horizontal: 1.25
    case .vertical: 0.8
    }
  }
}

/// Lo más grande que cabe de una foto con esa proporción, al medio. De 0 a 1.
func zonaCentrada(foto: CGFloat, marco: CGFloat) -> CGRect {
  let ancho = min(1, marco / foto)
  let alto = min(1, foto / marco)
  return CGRect(x: (1 - ancho) / 2, y: (1 - alto) / 2, width: ancho, height: alto)
}

/// Alcanza para acercarla sin que se note, y no llena la memoria al elegir varias.
private let ladoDeTrabajo: CGFloat = 2048

func abrirFoto(_ datos: Data) -> UIImage? {
  let opciones =
    [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: ladoDeTrabajo,
    ] as CFDictionary
  return CGImageSourceCreateWithData(datos as CFData, nil)
    .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, opciones) }.map { UIImage(cgImage: $0) }
}

private func girada(_ foto: UIImage, _ cuartos: Int) -> UIImage {
  let hacia: [UIImage.Orientation] = [.up, .right, .down, .left]
  guard cuartos % 4 != 0, let cg = foto.cgImage else { return foto }
  return redibujar(UIImage(cgImage: cg, scale: 1, orientation: hacia[cuartos % 4]), maximo: ladoDeTrabajo)
}

/// Solo lo que quedó dentro del marco. Sin `r`, vale el encuadre que trae la imagen.
func abrirEncuadrada(_ jpg: Data, _ r: Recorte? = nil) -> UIImage? {
  guard let entera = UIImage(data: jpg), let r = r ?? recorteDe(jpg), !r.esEntera else { return UIImage(data: jpg) }
  let foto = girada(entera, r.giro)
  let (z, m) = (r.zona, foto.size)
  let trozo = CGRect(x: z.minX * m.width, y: z.minY * m.height, width: z.width * m.width, height: z.height * m.height)
  return foto.cgImage?.cropping(to: trozo.integral).map { UIImage(cgImage: $0) }
}

@Observable final class PorEncuadrar: Identifiable {
  var foto: UIImage
  var forma = Forma.completa
  /// Cambia con cada movimiento del dedo y no redibuja nada más.
  @ObservationIgnored var zona = CGRect(x: 0, y: 0, width: 1, height: 1)
  /// Los cuartos de vuelta que lleva `foto`.
  private var giro = 0

  /// Con `r`, parte como quedó la última vez.
  init(_ foto: UIImage, _ marco: Marco, _ r: Recorte? = nil) {
    self.foto = girada(foto, r?.giro ?? 0)
    giro = r?.giro ?? 0
    guard let r else {
      centrar(marco)
      return
    }
    let tenia = suya * r.zona.width / r.zona.height
    forma = Forma.allCases.first { abs(($0.proporcion ?? suya) - tenia) < 0.02 } ?? .completa
    // La de otro marco no calza: se parte de nuevo.
    if abs(proporcion(marco) - tenia) < 0.02 { zona = r.zona } else { centrar(marco) }
  }

  var recorte: Recorte { Recorte(giro: giro, zona: zona) }

  /// Ya girada y entera, con lo que se ve anotado.
  func jpg(maximo: CGFloat) -> Data {
    // Las del día van aparte y pueden pesar más: recortada, se guarda más grande para que no se vea borrosa.
    let aparte = maximo >= FotoHecho.lado
    var lado = aparte ? min(ladoDeTrabajo, maximo / max(zona.width, zona.height)) : maximo
    var jpg = achicar(foto, maximo: lado)
    // Dentro de un registro crece 16/9 al cifrarse, y uno de más de 1,5 MB no les llega a los demás.
    while !aparte, jpg.count > 800_000 {
      lado *= 0.8
      jpg = achicar(foto, maximo: lado)
    }
    return conRecorte(jpg, Recorte(zona: zona))
  }

  private var suya: CGFloat { foto.size.width / foto.size.height }

  func proporcion(_ marco: Marco) -> CGFloat {
    switch marco {
    case .redondo: 1
    case .manada: Portada.proporcion
    case .libre: forma.proporcion ?? suya
    }
  }
  func girar(_ marco: Marco) {
    foto = girada(foto, 1)
    giro = (giro + 1) % 4
    centrar(marco)
  }
  func centrar(_ marco: Marco) { zona = zonaCentrada(foto: suya, marco: proporcion(marco)) }
}

// MARK: Traer fotos

enum Origen: Identifiable {
  case camara, galeria
  /// Una que ya está puesta.
  case guardada
  var id: Self { self }
}

/// Sacarla, elegirla o tomar la que ya está, y encuadrarla. Todo en la misma pantalla.
struct TraerFotos: View {
  let origen: Origen
  let maximo: CGFloat
  var marco = Marco.libre
  var cuantas = 1
  var guardada: () -> Data? = { nil }
  let alElegir: ([Data]) -> Void

  @Environment(\.dismiss) private var cerrar
  @State private var fotos: [PorEncuadrar] = []
  @State private var abriendo = false
  @State private var fallo = false

  var body: some View {
    Group {
      if !fotos.isEmpty {
        Encuadrar(marco: marco, fotos: fotos, deCamara: origen == .camara, cancelar: { cerrar() }) {
          // La guardada no se vuelve a comprimir: solo cambia lo que se ve.
          if origen == .guardada, let jpg = guardada() {
            alElegir([conRecorte(jpg, fotos[0].recorte)])
          } else {
            alElegir(fotos.map { $0.jpg(maximo: maximo) })
          }
          cerrar()
        }
      } else if abriendo || origen == .guardada {
        ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
          .onAppear {
            guard origen == .guardada else { return }
            let jpg = guardada()
            fotos = jpg.flatMap(abrirFoto).map { [PorEncuadrar($0, marco, jpg.flatMap(recorteDe))] } ?? []
            fallo = fotos.isEmpty
          }
      } else if origen == .camara {
        Camara { foto in
          guard let foto else { return cerrar() }
          fotos = [PorEncuadrar(redibujar(foto, maximo: ladoDeTrabajo), marco)]
        }
        .ignoresSafeArea()
      } else {
        Galeria(cuantas: cuantas, alElegir: abrir).ignoresSafeArea()
      }
    }
    .background(.white)
    .alert("No se pudo abrir la foto", isPresented: $fallo) {
      Button("Entendido") { if fotos.isEmpty { cerrar() } }
    } message: {
      Text("Prueba con otra o sácala de nuevo.")
    }
  }

  private func abrir(_ elegidas: [NSItemProvider]) {
    guard !elegidas.isEmpty else { return cerrar() }
    abriendo = true
    Task {
      var listas: [PorEncuadrar] = []
      for e in elegidas {
        if let foto = await Self.leer(e) { listas.append(PorEncuadrar(foto, marco)) }
      }
      fotos = listas
      fallo = listas.count < elegidas.count
    }
  }

  private static func leer(_ e: NSItemProvider) async -> UIImage? {
    await withCheckedContinuation { c in
      _ = e.loadDataRepresentation(for: .image) { datos, _ in c.resume(returning: datos.flatMap(abrirFoto)) }
    }
  }
}

private struct Galeria: UIViewControllerRepresentable {
  let cuantas: Int
  /// Vacío si se arrepintió.
  let alElegir: ([NSItemProvider]) -> Void

  func makeCoordinator() -> Coordinador { Coordinador(alElegir) }

  func makeUIViewController(context: Context) -> PHPickerViewController {
    var c = PHPickerConfiguration()
    c.filter = .images
    c.selectionLimit = cuantas
    // Quedan en el orden en que se tocan: la primera es la que se ve más grande.
    c.selection = .ordered
    c.preferredAssetRepresentationMode = .current
    let galeria = PHPickerViewController(configuration: c)
    galeria.delegate = context.coordinator
    return galeria
  }
  func updateUIViewController(_ c: PHPickerViewController, context: Context) {}

  final class Coordinador: PHPickerViewControllerDelegate {
    let alElegir: ([NSItemProvider]) -> Void
    init(_ alElegir: @escaping ([NSItemProvider]) -> Void) { self.alElegir = alElegir }

    func picker(_ picker: PHPickerViewController, didFinishPicking elegidas: [PHPickerResult]) {
      alElegir(elegidas.map(\.itemProvider))
    }
  }
}

private struct Camara: UIViewControllerRepresentable {
  /// Nulo si se arrepintió.
  let alSacar: (UIImage?) -> Void

  func makeCoordinator() -> Coordinador { Coordinador(alSacar) }

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let c = UIImagePickerController()
    c.sourceType = .camera
    c.delegate = context.coordinator
    return c
  }
  func updateUIViewController(_ c: UIImagePickerController, context: Context) {}

  final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let alSacar: (UIImage?) -> Void
    init(_ alSacar: @escaping (UIImage?) -> Void) { self.alSacar = alSacar }

    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) { alSacar(info[.originalImage] as? UIImage) }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { alSacar(nil) }
  }
}

// MARK: Encuadrar

/// Se mueve con un dedo y se acerca con dos. Lo que queda dentro del marco es lo que se guarda.
private struct Encuadrar: View {
  let marco: Marco
  let fotos: [PorEncuadrar]
  let deCamara: Bool
  let cancelar: () -> Void
  let listo: () -> Void

  @State private var actual = 0
  @State private var descartando = false

  var body: some View {
    let f = fotos[actual]
    NavigationStack {
      VStack(spacing: 16) {
        Mesa(foto: f.foto, proporcion: f.proporcion(marco), redonda: marco == .redondo, suya: f)
          .id(f.id)
        Text("Muévela con un dedo y acércala con dos.").font(.subheadline).foregroundStyle(Color.gris)
          .multilineTextAlignment(.center).padding(.horizontal, 20)
        HStack(alignment: .bottom, spacing: 0) {
          opcion("Girar", "rotate.right", elegida: false) { f.girar(marco) }
          if marco == .libre {
            ForEach(Forma.allCases, id: \.self) { forma in
              opcion(forma.nombre, forma.icono, elegida: f.forma == forma) {
                f.forma = forma
                f.centrar(marco)
              }
            }
          }
        }
        .padding(.horizontal, 12)
        if fotos.count > 1 { tira }
      }
      .padding(.bottom, 12)
      // Más grande no caben las cinco opciones, y le quitan el espacio a la foto.
      .dynamicTypeSize(...DynamicTypeSize.xxLarge)
      .navigationTitle(fotos.count > 1 ? "\(actual + 1) de \(fotos.count)" : "Encuadrar")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancelar") { if deCamara { descartando = true } else { cancelar() } }
            // La de la galería sigue ahí; esta no está en ninguna otra parte.
            .alert("¿Descartar la foto?", isPresented: $descartando) {
              Button("Seguir", role: .cancel) {}
              Button("Descartar", role: .destructive, action: cancelar)
            } message: {
              Text("No quedará guardada en el teléfono.")
            }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(fotos.count > 1 ? "Agregar \(fotos.count)" : "Listo", action: listo).fontWeight(.semibold)
        }
      }
    }
  }

  private func opcion(_ nombre: String, _ icono: String, elegida: Bool, tocar: @escaping () -> Void) -> some View {
    Button(action: tocar) {
      VStack(spacing: 6) {
        Image(systemName: icono).font(.title3).frame(height: 26)
        Text(nombre).font(.caption.weight(elegida ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.6)
      }
      .foregroundStyle(elegida ? Color.acento : Color.tinta)
      .frame(maxWidth: .infinity, minHeight: 52).contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(elegida ? .isSelected : [])
  }

  private var tira: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        ForEach(Array(fotos.enumerated()), id: \.element.id) { i, f in
          Button { actual = i } label: {
            Image(uiImage: f.foto).resizable().scaledToFill().frame(width: 56, height: 56)
              .clipShape(.rect(cornerRadius: 10))
              .overlay {
                if i == actual { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.naranjo, lineWidth: 3) }
              }
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Foto \(i + 1) de \(fotos.count)")
          .accessibilityAddTraits(i == actual ? .isSelected : [])
        }
      }
      .padding(.horizontal, 20)
    }
    .scrollIndicators(.hidden).fixedSize(horizontal: false, vertical: true)
  }
}

private struct Mesa: UIViewRepresentable {
  let foto: UIImage
  let proporcion: CGFloat
  let redonda: Bool
  let suya: PorEncuadrar

  func makeUIView(context: Context) -> Vista { Vista(suya, redonda: redonda) }
  func updateUIView(_ v: Vista, context: Context) { v.poner(foto, proporcion) }

  final class Vista: UIView, UIScrollViewDelegate {
    private let suya: PorEncuadrar
    private let redonda: Bool
    private var proporcion: CGFloat = 1
    private let lupa = UIScrollView()
    private let imagen = UIImageView()
    private let velo = CAShapeLayer()
    private let borde = CAShapeLayer()
    private let tercios = CAShapeLayer()
    /// Mientras se acomoda sola, lo que se mueve no lo movió nadie.
    private var acomodando = false
    private var medida = CGSize.zero

    init(_ suya: PorEncuadrar, redonda: Bool) {
      self.suya = suya
      self.redonda = redonda
      super.init(frame: .zero)
      clipsToBounds = true
      lupa.delegate = self
      lupa.clipsToBounds = false
      lupa.maximumZoomScale = 5
      lupa.alwaysBounceVertical = true
      lupa.alwaysBounceHorizontal = true
      lupa.showsVerticalScrollIndicator = false
      lupa.showsHorizontalScrollIndicator = false
      lupa.contentInsetAdjustmentBehavior = .never
      lupa.addSubview(imagen)
      addSubview(lupa)
      velo.fillRule = .evenOdd
      velo.fillColor = UIColor.white.withAlphaComponent(0.75).cgColor
      borde.fillColor = nil
      borde.strokeColor = UIColor(Color.tinta).cgColor
      borde.lineWidth = 1.5
      tercios.strokeColor = UIColor.white.withAlphaComponent(0.8).cgColor
      tercios.lineWidth = 1
      tercios.opacity = 0
      [velo, tercios, borde].forEach(layer.addSublayer)
      let doble = UITapGestureRecognizer(target: self, action: #selector(tocada))
      doble.numberOfTapsRequired = 2
      lupa.addGestureRecognizer(doble)
      isAccessibilityElement = true
      accessibilityLabel = "Foto"
      accessibilityTraits = [.image, .adjustable]
    }
    required init?(coder: NSCoder) { nil }

    func poner(_ foto: UIImage, _ proporcion: CGFloat) {
      guard imagen.image !== foto || self.proporcion != proporcion else { return }
      imagen.image = foto
      self.proporcion = proporcion
      medida = .zero
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard medida != bounds.size, let foto = imagen.image, bounds.width > 40, bounds.height > 40 else { return }
      medida = bounds.size
      acomodando = true
      let caja = bounds.insetBy(dx: 20, dy: 16)
      let ancho = min(caja.width, caja.height * proporcion)
      let tamano = CGSize(width: ancho, height: ancho / proporcion)
      let marco = CGRect(
        x: caja.midX - tamano.width / 2, y: caja.midY - tamano.height / 2, width: tamano.width, height: tamano.height)
      lupa.zoomScale = 1
      lupa.frame = marco
      let e = max(marco.width / foto.size.width, marco.height / foto.size.height)
      imagen.frame = CGRect(x: 0, y: 0, width: foto.size.width * e, height: foto.size.height * e)
      lupa.contentSize = imagen.frame.size
      let z = suya.zona
      lupa.zoomScale = marco.width / (z.width * imagen.frame.width)
      lupa.contentOffset = CGPoint(x: z.minX * imagen.frame.width, y: z.minY * imagen.frame.height)
      acomodando = false
      dibujar(marco)
    }

    private func dibujar(_ marco: CGRect) {
      let forma = redonda ? UIBezierPath(ovalIn: marco) : UIBezierPath(rect: marco)
      borde.path = forma.cgPath
      let afuera = UIBezierPath(rect: bounds)
      afuera.append(forma)
      velo.path = afuera.cgPath
      let lineas = UIBezierPath()
      for t: CGFloat in [1.0 / 3, 2.0 / 3] {
        lineas.move(to: CGPoint(x: marco.minX + marco.width * t, y: marco.minY))
        lineas.addLine(to: CGPoint(x: marco.minX + marco.width * t, y: marco.maxY))
        lineas.move(to: CGPoint(x: marco.minX, y: marco.minY + marco.height * t))
        lineas.addLine(to: CGPoint(x: marco.maxX, y: marco.minY + marco.height * t))
      }
      tercios.path = lineas.cgPath
    }

    /// También se puede tomar la foto por fuera del marco.
    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? {
      super.hitTest(p, with: e) == nil ? nil : lupa
    }

    private func anotar() {
      let total = imagen.frame.size
      guard !acomodando, total.width > 0 else { return }
      let (w, h) = (min(1, lupa.bounds.width / total.width), min(1, lupa.bounds.height / total.height))
      // Al soltarla vuelve al borde: lo que quedó pasado no cuenta.
      suya.zona = CGRect(
        x: min(max(0, lupa.contentOffset.x / total.width), 1 - w),
        y: min(max(0, lupa.contentOffset.y / total.height), 1 - h), width: w, height: h)
    }

    func viewForZooming(in s: UIScrollView) -> UIView? { imagen }
    func scrollViewDidScroll(_ s: UIScrollView) { anotar() }
    func scrollViewDidZoom(_ s: UIScrollView) { anotar() }
    func scrollViewWillBeginDragging(_ s: UIScrollView) { tercios.opacity = redonda ? 0 : 1 }
    func scrollViewWillBeginZooming(_ s: UIScrollView, with v: UIView?) { tercios.opacity = redonda ? 0 : 1 }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate: Bool) { tercios.opacity = 0 }
    func scrollViewDidEndZooming(_ s: UIScrollView, with v: UIView?, atScale: CGFloat) { tercios.opacity = 0 }

    @objc private func tocada(_ g: UITapGestureRecognizer) {
      if lupa.zoomScale > 1.01 { return lupa.setZoomScale(1, animated: true) }
      let p = g.location(in: imagen)
      let lado = CGSize(width: lupa.bounds.width / 2, height: lupa.bounds.height / 2)
      lupa.zoom(
        to: CGRect(origin: CGPoint(x: p.x - lado.width / 2, y: p.y - lado.height / 2), size: lado), animated: true)
    }

    override func accessibilityIncrement() { lupa.setZoomScale(min(5, lupa.zoomScale * 1.25), animated: false) }
    override func accessibilityDecrement() { lupa.setZoomScale(max(1, lupa.zoomScale / 1.25), animated: false) }
  }
}
