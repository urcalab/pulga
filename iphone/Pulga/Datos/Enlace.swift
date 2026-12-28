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
  /// Alguien sacó a este teléfono de la manada.
  var fuera = false
  /// A dónde el servidor sabe que tiene que mandarle notificaciones.
  var push: String?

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
    hasta = j["hasta"] as? Int ?? 0
    porSacar = j["porSacar"] as? [String] ?? []
    fuera = j["fuera"] as? Bool ?? false
    push = j["push"] as? String
  }

  var json: [String: Any] {
    var j: [String: Any] = [
      "token": token, "clave": clave, "creada": creada, "hasta": hasta, "porSacar": porSacar,
      "fuera": fuera,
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
    let datos = try JSONSerialization.data(withJSONObject: r.json)
    return try AES.GCM.seal(datos, using: clave, authenticating: Data("\(hogar)/\(r.id)".utf8))
      .combined!.base64EncodedString()
  }

  /// Nil si no se puede leer o viene cambiado.
  func abrir(_ contenido: String, id: String) -> Registro? {
    guard let datos = Data(base64Encoded: contenido),
      let caja = try? AES.GCM.SealedBox(combined: datos),
      let abierto = try? AES.GCM.open(caja, using: clave, authenticating: Data("\(hogar)/\(id)".utf8)),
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
