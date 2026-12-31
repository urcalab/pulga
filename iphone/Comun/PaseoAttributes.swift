import ActivityKit
import SwiftUI

/// Lo comparten la app, que empieza el paseo, y la extensión, que lo dibuja.
struct PaseoAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var inicio: Date
  }
  var nombre: String
}

/// Los colores salen de la ilustración. El fondo es siempre blanco, como el
/// logo, y el naranjo queda solo para lo que hay que mirar.
extension Color {
  static let tinta = Color(red: 18 / 255, green: 19 / 255, blue: 26 / 255)
  /// El del logo, oscurecido lo justo para que lo blanco se lea encima.
  static let naranjo = Color(red: 214 / 255, green: 118 / 255, blue: 24 / 255)
  /// Todavía más oscuro, para que se lea como texto sobre blanco.
  static let acento = Color(red: 184 / 255, green: 98 / 255, blue: 14 / 255)
  static let rojo = Color(red: 185 / 255, green: 50 / 255, blue: 50 / 255)
  static let gris = Color(red: 91 / 255, green: 90 / 255, blue: 99 / 255)
  static let suave = Color(red: 246 / 255, green: 245 / 255, blue: 243 / 255)
}
