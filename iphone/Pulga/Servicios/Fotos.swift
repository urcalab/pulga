import SwiftUI

/// Se achican porque las fotos se sincronizan completas. Al dibujarlas de nuevo pierden
/// lo que trae el original, como el lugar donde se sacaron.
func achicar(_ imagen: UIImage, maximo: CGFloat) -> Data {
  redibujar(imagen, maximo: maximo).jpegData(compressionQuality: 0.72) ?? Data()
}

func redibujar(_ imagen: UIImage, maximo: CGFloat) -> UIImage {
  let escala = min(1, maximo / max(imagen.size.width, imagen.size.height))
  let caja = CGRect(
    x: 0, y: 0, width: (imagen.size.width * escala).rounded(), height: (imagen.size.height * escala).rounded())
  let formato = UIGraphicsImageRendererFormat()
  formato.scale = 1
  formato.opaque = true
  formato.preferredRange = .standard
  return UIGraphicsImageRenderer(size: caja.size, format: formato).image { c in
    // Una con transparencia no queda con el fondo negro.
    UIColor.white.setFill()
    c.fill(caja)
    imagen.draw(in: caja)
  }
}

func imagen(_ base64: String?) -> UIImage? {
  base64.flatMap { Data(base64Encoded: $0) }.flatMap { abrirEncuadrada($0) }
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
  var marco = Marco.libre
  /// Cuántas se pueden elegir de una vez.
  var cuantas = 1
  var conVideo = false
  /// La que ya está puesta, si hay.
  var actual: (() -> Data?)?
  var quitar: (() -> Void)?
  let alElegir: ([Captura]) -> Void
  @ViewBuilder let etiqueta: Etiqueta

  @State private var preguntando = false
  @State private var origen: Origen?

  var body: some View {
    Button { preguntando = true } label: { etiqueta }
      .confirmationDialog("Foto", isPresented: $preguntando) {
        if actual != nil { Button("Encuadrar") { origen = .guardada } }
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
          Button(conVideo ? "Sacar foto o video" : "Sacar foto") { origen = .camara }
        }
        Button("Elegir de la galería") { origen = .galeria }
        if let quitar { Button("Quitar foto", role: .destructive, action: quitar) }
      }
      .fullScreenCover(item: $origen) {
        TraerFotos(
          origen: $0, maximo: maximo, marco: marco, cuantas: cuantas, conVideo: conVideo,
          guardada: actual ?? { nil }, alElegir: alElegir)
      }
  }
}

/// Una sola foto, guardada dentro del registro.
struct ElegirFoto<Etiqueta: View>: View {
  let maximo: CGFloat
  var marco = Marco.libre
  @Binding var jpg: String?
  @ViewBuilder let etiqueta: Etiqueta

