import Foundation

/// Se guarda en disco para que cerrar la app no corte el paseo.
struct PaseoEnCurso: Equatable {
  let hogar: String
  let inicio: Date
  var rutina: String?
  /// Las que se han sacado en el camino.
  var fotos: [String] = []
}

/// Lo que es de este teléfono y nunca se comparte.
struct Ajustes: Equatable {
  var equipo = String(UUID().uuidString.lowercased().prefix(8))
  var hogarActivo: String?
  /// Quién es el dueño de este teléfono en cada hogar.
  var yo: [String: String] = [:]
  var paseo: PaseoEnCurso?
  /// La última ficha que mandó este teléfono, por hogar.
  var fichas: [String: FichaEnviada] = [:]
  /// Secretos de fichas que hay que borrar del servidor.
  var fichasPorBorrar: [String] = []
}

struct FichaEnviada: Equatable {
  let secreto: String
  let contenido: String
}

/// Guarda todo en archivos JSON dentro de la carpeta privada de la app.
struct Almacen {
  let carpeta: URL
  /// Las fotos que ya están en el servidor. Si falta espacio, el teléfono las borra
  /// y se vuelven a bajar.
  let cache: URL

  init(carpeta: URL, cache: URL? = nil) {
    self.carpeta = carpeta
    self.cache = cache ?? carpeta.appending(path: "cache")
  }

  static var delTelefono: Almacen {
    Almacen(
      carpeta: .applicationSupportDirectory.appending(path: "pulga"),
      cache: .cachesDirectory.appending(path: "pulga"))
  }

  private var archivoAjustes: URL { carpeta.appending(path: "ajustes.json") }
  private var hogares: URL { carpeta.appending(path: "hogares") }
  private func archivo(_ id: String) -> URL { hogares.appending(path: "\(id).json") }

  func leerAjustes() -> Ajustes {
    var a = Ajustes()
    guard let json = leer(archivoAjustes), let equipo = json["equipo"] as? String else { return a }
    a.equipo = equipo
    a.hogarActivo = json["hogarActivo"] as? String
    a.yo = json["yo"] as? [String: String] ?? [:]
    a.fichasPorBorrar = json["fichasPorBorrar"] as? [String] ?? []
    a.fichas = (json["fichas"] as? [String: [String: String]] ?? [:]).compactMapValues { j in
      guard let secreto = j["secreto"], let contenido = j["contenido"] else { return nil }
      return FichaEnviada(secreto: secreto, contenido: contenido)
    }
    if let p = json["paseo"] as? [String: Any], let hogar = p["hogar"] as? String,
      let inicio = p["inicio"] as? Int
    {
      a.paseo = PaseoEnCurso(
        hogar: hogar, inicio: Date(ms: inicio), rutina: p["rutina"] as? String,
        fotos: p["fotos"] as? [String] ?? [])
    }
    return a
  }

  func guardar(_ a: Ajustes) throws {
    var json: [String: Any] = [
      "equipo": a.equipo, "yo": a.yo, "fichasPorBorrar": a.fichasPorBorrar,
      "fichas": a.fichas.mapValues { ["secreto": $0.secreto, "contenido": $0.contenido] },
    ]
    json["hogarActivo"] = a.hogarActivo
    if let p = a.paseo {
      var paseo: [String: Any] = ["hogar": p.hogar, "inicio": p.inicio.ms, "fotos": p.fotos]
      paseo["rutina"] = p.rutina
      json["paseo"] = paseo
    }
    try escribir(json, en: archivoAjustes)
  }

  func leerHogares() -> [Hogar] {
    let archivos = (try? FileManager.default.contentsOfDirectory(at: hogares, includingPropertiesForKeys: nil)) ?? []
    return archivos.filter { $0.pathExtension == "json" }
      .sorted { $0.path < $1.path }
      .compactMap { f in
        guard let json = leer(f), let lista = json["registros"] as? [Any] else { return nil }
        return Hogar(
          f.deletingPathExtension().lastPathComponent, lista.compactMap(Registro.init(json:)),
          enlace: Enlace(json: json["enlace"]),
          pendientes: (json["pendientes"] as? [String]).map(Set.init),
          novedades: (json["novedades"] as? [Any] ?? []).compactMap(Novedad.init(json:)))
      }
  }

