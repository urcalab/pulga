import CoreGraphics
import Foundation
import ImageIO

/// Qué parte de una foto se ve. La foto se guarda entera, para poder encuadrarla de nuevo.
struct Recorte: Equatable {
  /// Cuartos de vuelta hacia la derecha, antes de recortar.
  var giro = 0
  /// De 0 a 1.
  var zona = CGRect(x: 0, y: 0, width: 1, height: 1)

  var esEntera: Bool { self == Recorte() }
}

extension Recorte {
  /// El giro y la zona, en diezmilésimos: «0 2500 0 5000 10000».
  var texto: String {
    ([giro] + [zona.minX, zona.minY, zona.width, zona.height].map { Int(($0 * 10_000).rounded()) })
      .map(String.init).joined(separator: " ")
  }

  init?(_ texto: String?) {
    let n = (texto ?? "").split(separator: " ").compactMap { Int($0) }
    guard n.count == 5, (0...3).contains(n[0]), n[1] >= 0, n[2] >= 0, n[3] >= 100, n[4] >= 100,
      n[1] + n[3] <= 10_001, n[2] + n[4] <= 10_001
    else { return nil }
    let z = n.map { CGFloat($0) / 10_000 }
    self.init(giro: n[0], zona: CGRect(x: z[1], y: z[2], width: z[3], height: z[4]))
  }
}

// Va dentro de la misma imagen, como un comentario al principio del JPEG: así la acompaña a todas
// partes, y una versión que no lo conoce la muestra entera.
private let firma = "pulga "

private func comentario(_ jpg: Data) -> (texto: String, fin: Int)? {
  let b = [UInt8](jpg.prefix(80))
  guard b.count > 6, b[2] == 0xFF, b[3] == 0xFE else { return nil }
  let fin = 4 + Int(b[4]) << 8 + Int(b[5])
  guard fin > 6, fin <= b.count else { return nil }
  let texto = String(decoding: b[6..<fin], as: UTF8.self)
  return texto.hasPrefix(firma) ? (String(texto.dropFirst(firma.count)), fin) : nil
}

func recorteDe(_ jpg: Data) -> Recorte? { Recorte(comentario(jpg)?.texto) }

func conRecorte(_ jpg: Data, _ r: Recorte) -> Data {
  let resto = jpg.dropFirst(comentario(jpg)?.fin ?? 2)
  if r.esEntera { return [0xFF, 0xD8] + resto }
  let texto = Array((firma + r.texto).utf8)
  return [0xFF, 0xD8, 0xFF, 0xFE, 0, UInt8(texto.count + 2)] + texto + resto
}

/// Ancho dividido en alto de lo que se ve de un JPEG, sin abrirlo entero.
func proporcionDe(_ jpg: Data, _ r: Recorte? = nil) -> Double? {
  guard let f = CGImageSourceCreateWithData(jpg as CFData, nil),
    let p = CGImageSourceCopyPropertiesAtIndex(f, 0, nil) as? [CFString: Any],
    let ancho = p[kCGImagePropertyPixelWidth] as? Double, let alto = p[kCGImagePropertyPixelHeight] as? Double,
    ancho > 0, alto > 0
  else { return nil }
  let r = r ?? recorteDe(jpg) ?? Recorte()
  let entera = r.giro % 2 == 0 ? ancho / alto : alto / ancho
  return (entera * r.zona.width / r.zona.height * 100).rounded() / 100
}
