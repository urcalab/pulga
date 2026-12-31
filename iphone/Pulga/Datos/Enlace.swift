import CryptoKit
import Foundation

/// Lo que este teléfono necesita para sincronizar un hogar. Se crea al invitar a
/// alguien: antes de eso nada sale del teléfono.
struct Enlace: Equatable {
  /// Identifica a este teléfono ante el servidor, que solo guarda su huella.
  var token = Secreto.nuevo()
  /// Cifra los datos. El servidor nunca la recibe.
  var clave = Secreto.nuevo()
  var creada = false
  /// Hasta dónde se ha recibido.
  var hasta = 0
  /// Personas borradas a las que falta cortarles el acceso.
  var porSacar: [String] = []
  /// Persona → rol nuevo que falta contarle al servidor.
  var porRol: [String: String] = [:]
  /// Fotos borradas que falta borrar del servidor.
  var fotosPorBorrar: [String] = []
  /// Alguien sacó a este teléfono de la manada.
  var fuera = false
  /// A dónde el servidor sabe que tiene que mandarle notificaciones.
  var push: String?
  /// Las personas que ya entraron con su teléfono.
  var dentro: [String] = []

  /// Sube al agregar un tipo de registro que un cuidador puede escribir.
  private static let version = 3

  init() {}

  init(token: String, clave: String) {
    self.token = token
    self.clave = clave
    creada = true
  }

  init?(json: Any?) {
    guard let j = json as? [String: Any], let token = j["token"] as? String,
      let clave = j["clave"] as? String
    else { return nil }
    self.token = token
    self.clave = clave
    creada = j["creada"] as? Bool ?? true
    // Las versiones anteriores no entendían las fotos de lo que se hace ni las de las personas, y
    // dejaron pasar las que subió un cuidador: se vuelve a recibir todo una vez.
    hasta = j["version"] as? Int == Self.version ? j["hasta"] as? Int ?? 0 : 0
    fotosPorBorrar = j["fotosPorBorrar"] as? [String] ?? []
    porSacar = j["porSacar"] as? [String] ?? []
    porRol = j["porRol"] as? [String: String] ?? [:]
    fuera = j["fuera"] as? Bool ?? false
    push = j["push"] as? String
    dentro = j["dentro"] as? [String] ?? []
  }

  var json: [String: Any] {
    var j: [String: Any] = [
      "version": Self.version, "token": token, "clave": clave, "creada": creada, "hasta": hasta,
      "porSacar": porSacar, "porRol": porRol, "fotosPorBorrar": fotosPorBorrar, "fuera": fuera,
      "dentro": dentro,
    ]
    j["push"] = push
    return j
  }
}

/// 32 bytes al azar en base64url.
enum Secreto {
  static func nuevo() -> String {
    SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  static func bytes(_ texto: String) -> Data? {
    guard texto.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil else { return nil }
    return Data(
      base64Encoded: texto.replacingOccurrences(of: "-", with: "+")
        .replacingOccurrences(of: "_", with: "/") + "=")
  }
}

/// AES-256-GCM. El hogar y el id van autenticados: el servidor no puede hacer
/// pasar un registro por otro. Android hace lo mismo; ver ejemplos/cifrado.json.
struct Cifrado {
  private let clave: SymmetricKey
  private let hogar: String

  init?(clave: String, hogar: String) {
    guard let bytes = Secreto.bytes(clave) else { return nil }
    self.clave = SymmetricKey(data: bytes)
    self.hogar = hogar
  }

  func cerrar(_ r: Registro) throws -> String {
    try cerrar(JSONSerialization.data(withJSONObject: r.json), r.id).base64EncodedString()
  }

  /// Una foto va como bytes, sin base64. Su nombre no puede ser el de un registro.
  func cerrarFoto(_ jpg: Data, id: String) throws -> Data { try cerrar(jpg, "\(id).jpg") }
  func abrirFoto(_ contenido: Data, id: String) -> Data? { abrir(contenido, "\(id).jpg") }

  /// Un video va por trozos y de un archivo a otro, para que no tenga que caber en la memoria.
  /// Cada uno dice cuál es y de cuántos: así no se puede cortar ni desordenar.
  func cerrarVideo(_ de: URL, en a: URL, id: String) throws {
    try porTrozos(de, a, Self.trozo) { try cerrar($0, "\(id).mp4/\($1)/\($2)") }
  }
  func abrirVideo(_ de: URL, en a: URL, id: String) throws {
    try porTrozos(de, a, Self.trozo + 28) {
      guard let abierto = abrir($0, "\(id).mp4/\($1)/\($2)") else { throw CocoaError(.fileReadCorruptFile) }
      return abierto
    }
  }
  /// Cerrado mide 28 más: 12 del principio y 16 del sello.
  private static let trozo = 1 << 20

  private func porTrozos(_ de: URL, _ a: URL, _ cuanto: Int, _ pasar: (Data, Int, Int) throws -> Data) throws {
    let entrada = try FileHandle(forReadingFrom: de)
    defer { try? entrada.close() }
    let total = Int(try entrada.seekToEnd())
    try entrada.seek(toOffset: 0)
    try Data().write(to: a)
    let salida = try FileHandle(forWritingTo: a)
    defer { try? salida.close() }
    let trozos = (total + cuanto - 1) / cuanto
    guard trozos > 0 else { throw CocoaError(.fileReadCorruptFile) }
    for i in 0..<trozos {
      try autoreleasepool {
        try salida.write(contentsOf: pasar(try entrada.read(upToCount: cuanto) ?? Data(), i, trozos))
      }
    }
  }

  private func cerrar(_ datos: Data, _ nombre: String) throws -> Data {
    try AES.GCM.seal(datos, using: clave, authenticating: Data("\(hogar)/\(nombre)".utf8)).combined!
  }

  private func abrir(_ contenido: Data, _ nombre: String) -> Data? {
    (try? AES.GCM.SealedBox(combined: contenido)).flatMap {
      try? AES.GCM.open($0, using: clave, authenticating: Data("\(hogar)/\(nombre)".utf8))
    }
  }

  /// Nil si no se puede leer o viene cambiado.
  func abrir(_ contenido: String, id: String) -> Registro? {
    guard let datos = Data(base64Encoded: contenido), let abierto = abrir(datos, id),
      let json = try? JSONSerialization.jsonObject(with: abierto),
      let r = Registro(json: json), r.id == id
    else { return nil }
    return r
  }
}

/// El enlace que se manda o se muestra como QR. Todo va después del «#», que el
/// navegador no le manda al servidor.
struct Invitacion: Equatable {
  let hogar: String
  let codigo: String
  let clave: String

  var url: URL { URL(string: "https://pulga.urcalab.com/i#\(hogar).\(codigo).\(clave)")! }

  init(hogar: String, codigo: String, clave: String) {
    self.hogar = hogar
    self.codigo = codigo
    self.clave = clave
  }

  /// Acepta el enlace solo o dentro de un mensaje pegado entero.
  init?(_ texto: String) {
    guard
      let m = texto.firstMatch(
        of: /(?:https:\/\/pulga\.urcalab\.com\/i|pulga:\/\/i\/?)#([A-Za-z0-9-]{8,64})\.([A-Za-z0-9_-]{43})\.([A-Za-z0-9_-]{43})(?![A-Za-z0-9_-])/)
    else { return nil }
    self.init(hogar: String(m.1), codigo: String(m.2), clave: String(m.3))
  }
}