  func guardar(_ h: Hogar) throws {
    // Los datos y lo que falta subir van juntos: nunca quedan desfasados.
    var json: [String: Any] = [
      "version": 1, "registros": h.todos.map(\.json), "pendientes": h.pendientes.sorted(),
      "novedades": h.novedades.map(\.json),
    ]
    json["enlace"] = h.enlace?.json
    try escribir(json, en: archivo(h.id))
  }

  func borrarHogar(_ id: String) {
    for f in [archivo(id), sinSubir(id), subidas(id)] { try? FileManager.default.removeItem(at: f) }
  }

  // MARK: Fotos de paseos

  /// Lo que hay en esta carpeta es lo que falta subir.
  private func sinSubir(_ hogar: String) -> URL { carpeta.appending(path: "fotos/\(hogar)") }
  private func subidas(_ hogar: String) -> URL { cache.appending(path: "fotos/\(hogar)") }

  func foto(_ id: String, de hogar: String) -> Data? {
    (try? Data(contentsOf: sinSubir(hogar).appending(path: id)))
      ?? (try? Data(contentsOf: subidas(hogar).appending(path: id)))
  }

  func guardarFoto(_ jpg: Data, _ id: String, de hogar: String, subida: Bool = false) throws {
    let c = subida ? subidas(hogar) : sinSubir(hogar)
    try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
    try jpg.write(to: c.appending(path: id), options: .atomic)
  }

  /// El video de una portada, si está en el teléfono.
  func video(_ id: String, de hogar: String) -> URL? {
    [sinSubir(hogar), subidas(hogar)].map { $0.appending(path: FotoHecho.delVideo(id)) }
      .first { FileManager.default.fileExists(atPath: $0.path) }
  }

  /// Lo mueve desde `origen`: no queda copia allá.
  func guardarVideo(_ origen: URL, _ id: String, de hogar: String, subido: Bool = false) throws {
    let c = subido ? subidas(hogar) : sinSubir(hogar)
    try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
    let destino = c.appending(path: FotoHecho.delVideo(id))
    try? FileManager.default.removeItem(at: destino)
    try FileManager.default.moveItem(at: origen, to: destino)
  }

  func fotoSubida(_ id: String, de hogar: String) {
    try? FileManager.default.removeItem(at: sinSubir(hogar).appending(path: id))
  }

  func borrarFoto(_ id: String, de hogar: String) {
    for c in [sinSubir(hogar), subidas(hogar)] {
      for nombre in [id, FotoHecho.delVideo(id)] {
        try? FileManager.default.removeItem(at: c.appending(path: nombre))
      }
    }
  }

  func fotosSinSubir(_ hogar: String) -> [String] {
    nombres(sinSubir(hogar)).filter { !$0.hasSuffix(FotoHecho.sufijo) }
  }
  /// Los ids de sus portadas.
  func videosSinSubir(_ hogar: String) -> [String] { videos(sinSubir(hogar)) }
  func fotosGuardadas(_ hogar: String) -> [String] {
    let todas = [sinSubir(hogar), subidas(hogar)].flatMap { c in
      videos(c) + nombres(c).filter { !$0.hasSuffix(FotoHecho.sufijo) }
    }
    return Set(todas).sorted()
  }

  private func videos(_ c: URL) -> [String] {
    nombres(c).filter { $0.hasSuffix(FotoHecho.sufijo) }.map { String($0.dropLast(FotoHecho.sufijo.count)) }
  }

  private func nombres(_ c: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: c.path)) ?? []).sorted()
  }

  /// Atómico: si el teléfono se apaga a la mitad, queda la versión anterior.
  private func escribir(_ json: [String: Any], en destino: URL) throws {
    try FileManager.default.createDirectory(
      at: destino.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: json).write(to: destino, options: .atomic)
  }

  private func leer(_ f: URL) -> [String: Any]? {
    guard let datos = try? Data(contentsOf: f) else { return nil }
    return try? JSONSerialization.jsonObject(with: datos) as? [String: Any]
  }
}
