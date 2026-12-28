import Foundation

/// Las claves que necesita PulgaAvisos para leer una notificación sin abrir la
/// app. Es lo único que se comparte con esa extensión.
enum Claves {
  private static let archivo = FileManager.default
    .containerURL(forSecurityApplicationGroupIdentifier: "group.cl.urcalab.pulga")?
    .appending(path: "claves.json")

  static func leer() -> [String: String] {
    archivo.flatMap { try? Data(contentsOf: $0) }
      .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
  }

  /// Lo que venía cifrado en una notificación.
  static func abrir(_ datos: [AnyHashable: Any]) -> Registro? {
    guard let manada = datos["manada"] as? String, let id = datos["id"] as? String,
      let contenido = datos["contenido"] as? String, let clave = leer()[manada]
    else { return nil }
    return Cifrado(clave: clave, hogar: manada)?.abrir(contenido, id: id)
  }

  static func guardar(_ claves: [String: String]) {
    guard let archivo, claves != leer(), let datos = try? JSONEncoder().encode(claves) else { return }
    // Tiene que poder leerse con el teléfono bloqueado.
    try? datos.write(to: archivo, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}
