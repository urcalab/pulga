import Foundation

/// Un valor JSON. Se conserva tal cual llega, aunque esta versión no lo entienda.
enum Valor: Equatable {
  case nulo
  case logico(Bool)
  case entero(Int)
  case decimal(Double)
  case texto(String)
  case lista([Valor])
  case mapa([String: Valor])

  init(_ texto: String?) { self = texto.map(Valor.texto) ?? .nulo }

  init(json: Any) {
    switch json {
    case let v as String: self = .texto(v)
    case let v as NSNumber:
      if CFGetTypeID(v) == CFBooleanGetTypeID() {
        self = .logico(v.boolValue)
      } else if CFNumberIsFloatType(v) {
        self = .decimal(v.doubleValue)
      } else {
        self = .entero(v.intValue)
      }
    case let v as [Any]: self = .lista(v.map(Valor.init(json:)))
    case let v as [String: Any]: self = .mapa(v.mapValues(Valor.init(json:)))
    default: self = .nulo
    }
  }

  var json: Any {
    switch self {
    case .nulo: NSNull()
    case .logico(let v): v
    case .entero(let v): v
    case .decimal(let v): v
    case .texto(let v): v
    case .lista(let v): v.map(\.json)
    case .mapa(let v): v.mapValues(\.json)
    }
  }

  var numero: Double? {
    switch self {
    case .entero(let v): Double(v)
    case .decimal(let v): v
    default: nil
    }
  }
}

extension Valor: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
  ExpressibleByBooleanLiteral, ExpressibleByNilLiteral
{
  init(stringLiteral v: String) { self = .texto(v) }
  init(integerLiteral v: Int) { self = .entero(v) }
  init(floatLiteral v: Double) { self = .decimal(v) }
  init(booleanLiteral v: Bool) { self = .logico(v) }
  init(nilLiteral: ()) { self = .nulo }
}

typealias Datos = [String: Valor]

/// Son textos y no un enum para que una versión antigua de la app conserve, sin
/// entenderlos, los tipos que agregue una más nueva.
enum Tipo {
  static let mascota = "mascota"
  static let persona = "persona"
  static let rutina = "rutina"
  static let hecho = "hecho"
  static let salud = "salud"
  static let veterinario = "veterinario"
  static let peso = "peso"
  static let foto = "foto"
  /// Partió siendo solo de paseos.
  static let fotoHecho = "foto-paseo"
  static let quitada = "quitada"
  /// La foto de una persona. Aparte de su registro, que solo cambian los dueños.
  static let cara = "foto-persona"
  static let manada = "foto-manada"
  static let ficha = "ficha"
}

/// Versión de un registro. Se ordena por hora, después por contador y al final
/// por equipo, así dos teléfonos siempre eligen la misma ganadora.
struct Marca: Hashable, Comparable, CustomStringConvertible {
  let ms: Int
  let n: Int
  let equipo: String

  init(_ ms: Int, _ n: Int, _ equipo: String) {
    self.ms = ms
    self.n = n
    self.equipo = equipo
  }

  /// Siempre posterior a `previa`, aunque el reloj del teléfono que hizo la
  /// versión anterior estuviera adelantado.
  init(equipo: String, despuesDe previa: Marca?, ahora: Date) {
    if let previa, ahora.ms <= previa.ms {
      self.init(previa.ms, previa.n + 1, equipo)
    } else {
      self.init(ahora.ms, 0, equipo)
    }
  }

  init?(_ texto: String) {
    let partes = texto.split(separator: ".", omittingEmptySubsequences: false)
    guard partes.count == 3, let ms = Int(partes[0]), let n = Int(partes[1]) else { return nil }
    self.init(ms, n, String(partes[2]))
  }

  static func < (a: Marca, b: Marca) -> Bool {
    if a.ms != b.ms { return a.ms < b.ms }
    if a.n != b.n { return a.n < b.n }
    // Mismo orden que Dart, que compara las unidades UTF-16.
    return a.equipo.utf16.lexicographicallyPrecedes(b.equipo.utf16)
  }

  var description: String { "\(ms).\(n).\(equipo)" }
}

/// La unidad mínima que se guarda y se comparte entre teléfonos.
///
/// Cada teléfono tiene su copia completa y funciona solo con ella; al sincronizar
/// las copias se juntan. Borrar deja una lápida.
struct Registro: Identifiable, Equatable {
  let id: String
  let tipo: String
  let datos: Datos
  let marca: Marca
  var borrado = false

  init(id: String, tipo: String, datos: Datos, marca: Marca, borrado: Bool = false) {
    self.id = id
    self.tipo = tipo
    self.datos = datos
    self.marca = marca
    self.borrado = borrado
  }

  init?(json: Any) {
    guard let json = json as? [String: Any], let id = json["id"] as? String,
      let tipo = json["t"] as? String,
      let marca = (json["m"] as? String).flatMap({ Marca($0) })
    else { return nil }
    let datos = json["d"] as? [String: Any] ?? [:]
    self.init(
      id: id, tipo: tipo, datos: datos.mapValues(Valor.init(json:)), marca: marca,
      borrado: (json["x"] as? Int) == 1)
  }

  var json: [String: Any] {
    var j: [String: Any] = ["id": id, "t": tipo, "m": marca.description, "d": datos.mapValues(\.json)]
    if borrado { j["x"] = 1 }
    return j
  }

  func texto(_ campo: String) -> String? {
    guard case .texto(let v) = datos[campo], !v.recortado.isEmpty else { return nil }
    return v
  }
  func entero(_ campo: String) -> Int? { datos[campo]?.numero.map { Int($0) } }
  func decimal(_ campo: String) -> Double? { datos[campo]?.numero }
  func si(_ campo: String) -> Bool { datos[campo] == .logico(true) }
}

extension String {
  var recortado: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  /// Nil si quedó vacío: así un campo borrado desaparece del registro.
  var oNada: String? { recortado.isEmpty ? nil : recortado }
}
