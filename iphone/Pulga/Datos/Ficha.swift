import Foundation

/// Razas, condiciones y vacunas conocidas. Lo usan las sugerencias al escribir y
/// la ficha: ver comun/catalogo.json, el mismo de Android y del servidor.
enum Catalogo {
  private static let json: [String: Any] = {
    guard let url = Bundle.main.url(forResource: "catalogo", withExtension: "json"),
      let datos = try? Data(contentsOf: url)
    else { return [:] }
    return (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] ?? [:]
  }()
  private static let alias = json["alias"] as? [String: String] ?? [:]
  static let condiciones = json["condiciones"] as? [String] ?? []
  private static let especies = json["especies"] as? [String] ?? []

  static func razas(_ especie: String?) -> [String] {
    (json["razas"] as? [String: [String]])?[codigo(especie ?? "")] ?? []
  }
  static func salud(_ clase: ClaseSalud) -> [String] {
    (json["salud"] as? [String: [String]])?[clase.rawValue] ?? []
  }

  /// "Óctuple" → "octuple"
  static func codigo(_ texto: String) -> String {
    texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
      .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-")
  }

  /// El código, solo si está en la lista.
  static func buscar(_ texto: String?, en lista: [String]) -> String? {
    guard let texto else { return nil }
    let c = codigo(texto)
    let codigos = Set(lista.map(codigo))
    return codigos.contains(c) ? c : alias[c].flatMap { codigos.contains($0) ? $0 : nil }
  }

  static func especie(_ texto: String?) -> String { buscar(texto, en: especies) ?? "otro" }
}

extension Hogar {
  private static let prefijoFicha = "ficha-"

  /// Con qué se guarda la ficha en el servidor. Lo comparten los dueños, y si no
  /// existe la ficha no se manda.
  var secretoFicha: String? { mascota.flatMap { self[Self.prefijoFicha + $0.id]?.texto("secreto") } }
  var idFicha: String? { mascota.map { Self.prefijoFicha + $0.id } }

  /// Lo único que Urcalab puede leer. Sin nombres, chip, notas ni fotos, con
  /// meses en vez de días, y sin nada escrito a mano que no esté en el catálogo.
  func ficha() -> [String: Any]? {
    guard let m = mascota else { return nil }
    var f: [String: Any] = ["especie": Catalogo.especie(m.especie)]
    if let raza = m.raza { f["raza"] = Catalogo.buscar(raza, en: Catalogo.razas(m.especie)) ?? "otra" }
    if let sexo = m.sexo?.lowercased(), ["hembra", "macho"].contains(sexo) { f["sexo"] = sexo }
    f["nacimiento"] = mes(m.nacimiento)
    if m.esterilizada { f["esterilizada"] = true }
    let partes = (m.condiciones ?? "").replacingOccurrences(of: " y ", with: ",")
      .components(separatedBy: CharacterSet(charactersIn: ",;.\n"))
    f["condiciones"] = Set(partes.compactMap { Catalogo.buscar($0, en: Catalogo.condiciones) }).sorted()
    var porMes: [String: Double] = [:]
    for p in pesos where p.kg > 0 { if let mes = mes(p.fecha) { porMes[mes] = (p.kg * 10).rounded() / 10 } }
    f["pesos"] = porMes.sorted { $0.key < $1.key }.map { ["mes": $0.key, "kg": $0.value] as [String: Any] }
    f["salud"] = salud.reversed().compactMap { s -> [String: Any]? in
      guard [.vacuna, .antiparasitario, .medicamento, .cirugia].contains(s.clase) else { return nil }
      var j: [String: Any] = ["clase": s.clase.rawValue]
      j["producto"] = Catalogo.buscar(s.titulo, en: Catalogo.salud(s.clase))
      j["mes"] = mes(s.fecha)
      j["proxima"] = mes(s.proxima)
      return j["mes"] == nil && j["proxima"] == nil ? nil : j
    }
    return f
  }

  private func mes(_ iso: String?) -> String? { Date(iso: iso)?.iso.prefix(7).description }
}