  var body: some View {
    PedirFotos(
      maximo: maximo, marco: marco, actual: jpg == nil ? nil : { jpg.flatMap { Data(base64Encoded: $0) } },
      quitar: jpg == nil ? nil : { jpg = nil },
      alElegir: { jpg = $0.first?.jpg.base64EncodedString() }) { etiqueta }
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
  /// Con qué encuadre quedó `foto`.
  @State private var puesta: NSString?
  @State private var buscando = true

  /// Para que al volver a pasar por la lista no parpadeen.
  private static let vistas: NSCache<NSString, UIImage> = {
    let c = NSCache<NSString, UIImage>()
    c.totalCostLimit = 80_000_000
    return c
  }()
  private var recorte: Recorte? { pulga.hogar?[id].map(FotoHecho.init(r:))?.recorte }
  private var clave: NSString { "\(id) \(lado ?? 0) \(recorte?.texto ?? "")" as NSString }

  var body: some View {
    contenido
      // También cuando vuelve la señal o el otro teléfono termina de subirla.
      .task(id: "\(clave) \(pulga.vuelta)") {
        let (clave, recorte) = (clave, recorte)
        guard foto == nil || puesta != clave else { return }
        defer { puesta = clave }
        if let ya = Self.vistas.object(forKey: clave) { return foto = ya }
        let completa = await pulga.foto(id).flatMap { abrirEncuadrada($0, recorte) }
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
      Ampliable(foto: foto, nombre: nombre, alAgrandar: alAgrandar).id(ObjectIdentifier(foto))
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
  var agregar: (([Captura]) -> Void)?
  var sePuedeQuitar: (String) -> Bool = { _ in true }
  let quitar: (String) -> Void
  @Environment(Pulga.self) private var pulga
  @State private var abierta: Abierta?

  private let lado: CGFloat = 104

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 10) {
        ForEach(Array(ids.enumerated()), id: \.element) { i, id in
          Button { abierta = Abierta(id: id) } label: {
            FotoDeHecho(id: id, lado: lado).overlay { if pulga.esVideo(id) { IconoVideo(lado: 38) } }
          }
          .accessibilityLabel(pulga.nombreDeFoto(i, de: ids))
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

extension Pulga {
  /// «Video 2 de 3».
  fileprivate func nombreDeFoto(_ i: Int, de ids: [String]) -> String {
    "\(esVideo(ids[i]) ? "Video" : "Foto") \(i + 1) de \(ids.count)"
  }
}

/// El recuadro para sumar fotos y videos. Desaparece al llegar al máximo.
private struct MasFotos: View {
  let hay: Int
  let lado: CGFloat
  let alElegir: ([Captura]) -> Void

  var body: some View {
    if hay < FotoHecho.maximas {
      PedirFotos(maximo: FotoHecho.lado, cuantas: FotoHecho.maximas - hay, conVideo: true, alElegir: alElegir) {
        VStack(spacing: 6) {
          Image(systemName: "camera.fill").font(.title3)
          Text(hay == 0 ? "Fotos o videos" : "Agregar").font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
        }
        // El cuadro mide siempre lo mismo.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .foregroundStyle(Color.acento)
        .frame(width: lado, height: lado)
        .background(Color.suave, in: .rect(cornerRadius: 14))
      }
    }
  }
}

/// Fotos de algo que todavía no se guarda. Tocar una la quita.
struct FotosNuevas: View {
  @Binding var nuevas: [Captura]
  private let lado: CGFloat = 104

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 10) {
        ForEach(Array(nuevas.enumerated()), id: \.element.jpg) { i, nueva in
          Button { nuevas.remove(at: i) } label: {
            Image(uiImage: abrirEncuadrada(nueva.jpg) ?? UIImage()).resizable().scaledToFill()
              .frame(width: lado, height: lado)
              .clipShape(.rect(cornerRadius: 14))
              .overlay { if nueva.video != nil { IconoVideo(lado: 38) } }
              .overlay(alignment: .topTrailing) {
                Image(systemName: "xmark.circle.fill").font(.title3)
                  .symbolRenderingMode(.palette).foregroundStyle(.white, Color.tinta).padding(6)
              }
          }
          .accessibilityLabel("Quitar \(nueva.video == nil ? "foto" : "video") \(i + 1) de \(nuevas.count)")
        }
        MasFotos(hay: nuevas.count, lado: lado) { otras in
          // La misma dos veces no aporta nada.
          nuevas += otras.filter { o in !nuevas.contains { $0.jpg == o.jpg } }
        }
      }
      .buttonStyle(.plain)
    }
    .scrollIndicators(.hidden)
    .scrollClipDisabled()
  }
}

/// Las primeras fotos, a todo el ancho de la lista: una sola con su forma, dos lado a lado, o una y
/// dos más al costado. No se desplaza: ahí el gesto es de la fila.
struct MuestraFotos: View {
  let ids: [String]
  @Environment(Pulga.self) private var pulga
  @State private var abierta: Abierta?

  /// Una muy larga ocuparía toda la pantalla, o casi nada.
  private var suya: CGFloat {
    let p = pulga.hogar?[ids[0]].map(FotoHecho.init(r:))?.proporcion ?? 1.25
    return min(max(p, 0.75), 1.9)
  }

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
    .aspectRatio(ids.count == 1 ? suya : 1.5, contentMode: .fit)
    .buttonStyle(.borderless)
    .sheet(item: $abierta) { VerFotos(ids: ids, actual: $0.id) }
  }

  private func foto(_ i: Int, sobran: Int = 0) -> some View {
    Button { abierta = Abierta(id: ids[i]) } label: {
      FotoDeHecho(id: ids[i], lado: 400, llena: true)
        .overlay { if pulga.esVideo(ids[i]), sobran < 1 { IconoVideo() } }
        .overlay {
          if sobran > 0 {
            Text("+\(sobran)").font(.title.weight(.heavy)).foregroundStyle(.white)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .background(.black.opacity(0.5), in: .rect(cornerRadius: 14))
          }
        }
    }
    .accessibilityLabel(sobran > 0 ? "Ver las \(ids.count)" : pulga.nombreDeFoto(i, de: ids))
  }
}

/// Una foto completa; hacia los lados están las demás.
private struct VerFotos: View {
  let ids: [String]
  @State var actual: String
  var sePuedeQuitar: (String) -> Bool = { _ in false }
  var quitar: (String) -> Void = { _ in }
  @Environment(\.dismiss) private var cerrar
  @Environment(Pulga.self) private var pulga
  @State private var confirmando = false
  /// La que se está encuadrando, con el encuadre que tiene ahora.
  @State private var porEncuadrar: Data?

