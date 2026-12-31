import Foundation

/// Lo que cambió al juntar los datos de otro teléfono.
struct ResumenFusion: Equatable {
  var nuevos = 0
  var actualizados = 0
  /// Registros de alguien a quien no le corresponde cambiarlos.
  var rechazados = 0
  var sinCambios: Bool { nuevos == 0 && actualizados == 0 }
}

/// Una mascota con su rutina, su salud y las personas que la cuidan.
struct Hogar: Identifiable, Equatable {
  let id: String
  private var registros: [String: Registro]
  /// Nil mientras no se haya invitado a nadie.
  var enlace: Enlace?
  /// Lo que cambió en este teléfono y todavía no se sube.
  private(set) var pendientes: Set<String>
  /// Lo que falta contarles a los demás.
  var novedades: [Novedad] = []

  init(
    _ id: String = UUID().uuidString.lowercased(), _ registros: some Sequence<Registro> = [],
    enlace: Enlace? = nil, pendientes: Set<String>? = nil,
    novedades: [Novedad] = []
  ) {
    self.novedades = novedades
    self.id = id
    self.enlace = enlace
    self.pendientes = pendientes ?? Set(registros.map(\.id))
    self.registros = Dictionary(registros.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
  }

  /// Con lápidas incluidas. Es lo que se guarda y se comparte.
  var todos: [Registro] { registros.values.sorted { $0.id < $1.id } }

  subscript(id: String?) -> Registro? {
    guard let id, let r = registros[id], !r.borrado else { return nil }
    return r
  }

  private func de<V: Vista>(_ tipo: String, _ antes: (V, V) -> Bool) -> [V] {
    registros.values.filter { $0.tipo == tipo && !$0.borrado }.map(V.init(r:)).sorted(by: antes)
  }

  var mascota: Mascota? { de(Tipo.mascota) { $0.id < $1.id }.first }

  var personas: [Persona] {
    de(Tipo.persona) {
      ($0.rol == .dueno ? 0 : 1, $0.nombre.lowercased(), $0.id)
        < ($1.rol == .dueno ? 0 : 1, $1.nombre.lowercased(), $1.id)
    }
  }
  var rutinas: [Rutina] { de(Tipo.rutina) { ($0.hora, $0.id) < ($1.hora, $1.id) } }
  var hechos: [Hecho] { de(Tipo.hecho) { ($0.inicio, $0.id) > ($1.inicio, $1.id) } }
  /// Los de un solo día, sin ordenar toda la historia.
  func hechos(el fecha: String) -> [Hecho] {
    registros.values.filter { $0.tipo == Tipo.hecho && !$0.borrado && $0.texto("fecha") == fecha }
      .map(Hecho.init(r:)).sorted { ($0.inicio, $0.id) > ($1.inicio, $1.id) }
  }
  var salud: [Salud] {
    de(Tipo.salud) {
      ($0.fecha ?? $0.proxima ?? "", $0.id) > ($1.fecha ?? $1.proxima ?? "", $1.id)
    }
  }
  var veterinarios: [Veterinario] {
    de(Tipo.veterinario) {
      ($0.urgencia ? 0 : 1, $0.nombre.lowercased(), $0.id)
        < ($1.urgencia ? 0 : 1, $1.nombre.lowercased(), $1.id)
    }
  }
  var pesos: [Peso] { de(Tipo.peso) { ($0.fecha, $0.id) < ($1.fecha, $1.id) } }

  /// En el orden en que se agregaron. El id es el nombre del archivo y puede venir de
  /// otro teléfono: uno que no lo parezca no se usa.
  var fotos: [FotoHecho] {
    de(Tipo.fotoHecho) { ($0.r.marca, $0.id) < ($1.r.marca, $1.id) }
      .filter { $0.id.wholeMatch(of: /[A-Za-z0-9-]{8,80}/) != nil }
  }
  func fotos(de hecho: String) -> [FotoHecho] { fotos.filter { $0.hecho == hecho } }

  var quitadas: [Quitada] { de(Tipo.quitada) { $0.id < $1.id } }

  /// Las de algo que alguien desmarcó sin poder borrar la foto de otra persona.
  var fotosSueltas: [FotoHecho] {
    fotos.filter { $0.hecho.flatMap { registros[$0] }?.borrado == true }
  }

  func persona(_ id: String?) -> Persona? {
    guard let r = self[id], r.tipo == Tipo.persona else { return nil }
    return Persona(r: r)
  }

  /// JPEG chico en base64. El registro lo puede escribir cualquiera, pero solo vale la foto
  /// que dice ser de esa persona.
  func cara(_ p: Persona) -> String? {
    guard let r = self[p.idCara], r.tipo == Tipo.cara, r.texto("persona") == p.id else { return nil }
    return r.texto("jpg")
  }

  static let idFotoManada = "foto-manada"
  var fotoManada: String? {
    self[Self.idFotoManada].flatMap { $0.tipo == Tipo.manada ? $0.texto("jpg") : nil }
  }

  /// Si ya entró a la manada con su teléfono.
  func estaDentro(_ p: Persona) -> Bool { enlace?.dentro.contains(p.id) == true }

  /// Un valor nulo borra el campo.
  @discardableResult
  mutating func guardar(
    _ tipo: String, _ datos: Datos, id: String? = nil, equipo: String, ahora: Date
  ) -> Registro {
    let clave = id ?? UUID().uuidString.lowercased()
    let r = Registro(
      id: clave, tipo: tipo, datos: datos.filter { $0.value != .nulo },
      marca: Marca(equipo: equipo, despuesDe: registros[clave]?.marca, ahora: ahora))
    registros[clave] = r
    pendientes.insert(clave)
    return r
  }

  mutating func borrar(_ id: String, equipo: String, ahora: Date) {
    guard let previo = self[id] else { return }
    registros[id] = Registro(
      id: id, tipo: previo.tipo,
      // La lápida recuerda de quién era: así un cuidador puede deshacer lo suyo
      // y no lo de otros.
      datos: previo.datos.filter { $0.key == "persona" },
      marca: Marca(equipo: equipo, despuesDe: previo.marca, ahora: ahora), borrado: true)
    pendientes.insert(id)
  }

  /// Junta registros de otro teléfono: por cada uno queda la versión más nueva.
  /// Da lo mismo en qué orden lleguen o si algo llega dos veces.
  ///
  /// Con `autor` solo entra lo que su rol le permite cambiar.
  @discardableResult
  mutating func fusionar(_ otros: [Registro], autor: (id: String, rol: Rol)? = nil) -> ResumenFusion {
    var resumen = ResumenFusion()
    for nuevo in otros {
      let actual = registros[nuevo.id]
      if let actual, nuevo.marca <= actual.marca { continue }
      if let autor, !Self.puede(autor, nuevo, actual) {
        resumen.rechazados += 1
        continue
      }
      registros[nuevo.id] = nuevo
      if actual != nil {
        resumen.actualizados += 1
      } else if !nuevo.borrado {
        resumen.nuevos += 1
      }
    }
    return resumen
  }

  private static func puede(
    _ autor: (id: String, rol: Rol), _ nuevo: Registro, _ actual: Registro?
  ) -> Bool {
    func permitido(_ r: Registro) -> Bool {
      autor.rol.edita(r.tipo)
        || ([Tipo.hecho, Tipo.fotoHecho, Tipo.cara].contains(r.tipo)
          && r.datos["persona"] == .texto(autor.id))
    }
    return permitido(nuevo) && (actual.map(permitido) ?? true)
  }

  // MARK: Sincronizar

  /// Las fotos de documentos, que un cuidador no recibe.
  var tienePrivados: Bool { registros.values.contains { $0.tipo == Tipo.foto } }

  mutating func olvidarPrivados() {
    for (id, r) in registros where r.tipo == Tipo.foto {
      registros[id] = nil
      pendientes.remove(id)
    }
  }

  /// Lo próximo por subir, sin pasarse de lo que acepta el servidor por pedido.
  func lote(_ cifrado: Cifrado) -> [(registro: Registro, contenido: String)] {
    var salida: [(Registro, String)] = []
    var bytes = 0
    for id in pendientes.sorted() {
      guard let r = registros[id], let c = try? cifrado.cerrar(r), c.count <= 1_500_000 else {
        continue
      }
      bytes += c.count
      if salida.count == 100 || (!salida.isEmpty && bytes > 3_000_000) { break }
      salida.append((r, c))
    }
    return salida
  }

  /// Si algo cambió mientras se subía, sigue pendiente.
  mutating func subidos(_ lote: [Registro]) {
    for r in lote where registros[r.id]?.marca == r.marca { pendientes.remove(r.id) }
  }
}