  private var esVideo: Bool { pulga.esVideo(actual) }
  private var puedeEncuadrar: Bool {
    !esVideo && pulga.hogar?[actual].map { pulga.puedeBorrar(FotoHecho(r: $0)) } ?? false
  }

  private func encuadrar() async {
    guard let jpg = await pulga.foto(actual) else { return }
    let r = pulga.hogar?[actual].map(FotoHecho.init(r:))?.recorte
    porEncuadrar = r.map { conRecorte(jpg, $0) } ?? jpg
  }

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
        .navigationTitle(ids.count > 1 ? "\((numero ?? 0) + 1) de \(ids.count)" : esVideo ? "Video" : "Foto")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          if sePuedeQuitar(actual) {
            ToolbarItem(placement: .cancellationAction) {
              Button(esVideo ? "Borrar video" : "Borrar foto", systemImage: "trash") { confirmando = true }
                .alert(esVideo ? "¿Borrar el video?" : "¿Borrar la foto?", isPresented: $confirmando) {
                  Button("Cancelar", role: .cancel) {}
                  Button("Borrar", role: .destructive, action: borrar)
                } message: {
                  Text("No se puede recuperar.")
                }
            }
          }
          if puedeEncuadrar {
            ToolbarItem(placement: .topBarLeading) {
              Button("Encuadrar", systemImage: "crop") { Task { await encuadrar() } }
            }
          }
          ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } }
        }
    }
    .presentationBackground(.white)
    .fullScreenCover(isPresented: Binding { porEncuadrar != nil } set: { if !$0 { porEncuadrar = nil } }) {
      TraerFotos(origen: .guardada, maximo: FotoHecho.lado, guardada: { porEncuadrar }) {
        pulga.encuadrar(actual, $0[0].jpg)
      }
    }
  }
}

/// Las fotos, una al lado de la otra. Con el TabView de iOS, después de agrandar una quedaba
/// detenido entre dos.
private struct PasaFotos: View {
  let ids: [String]
  @Binding var actual: String
  let cerrar: () -> Void
  @Environment(Pulga.self) private var pulga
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
            Group {
              let nombre = pulga.nombreDeFoto(n, de: ids)
              if pulga.esVideo(id) {
                VideoDeHecho(id: id, nombre: nombre, aLaVista: n == i)
              } else {
                FotoDeHecho(id: id, nombre: nombre, alAgrandar: { if n == i { agrandada = $0 } })
              }
            }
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
