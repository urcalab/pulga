import XCTest

@testable import Pulga

/// Lo mismo que hace servidor/src/index.js, en memoria.
final class ServidorDeMentira: Red, @unchecked Sendable {
  struct Fila { let id, autor, rol, contenido: String; let privado: Bool; let seq: Int }
  var miembros: [String: (persona: String, rol: String)] = [:]
  var invitaciones: [String: (persona: String, rol: String)] = [:]
  var filas: [Fila] = []
  var sinSenal = false
  /// Atiende el pedido pero la respuesta no llega.
  var cortarRespuesta = false
  var alSincronizar: (() async -> Void)?
  var pedidos = 0
  /// Secreto → ficha.
  var fichas: [String: NSDictionary] = [:]
  var telefonos: [String: String] = [:]
  /// Cifrados, como los ve el servidor.
  var avisos: [[String: String]] = []
  /// Cifradas, como las guarda el servidor.
  var fotos: [String: (autor: String, datos: Data)] = [:]
  var sinEspacio = false
  var alSubir: (() async -> Void)?

  func subir(_ ruta: String, token: String, _ datos: Data) async throws -> Respuesta {
    if sinSenal { throw URLError(.notConnectedToInternet) }
    guard let yo = miembros[token] else { return Respuesta(estado: 401, json: [:]) }
    if sinEspacio { return Respuesta(estado: 413, json: [:]) }
    fotos[ruta.components(separatedBy: "/").last!] = (yo.persona, datos)
    if let f = alSubir {
      alSubir = nil
      await f()
    }
    return Respuesta(estado: 200, json: [:])
  }

  func subir(_ ruta: String, token: String, archivo: URL) async throws -> Respuesta {
    try await subir(ruta, token: token, Data(contentsOf: archivo))
  }

  func bajarArchivo(_ ruta: String, token: String) async throws -> URL? {
    try await bajar(ruta, token: token).map(archivo)
  }

  func bajar(_ ruta: String, token: String) async throws -> Data? {
    if sinSenal { throw URLError(.notConnectedToInternet) }
    return miembros[token] == nil ? nil : fotos[ruta.components(separatedBy: "/").last!]?.datos
  }

  func pedir(_ metodo: String, _ ruta: String, token: String, _ cuerpo: [String: Any]?) async throws
    -> Respuesta
  {
    if sinSenal { throw URLError(.notConnectedToInternet) }
    pedidos += 1
    let partes = ruta.split(separator: "/").map(String.init)
    if partes[0] == "fichas" {
      fichas[token] = metodo == "PUT" ? cuerpo! as NSDictionary : nil
      return Respuesta(estado: 200, json: [:])
    }
    let r = atender(metodo, Array(partes.dropFirst()), token, cuerpo ?? [:])
    if ruta.hasSuffix("/sync"), let f = alSincronizar {
      alSincronizar = nil
      await f()
    }
    if cortarRespuesta {
      cortarRespuesta = false
      throw URLError(.networkConnectionLost)
    }
    return r
  }

  private func atender(_ metodo: String, _ p: [String], _ token: String, _ c: [String: Any])
    -> Respuesta
  {
    func ok(_ j: [String: Any] = [:]) -> Respuesta { Respuesta(estado: 200, json: j) }
    func no(_ e: Int) -> Respuesta { Respuesta(estado: e, json: [:]) }
    if p.count == 1 {
      if miembros.isEmpty { miembros[token] = (c["persona"] as! String, "dueno") }
      return miembros[token] == nil ? no(409) : ok()
    }
    if p[1] == "entrar" {
      if let i = invitaciones.removeValue(forKey: c["codigo"] as! String) {
        miembros = miembros.filter { $0.value.persona != i.persona }
        miembros[token] = i
      }
      return miembros[token].map { ok(["persona": $0.persona, "rol": $0.rol]) } ?? no(410)
    }
    guard let yo = miembros[token] else { return no(401) }
    if p[1] == "invitaciones" {
      if yo.rol != "dueno" { return no(403) }
      invitaciones[c["codigo"] as! String] = (c["persona"] as! String, c["rol"] as! String)
      return ok()
    }
    if p[1] == "miembros", metodo == "POST" {
      if yo.rol != "dueno" { return no(403) }
      let rol = c["rol"] as! String
      let antes = miembros.values.first { $0.persona == p[2] }?.rol
      miembros = miembros.mapValues { $0.persona == p[2] ? (p[2], rol) : $0 }
      invitaciones = invitaciones.mapValues { $0.persona == p[2] ? (p[2], rol) : $0 }
      if antes == "cuidador", rol != "cuidador" {
        for f in filas where f.privado {
          let seq = filas.map(\.seq).max()! + 1
          filas.removeAll { $0.id == f.id && $0.autor == f.autor }
          filas.append(
            Fila(id: f.id, autor: f.autor, rol: f.rol, contenido: f.contenido, privado: true, seq: seq))
        }
      }
      return ok()
    }
    if p[1] == "miembros" {
      miembros = miembros.filter { $0.value.persona != p[2] }
      return ok()
    }
    if p[1] == "fotos" {
      if let f = fotos[p[2]], f.autor != yo.persona, yo.rol != "dueno" { return no(403) }
      fotos[p[2]] = nil
      fotos[p[2] + "-video"] = nil
      return ok()
    }
    if p[1] == "telefono" {
      telefonos[yo.persona] = c["destino"] as? String
      return ok()
    }
    avisos += c["avisos"] as! [[String: String]]
    for x in c["cambios"] as! [[String: Any]] {
      let id = x["id"] as! String
      // Antes de reemplazar: si era la última, su número no se repite.
      let seq = (filas.map(\.seq).max() ?? 0) + 1
      filas.removeAll { $0.id == id && $0.autor == yo.persona }
      filas.append(
        Fila(
          id: id, autor: yo.persona, rol: yo.rol, contenido: x["contenido"] as! String,
          privado: x["privado"] as! Bool, seq: seq))
    }
    let nuevas = filas.filter { $0.seq > c["desde"] as! Int && (!$0.privado || yo.rol != "cuidador") }
    // Páginas chicas a propósito.
    let pagina = nuevas.prefix(3)
    return ok([
      "registros": pagina.map {
        ["id": $0.id, "autor": $0.autor, "rol": $0.rol, "contenido": $0.contenido]
      }, "hasta": pagina.last?.seq ?? c["desde"]!, "mas": nuevas.count > 3,
      "rol": yo.rol, "dentro": miembros.values.map(\.persona).sorted(),
    ])
  }
}

/// Teléfonos completos que se sincronizan, como en la vida real.
@MainActor final class TelefonosTests: XCTestCase {
  private var ahora = fecha(2026, 12, 28, 7)
  private var carpetas: [URL] = []
  private let servidor = ServidorDeMentira()

  override func tearDown() async throws {
    for c in carpetas { try? FileManager.default.removeItem(at: c) }
  }

  private func almacen() -> Almacen {
    let c = URL.temporaryDirectory.appending(path: UUID().uuidString)
    carpetas.append(c)
    return Almacen(carpeta: c)
  }

  private func telefono(_ a: Almacen? = nil, _ s: ServiciosMudos? = nil) -> Pulga {
    Pulga(a ?? almacen(), s ?? ServiciosMudos(), servidor) { [unowned self] in ahora }
  }

  private func conManada() async throws -> (leo: Pulga, ema: Pulga, cami: Pulga) {
    let (leo, ema, cami) = (telefono(), telefono(), telefono())
    leo.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    leo.guardar(Tipo.rutina, ["clase": "comida", "titulo": "Desayuno", "hora": "08:00"])
    try await sumar("Ema", .dueno, leo, ema)
    try await sumar("Cami", .cuidador, leo, cami)
    return (leo, ema, cami)
  }

  private func sumar(_ nombre: String, _ rol: Rol, _ de: Pulga, _ a: Pulga) async throws {
    let r = de.guardar(Tipo.persona, ["nombre": .texto(nombre), "rol": .texto(rol.rawValue)])!
    let enlace = try await de.invitar(Persona(r: r)).url.absoluteString
    try await a.entrar(XCTUnwrap(Invitacion(enlace)))
  }

  private func falla(_ texto: String, linea: UInt = #line, _ accion: () async throws -> Void) async {
    do {
      try await accion()
      XCTFail("tenía que fallar", line: linea)
    } catch { XCTAssertTrue(error.localizedDescription.contains(texto), "\(error)", line: linea) }
  }

  func testSeSabeQuienYaEntro() async throws {
    let t = try await conManada()
    await t.leo.sincronizar()
    func fuera(_ p: Pulga) -> [String] {
      p.hogar!.personas.filter { !p.hogar!.estaDentro($0) }.map(\.nombre)
    }
    XCTAssertEqual(fuera(t.leo), [])
    let r = t.leo.guardar(Tipo.persona, ["nombre": "Vale", "rol": "veterinaria"])!
    _ = try await t.leo.invitar(Persona(r: r))
    await t.ema.sincronizar()
    XCTAssertEqual(fuera(t.leo), ["Vale"])
    XCTAssertEqual(fuera(t.ema), ["Vale"])
    // Quien quitó la mascota de su teléfono necesita otra invitación.
    let cami = servidor.miembros.first { $0.value.rol == "cuidador" }!.key
    servidor.miembros[cami] = nil
    await t.leo.sincronizar()
    XCTAssertEqual(fuera(t.leo), ["Cami", "Vale"])
  }

  // MARK: Fotos de paseos

  private let jpg = Data([0xFF, 0xD8, 1, 2, 3])

  private func pasear(_ p: Pulga, fotos: [Data]) -> Hecho {
    p.empezarPaseo()
    p.agregarFotos(fotos)
    ahora = ahora.minutos(20)
    p.terminarPaseo(pipi: false, popo: false, nota: nil)
    return p.hogar!.hechos[0]
  }

  func testEncuadrarUnaFotoLeLlegaALosDemasSinSubirlaDeNuevo() async throws {
    let t = try await conManada()
    let paseo = pasear(t.cami, fotos: [jpg, Data([9])])
    await t.cami.sincronizar()
    _ = salieron(t.leo)
    let ids = t.cami.hogar!.fotos(de: paseo.id).map(\.id)
    let subida = servidor.fotos[ids[0]]!.datos
    ahora = ahora.minutos(5)
    let r = Recorte(giro: 1, zona: CGRect(x: 0, y: 0.25, width: 1, height: 0.5))
    t.cami.encuadrar(ids[0], conRecorte(jpg, r))
    await t.cami.sincronizar()
    await t.leo.sincronizar()
    let suyas = t.leo.hogar!.fotos(de: paseo.id)
    // Sigue en el mismo lugar.
    XCTAssertEqual(suyas.map(\.id), ids)
    XCTAssertEqual(suyas.map(\.recorte), [r, nil])
    XCTAssertEqual(suyas[0].persona, t.cami.yo?.id)
    XCTAssertEqual(servidor.fotos[ids[0]]!.datos, subida)
    XCTAssertEqual(salieron(t.leo), [])
    // Si la borraron mientras la encuadraba, no vuelve.
    t.leo.borrar(ids[1])
    t.leo.encuadrar(ids[1], jpg)
    XCTAssertEqual(t.leo.hogar!.fotos(de: paseo.id).map(\.id), [ids[0]])
  }

  func testLasFotosDelPaseoLleganCifradasALosDemas() async throws {
    let t = try await conManada()
    _ = salieron(t.leo)
    servidor.sinSenal = true
    let paseo = pasear(t.cami, fotos: [jpg, Data([9])])
    await t.cami.sincronizar()
    // Sin señal se ven igual en su teléfono.
    let ids = t.cami.hogar!.fotos(de: paseo.id).map(\.id)
    XCTAssertEqual(ids.count, 2)
    let suya = await t.cami.foto(ids[0])
    XCTAssertNotNil(suya)
    servidor.sinSenal = false
    await t.cami.sincronizar()
    XCTAssertEqual(salieron(t.leo), ["duenos: Cami paseó a Luna | 20 min · 2 fotos"])
    XCTAssertEqual(Set(servidor.fotos.keys), Set(ids))
    XCTAssertFalse(servidor.fotos.values.contains { [jpg, Data([9])].contains($0.datos) })

    await t.leo.sincronizar()
    XCTAssertEqual(t.leo.hogar!.detalle(t.leo.hogar!.hechos[0]), "07:00 · Cami · 20 min")
    var bajadas: Set<Data> = []
    for id in ids { if let f = await t.leo.foto(id) { bajadas.insert(f) } }
    XCTAssertEqual(bajadas, [jpg, Data([9])])
    // Ya vistas, no necesitan señal. La que no se abrió, sí.
    servidor.sinSenal = true
    let otra = await t.leo.foto(ids[0])
    XCTAssertNotNil(otra)
    let deEma = await t.ema.foto(ids[0])
    XCTAssertNil(deEma)
  }

  func testLasFotosDeLaManadaLleganATodos() async throws {
    let t = try await conManada()
    _ = salieron(t.leo)
    let cami = t.cami.yo!
    t.cami.ponerFoto("cami", a: cami)
    t.leo.ponerFotoManada("todos")
    for p in [t.cami, t.leo, t.ema, t.cami] { await p.sincronizar() }
    for p in [t.leo, t.ema, t.cami] {
      XCTAssertEqual(p.hogar!.cara(cami), "cami")
      XCTAssertEqual(p.hogar!.fotoManada, "todos")
    }
    // No es algo que haya que avisar.
    XCTAssertEqual(salieron(t.leo), [])

    t.cami.ponerFoto(nil, a: cami)
    t.cami.ponerFoto("otra", a: cami)
    for p in [t.cami, t.leo] { await p.sincronizar() }
    XCTAssertEqual(t.leo.hogar!.cara(cami), "otra")
    // Al sacar a alguien se va también su foto.
    t.leo.borrar(cami.id)
    for p in [t.leo, t.ema] { await p.sincronizar() }
    XCTAssertNil(t.ema.hogar!.cara(cami))
  }

  /// Una versión anterior rechazaba las fotos de quien cuida, sin guardar que faltaban.
  func testAlActualizarSeRecibeTodoDeNuevo() {
    var e = Enlace()
    e.hasta = 40
    XCTAssertEqual(Enlace(json: e.json)?.hasta, 40)
    XCTAssertEqual(Enlace(json: e.json.merging(["version": 2]) { $1 })?.hasta, 0)
  }

  func testSalirAPasearCumpleElPaseoQueTocaba() {
    let p = telefono()
    p.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    let r = p.guardar(Tipo.rutina, ["clase": "paseo", "titulo": "Paseo corto", "hora": "07:30"])!
    XCTAssertEqual(pasear(p, fotos: []).rutina, r.id)
    XCTAssertEqual(p.hogar!.hechos[0].titulo, "Paseo corto")
    // El segundo ya no es el de la mañana.
    XCTAssertNil(pasear(p, fotos: []).rutina)
  }

  func testTodoLoQueSeAnotaPuedeLlevarFotos() async throws {
    let t = try await conManada()
    _ = salieron(t.leo)
    ahora = fecha(2026, 12, 28, 8, 5)
    t.cami.marcar(t.cami.hogar!.tareas(ahora, ahora: ahora)[0])
    let desayuno = t.cami.hogar!.hechos[0]
    t.cami.agregarFotos([jpg], a: desayuno)
    ahora = ahora.minutos(10)
    t.cami.anotar(.otra, nota: "Vomitó", fotos: [jpg, Data([9])].map { Captura(jpg: $0) })
    await t.cami.sincronizar()
    XCTAssertEqual(
      salieron(t.leo),
      [
        "duenos: Desayuno de Luna | Cami lo marcó a las 08:05.",
        "duenos: Cami anotó algo de Luna | Nota · 2 fotos · Vomitó",
      ])
    await t.leo.sincronizar()
    let nota = t.leo.hogar!.hechos.first { $0.rutina == nil }!
    XCTAssertEqual(t.leo.hogar!.fotos(de: desayuno.id).count, 1)
    XCTAssertEqual(t.leo.hogar!.fotos(de: nota.id).count, 2)
    let foto = await t.leo.foto(t.leo.hogar!.fotos(de: desayuno.id)[0].id)
    XCTAssertEqual(foto, jpg)
    t.leo.borrar(nota.id)
    await t.leo.sincronizar()
    XCTAssertEqual(servidor.fotos.count, 1)
  }

  func testLoMarcadoSeCorrigeYLesLlegaATodos() async throws {
    let t = try await conManada()
    ahora = fecha(2026, 12, 28, 8, 5)
    t.cami.marcar(t.cami.hogar!.tareas(ahora, ahora: ahora)[0])
    for p in [t.cami, t.ema, t.leo] { await p.sincronizar() }
    _ = salieron(t.leo)

    // Leo abre el desayuno y, antes de que guarde, llega lo que escribió Cami.
    let visto = t.leo.hogar!.hechos[0]
    var deLeo = Detalles(visto)
    var deCami = Detalles(visto)
    deCami.nota = " Comió la mitad "
    t.cami.corregir(t.cami.hogar!.hechos[0], deCami)
    for p in [t.cami, t.leo] { await p.sincronizar() }
    XCTAssertEqual(salieron(t.leo), ["duenos: Cami anotó algo de Luna | Desayuno · Comió la mitad"])
    deLeo.inicio = ahora.con(hora: "07:50")
    deLeo.persona = t.ema.yo!.id
    t.leo.corregir(visto, deLeo)
    for p in [t.leo, t.ema, t.cami] { await p.sincronizar() }
    // Corregir la hora o quién fue no es noticia.
    XCTAssertEqual(salieron(t.leo), [])
    for p in [t.leo, t.ema, t.cami] {
      XCTAssertEqual(
        p.hogar!.hechos.map { p.hogar!.detalle($0) }, ["07:50 · Ema · Comió la mitad"])
      XCTAssertEqual(p.hogar!.tareas(ahora, ahora: ahora)[0].estado, .hecho)
    }
    // Ya no es de Cami.
    XCTAssertFalse(t.cami.puedeDeshacer(t.cami.hogar!.hechos[0]))
    XCTAssertTrue(t.leo.puedeDeshacer(t.leo.hogar!.hechos[0]))

    // Guardar sin cambios no escribe nada.
    let igual = t.leo.hogar!.hechos[0]
    t.leo.corregir(igual, Detalles(igual))
    XCTAssertEqual(t.leo.hogar!.pendientes, [])

    // Si lo desmarcan mientras alguien lo corrige, no vuelve a aparecer.
    t.leo.borrar(igual.id)
    for p in [t.leo, t.ema] { await p.sincronizar() }
    t.ema.corregir(igual, deLeo)
    XCTAssertEqual(t.ema.hogar!.hechos.count, 0)
  }

  func testSePuedeMarcarConSusDatos() async throws {
    let t = try await conManada()
    _ = salieron(t.leo)
    ahora = fecha(2026, 12, 28, 9)
    let tarea = t.leo.hogar!.tareas(ahora, ahora: ahora)[0]
    var d = t.leo.detalles(tarea)
    d.inicio = ahora.con(hora: "08:10")
    d.persona = t.ema.yo!.id
    d.nota = "Con calma"
    t.leo.marcar(tarea, d, fotos: [Captura(jpg: jpg)])
    await t.leo.sincronizar()
    XCTAssertEqual(
      salieron(t.leo), ["duenos: Leo anotó algo de Luna | Desayuno · 1 foto · Con calma"])
    XCTAssertEqual(t.leo.hogar!.detalle(t.leo.hogar!.hechos[0]), "08:10 · Ema · Con calma")
  }

  func testUnPaseoSeCorrigeSinPerderCuantoDuro() async throws {
    let t = try await conManada()
    t.leo.empezarPaseo()
    ahora = ahora.addingTimeInterval(20 * 60 + 10)
    t.leo.terminarPaseo(pipi: true, popo: false, nota: nil)
    func detalle() -> String { t.leo.hogar!.detalle(t.leo.hogar!.hechos[0]) }
    func corregir(_ cambiar: (inout Detalles) -> Void) {
      var d = Detalles(t.leo.hogar!.hechos[0])
      cambiar(&d)
      t.leo.corregir(t.leo.hogar!.hechos[0], d)
    }
    // Escribir los mismos minutos no pierde los segundos.
    corregir { $0.minutos = 20 }
    XCTAssertEqual(t.leo.hogar!.hechos[0].duracion, 1210)
    corregir {
      $0.inicio = ahora.con(hora: "06:30")
      $0.popo = true
    }
    XCTAssertEqual(detalle(), "06:30 · Leo · 20 min · pipí · popó")
    corregir { $0.minutos = 45 }
    XCTAssertEqual(detalle(), "06:30 · Leo · 45 min · pipí · popó")
    // Si al final no era un paseo, no quedan sus datos.
    corregir { $0.clase = .otra }
    XCTAssertEqual(t.leo.hogar!.hechos[0].titulo, "Nota")
    XCTAssertEqual(detalle(), "06:30 · Leo")
    corregir {
      $0.clase = .paseo
      $0.minutos = nil
    }
    XCTAssertEqual(t.leo.hogar!.hechos[0].titulo, "Paseo extra")
    XCTAssertEqual(detalle(), "06:30 · Leo")
  }

  func testLoQueNoVaLoSabenTodosYSePuedeDevolver() async throws {
    let t = try await conManada()
    _ = salieron(t.leo)
    ahora = fecha(2026, 12, 28, 7)
    func desayuno(_ p: Pulga) -> Int { p.hogar!.tareas(ahora, ahora: ahora).count }
    XCTAssertFalse(t.cami.puedo(Tipo.quitada))
    t.leo.quitar(t.leo.hogar!.tareas(ahora, ahora: ahora)[0])
    // A la vez, desde otro teléfono.
    t.ema.quitar(t.ema.hogar!.tareas(ahora, ahora: ahora)[0])
    await t.leo.sincronizar()
    XCTAssertEqual(salieron(t.leo), ["todos: Desayuno de Luna: hoy no va | Lo quitó Leo."])
    for p in [t.ema, t.cami, t.leo] { await p.sincronizar() }
    _ = salieron(t.leo)
    XCTAssertEqual([t.leo, t.ema, t.cami].map(desayuno), [0, 0, 0])

    t.ema.devolver(t.ema.hogar!.quitadas(ahora)[0], ahora)
    for p in [t.ema, t.cami, t.leo] { await p.sincronizar() }
    XCTAssertEqual([t.leo, t.ema, t.cami].map(desayuno), [1, 1, 1])
    // Corregir un día que ya pasó no es noticia.
    ahora = fecha(2026, 12, 29, 7)
    t.leo.quitar(t.leo.hogar!.tareas(ahora.mas(dias: -1), ahora: ahora)[0])
    await t.leo.sincronizar()
    XCTAssertEqual(salieron(t.leo), [])
    // Si se arrepiente antes de que salga, no se cuenta.
    t.leo.quitar(t.leo.hogar!.tareas(ahora, ahora: ahora)[0])
    t.leo.devolver(t.leo.hogar!.quitadas(ahora)[0], ahora)
    await t.leo.sincronizar()
    XCTAssertEqual(salieron(t.leo), [])
  }

  func testDosPersonasSumanFotosAlMismoPaseoSinPisarse() async throws {
    let t = try await conManada()
    let paseo = pasear(t.leo, fotos: [])
    await t.leo.sincronizar()
    await t.ema.sincronizar()
    servidor.sinSenal = true
    t.leo.agregarFotos([jpg], a: paseo)
    t.ema.agregarFotos([jpg], a: paseo)
    servidor.sinSenal = false
    await t.leo.sincronizar()
    await t.ema.sincronizar()
    await t.leo.sincronizar()
    XCTAssertEqual(t.leo.hogar!.fotos(de: paseo.id).count, 2)
    XCTAssertEqual(t.ema.hogar!.fotos(de: paseo.id).count, 2)
    // No más de las que caben.
    t.leo.agregarFotos(Array(repeating: jpg, count: 20), a: paseo)
    XCTAssertEqual(t.leo.hogar!.fotos(de: paseo.id).count, FotoHecho.maximas)
  }

  func testAlBorrarUnaFotoOElPaseoSeBorraEnTodasPartes() async throws {
    let t = try await conManada()
    let paseo = pasear(t.cami, fotos: [jpg, jpg])
    await t.cami.sincronizar()
    await t.ema.sincronizar()
    let ids = t.ema.hogar!.fotos(de: paseo.id).map(\.id)
    for id in ids { _ = await t.ema.foto(id) }
    t.cami.borrar(ids[0])
    await t.cami.sincronizar()
    await t.ema.sincronizar()
    XCTAssertEqual(Array(servidor.fotos.keys), [ids[1]])
    let borrada = await t.ema.foto(ids[0])
    XCTAssertNil(borrada)

    // Ema sumó una al paseo de Cami: al desmarcarlo Cami no puede borrarla, y lo hace un dueño.
    t.ema.agregarFotos([jpg], a: paseo)
    await t.ema.sincronizar()
    await t.cami.sincronizar()
    XCTAssertEqual(t.cami.hogar!.fotos(de: paseo.id).count, 2)
    t.cami.borrar(paseo.id)
    await t.cami.sincronizar()
    XCTAssertEqual(servidor.fotos.count, 1)
    await t.leo.sincronizar()
    XCTAssertEqual(servidor.fotos.count, 0)
    await t.leo.sincronizar()
    await t.ema.sincronizar()
    XCTAssertEqual(t.ema.hogar!.fotos, [])
  }

  func testUnaFotoBorradaMientrasSubiaNoQuedaEnElServidor() async throws {
    let t = try await conManada()
    let paseo = pasear(t.leo, fotos: [jpg])
    let id = t.leo.hogar!.fotos(de: paseo.id)[0].id
    servidor.alSubir = { @MainActor in t.leo.borrar(id) }
    await t.leo.sincronizar()
    XCTAssertEqual(servidor.fotos.count, 0)
    let nada = await t.leo.foto(id)
    XCTAssertNil(nada)
  }

  func testLasFotosNoSalenDelTelefonoSinManadaYSubenAlInvitar() async throws {
    let leo = telefono()
    leo.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    _ = pasear(leo, fotos: [jpg])
    await leo.sincronizar()
    XCTAssertEqual(servidor.fotos.count, 0)
    try await sumar("Ema", .dueno, leo, telefono())
    XCTAssertEqual(servidor.fotos.count, 1)
  }

  func testElPaseoEnCursoGuardaSusFotosYDescartarloLasBorra() async throws {
    let a = almacen()
    let leo = telefono(a)
    leo.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    leo.empezarPaseo()
    leo.agregarFotos([jpg, jpg])
    // Se cerró la app a medio paseo.
    let otro = telefono(a)
    let ids = otro.paseo!.fotos
    XCTAssertEqual(ids.count, 2)
    otro.quitarFotoDelPaseo(ids[0])
    XCTAssertEqual(a.fotosGuardadas(otro.hogar!.id), [ids[1]])
    otro.descartarPaseo()
    XCTAssertEqual(a.fotosGuardadas(otro.hogar!.id), [])
  }

  func testSinEspacioLasFotosEsperanYLoDemasSigue() async throws {
    let t = try await conManada()
    servidor.sinEspacio = true
    let paseo = pasear(t.leo, fotos: [jpg])
    await t.leo.sincronizar()
    XCTAssertTrue(t.leo.fotosLlenas)
    XCTAssertEqual(t.leo.conexion, .alDia)
    await t.ema.sincronizar()
    XCTAssertEqual(t.ema.hogar!.hechos.first?.id, paseo.id)
    servidor.sinEspacio = false
    await t.leo.sincronizar()
    XCTAssertFalse(t.leo.fotosLlenas)
    XCTAssertEqual(servidor.fotos.count, 1)
  }

  // MARK: Videos

  /// Más de un trozo, para que no baste con el primero.
  private let video = Data((0..<2_500_000).map { UInt8(truncatingIfNeeded: $0 / 7) })
  private func captura() -> Captura { Captura(jpg: jpg, video: archivo(video)) }
  private func leer(_ u: URL?) -> Data? { u.flatMap { try? Data(contentsOf: $0) } }

  func testUnVideoLlegaCifradoALosDemas() async throws {
    let t = try await conManada()
    _ = salieron(t.leo)
    t.cami.empezarPaseo()
    let origen = captura()
    t.cami.agregarFotos([origen, Captura(jpg: Data([9]))])
    // No queda una copia dando vueltas, y se puede ver antes de terminar el paseo.
    XCTAssertFalse(FileManager.default.fileExists(atPath: origen.video!.path))
    XCTAssertEqual(t.cami.paseo!.fotos.map(t.cami.esVideo), [true, false])
    await t.cami.sincronizar()
    await t.cami.subirVideos()
    XCTAssertEqual(servidor.fotos.count, 0)
    t.cami.terminarPaseo(pipi: false, popo: false, nota: nil)
    await t.cami.sincronizar()
    XCTAssertEqual(salieron(t.leo), ["duenos: Cami paseó a Luna | 1 foto y 1 video"])
    await t.leo.sincronizar()
    // Primero el video.
    let ids = t.leo.hogar!.fotos(de: t.leo.hogar!.hechos[0].id).map(\.id).sorted { a, _ in t.leo.esVideo(a) }
    XCTAssertEqual(ids.map(t.leo.esVideo), [true, false])
    await t.cami.subirVideos()
    XCTAssertEqual(Set(servidor.fotos.keys), Set(ids + [ids[0] + "-video"]))
    XCTAssertEqual(servidor.fotos[ids[0] + "-video"]!.datos.count, video.count + 3 * 28)
    let suyo = await t.leo.video(ids[0])
    XCTAssertEqual(leer(suyo), video)
    // Ya visto, no necesita señal. Y el de quien lo grabó sigue en su teléfono.
    servidor.sinSenal = true
    for p in [t.leo, t.cami] {
      let otra = await p.video(ids[0])
      XCTAssertEqual(leer(otra), video)
    }
    let deEma = await t.ema.video(ids[0])
    XCTAssertNil(deEma)
  }

  func testLoQueSeMarcaNoEsperaAlVideo() async throws {
    let t = try await conManada()
    t.leo.anotar(.otra, nota: nil, fotos: [captura()])
    await t.leo.sincronizar()
    var llego = false
    servidor.alSubir = { @MainActor in
      // A medio subir, algo nuevo sale igual.
      t.leo.anotar(.comida, nota: nil, fotos: [])
      await t.leo.sincronizar()
      await t.ema.sincronizar()
      llego = t.ema.hogar!.hechos.count == 2
    }
    await t.leo.subirVideos()
    XCTAssertTrue(llego)
  }

  func testAlBorrarUnVideoSeBorraEnTodasPartes() async throws {
    let t = try await conManada()
    t.cami.anotar(.otra, nota: nil, fotos: [captura()])
    await t.cami.sincronizar()
    await t.cami.subirVideos()
    XCTAssertEqual(servidor.fotos.count, 2)
    await t.ema.sincronizar()
    let id = t.ema.hogar!.fotos[0].id
    _ = await t.ema.video(id)
    t.cami.borrar(id)
    await t.cami.sincronizar()
    await t.ema.sincronizar()
    XCTAssertEqual(servidor.fotos.count, 0)
    for p in [t.cami, t.ema] {
      let nada = await p.video(id)
      XCTAssertNil(nada)
    }
  }

  func testUnVideoQueOtroBorraMientrasSubiaNoQuedaEnElServidor() async throws {
    let t = try await conManada()
    t.cami.anotar(.otra, nota: nil, fotos: [captura()])
    let otro = t.cami.hogar!.fotos[0].id
    // Primero sube la portada; esto pasa mientras sube el video.
    servidor.alSubir = { @MainActor [self] in
      servidor.alSubir = { @MainActor [self] in
        await t.leo.sincronizar()
        t.leo.borrar(otro)
        await t.leo.sincronizar()
        await t.cami.sincronizar()
        // Lo que estaba en camino alcanza a llegar después de que lo borraran.
        servidor.fotos[otro + "-video"] = (t.cami.yo!.id, Data([1]))
      }
    }
    await t.cami.sincronizar()
    await t.cami.subirVideos()
    await t.cami.sincronizar()
    XCTAssertEqual(servidor.fotos.count, 0)
  }

  func testSinEspacioParaVideosNoInsisteHastaQueSeBorreUno() async throws {
    let t = try await conManada()
    t.leo.anotar(.otra, nota: nil, fotos: [captura()])
    await t.leo.sincronizar()
    await t.leo.subirVideos()
    t.leo.anotar(.comida, nota: nil, fotos: [captura()])
    servidor.sinSenal = true
    await t.leo.sincronizar()
    await t.leo.subirVideos()
    XCTAssertFalse(t.leo.videosLlenos)
    servidor.sinSenal = false
    servidor.sinEspacio = true
    await t.leo.sincronizar()
    await t.leo.subirVideos()
    XCTAssertTrue(t.leo.videosLlenos)
    XCTAssertEqual(t.leo.conexion, .alDia)
    servidor.sinEspacio = false
    await t.leo.sincronizar()
    await t.leo.subirVideos()
    XCTAssertEqual(servidor.fotos.keys.filter { $0.hasSuffix("-video") }.count, 1)
    t.leo.borrar(t.leo.hogar!.fotos[0].id)
    await t.leo.sincronizar()
    await t.leo.subirVideos()
    XCTAssertFalse(t.leo.videosLlenos)
    XCTAssertEqual(servidor.fotos.keys.filter { $0.hasSuffix("-video") }.count, 1)
    XCTAssertEqual(servidor.fotos.count, 2)
  }

  func testDescartarElPaseoBorraSusVideos() {
    let a = almacen()
    let leo = telefono(a)
    leo.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    leo.empezarPaseo()
    leo.agregarFotos([captura(), captura()])
    let ids = leo.paseo!.fotos
    XCTAssertEqual(a.fotosGuardadas(leo.hogar!.id), ids.sorted())
    leo.quitarFotoDelPaseo(ids[0])
    XCTAssertNil(a.video(ids[0], de: leo.hogar!.id))
    XCTAssertNotNil(a.video(ids[1], de: leo.hogar!.id))
    leo.descartarPaseo()
    XCTAssertNil(a.video(ids[1], de: leo.hogar!.id))
  }

  func testUnaFotoConUnNombreRaroNoSeUsa() {
    var h = Hogar()
    h.poner(Tipo.hecho, "paseo-0001", ["clase": "paseo"])
    h.poner(Tipo.fotoHecho, "../../ajustes.json", ["hecho": "paseo-0001"])
    XCTAssertEqual(h.fotos, [])
  }

  // MARK: Novedades

  /// Lo que salió hacia los demás, como lo lee uno de sus teléfonos.
  private func salieron(_ p: Pulga) -> [String] {
    defer { servidor.avisos = [] }
    let c = Cifrado(clave: p.hogar!.enlace!.clave, hogar: p.hogar!.id)!
    return servidor.avisos.map { a in
      let r = c.abrir(a["contenido"]!, id: a["id"]!)!
      return "\(a["para"]!): \(r.texto("titulo")!) | \(r.texto("cuerpo")!)"
    }
  }

  func testLosDuenosSeEnteranDeLoImportante() async throws {
    let t = try await conManada()
    XCTAssertEqual(
      salieron(t.leo),
      [
        "duenos: Ema entró a la manada de Luna | Dueño/a",
        "duenos: Cami entró a la manada de Luna | Cuidador/a",
      ])
    ahora = fecha(2026, 12, 28, 8, 5)
    t.leo.empezarPaseo()
    ahora = ahora.minutos(20)
    t.leo.terminarPaseo(pipi: true, popo: false, nota: nil)
    await t.leo.sincronizar()
    XCTAssertEqual(salieron(t.leo), ["duenos: Leo paseó a Luna | 20 min · pipí"])
    t.leo.guardar(Tipo.peso, ["fecha": "2026-12-28", "kg": 8.4])
    await t.leo.sincronizar()
    XCTAssertEqual(salieron(t.leo), ["duenos: Luna pesa 8,4\u{a0}kg | Lo anotó Leo."])

    t.cami.marcar(t.cami.hogar!.tareas(ahora, ahora: ahora)[0])
    await t.cami.sincronizar()
    XCTAssertEqual(salieron(t.leo), ["duenos: Desayuno de Luna | Cami lo marcó a las 08:25."])
    t.cami.empezarPaseo()
    ahora = ahora.minutos(32)
    t.cami.terminarPaseo(pipi: true, popo: true, nota: nil)
    await t.cami.sincronizar()
    XCTAssertEqual(salieron(t.leo), ["duenos: Cami paseó a Luna | 32 min · pipí · popó"])

    t.ema.guardar(
      Tipo.hecho, ["clase": "otra", "titulo": "Otra", "fecha": "2026-12-28", "nota": "Vomitó"])
    t.ema.guardar(Tipo.salud, ["clase": "vacuna", "titulo": "Óctuple", "fecha": "2026-12-28"])
    await t.ema.sincronizar()
    XCTAssertEqual(
      salieron(t.leo),
      [
        "duenos: Ema anotó algo de Luna | Otra · Vomitó",
        "duenos: Vacuna de Luna | Óctuple. Lo anotó Ema.",
      ])

    // El peso que va con un antiparasitario no suena aparte.
    let s = t.ema.guardar(
      Tipo.salud, ["clase": "antiparasitario", "titulo": "Pastilla", "fecha": "2026-12-28"])!
    t.ema.guardar(Tipo.peso, ["fecha": "2026-12-28", "kg": 8.6], id: Salud(r: s).idPeso)
    await t.ema.sincronizar()
    XCTAssertEqual(salieron(t.leo), ["duenos: Antiparasitario de Luna | Pastilla. Lo anotó Ema."])
  }

  func testLaMismaComidaDosVecesLesSuenaATodos() async throws {
    let t = try await conManada()
    let servicios = ServiciosMudos()
    let vale = telefono(nil, servicios)
    try await sumar("Vale", .dueno, t.leo, vale)
    _ = salieron(t.leo)
    ahora = fecha(2026, 12, 28, 8, 2)
    t.ema.marcar(t.ema.hogar!.tareas(ahora, ahora: ahora)[0])
    ahora = fecha(2026, 12, 28, 8, 10)
    vale.marcar(vale.hogar!.tareas(ahora, ahora: ahora)[0])
    await t.ema.sincronizar()
    await vale.sincronizar()
    await t.ema.sincronizar()
    let texto = "Desayuno de Luna, dos veces | Ema lo marcó a las 08:02 y Vale a las 08:10."
    XCTAssertEqual(
      salieron(t.leo),
      [
        "duenos: Desayuno de Luna | Ema lo marcó a las 08:02.",
        "duenos: Desayuno de Luna | Vale lo marcó a las 08:10.", "todos: \(texto)",
      ])
    XCTAssertEqual(servicios.sonaron.map { "\($0.titulo) | \($0.cuerpo)" }, [texto])
  }

  func testLoDeshechoOVencidoNoSeCuenta() async throws {
    let t = try await conManada()
    _ = salieron(t.leo)
    ahora = fecha(2026, 12, 28, 8, 5)
    t.cami.marcar(t.cami.hogar!.tareas(ahora, ahora: ahora)[0])
    t.cami.borrar(t.cami.hogar!.hechos[0].id)
    await t.cami.sincronizar()
    XCTAssertEqual(salieron(t.leo), [])
    servidor.sinSenal = true
    t.cami.marcar(t.cami.hogar!.tareas(ahora, ahora: ahora)[0])
    await t.cami.sincronizar()
    ahora = ahora.minutos(13 * 60)
    servidor.sinSenal = false
    await t.cami.sincronizar()
    XCTAssertEqual(salieron(t.leo), [])
    XCTAssertEqual(t.cami.hogar!.novedades, [])
  }

  func testRegistraADondeAvisarleUnaVez() async throws {
    let t = try await conManada()
    t.ema.destino = ("ios", "abc")
    await t.ema.sincronizar()
    XCTAssertEqual(servidor.telefonos, [t.ema.yo!.id: "abc"])
    let antes = servidor.pedidos
    await t.ema.sincronizar()
    XCTAssertEqual(servidor.pedidos, antes + 1)
  }

  // MARK: Ficha

  func testLaFichaSeMandaSeCorrigeYSeBorra() async {
    let a = almacen()
    let p = telefono(a)
    p.crearHogar(
      mascota: ["nombre": "Luna", "especie": "Perro"], miNombre: "Leo", compartirFicha: true)
    await p.sincronizar()
    XCTAssertEqual(servidor.fichas.values.map { $0["especie"] as! String }, ["perro"])
    XCTAssertFalse("\(servidor.fichas)".contains("Luna"))
    let antes = servidor.pedidos
    await p.sincronizar()
    XCTAssertEqual(servidor.pedidos, antes, "si no cambió no se vuelve a mandar")
    p.guardar(Tipo.peso, ["fecha": "2026-12-28", "kg": 8.4])
    await p.sincronizar()
    XCTAssertEqual((servidor.fichas.values.first?["pesos"] as? [Any])?.count, 1)

    // Apagada sin señal y con la app cerrada, se borra igual después.
    servidor.sinSenal = true
    p.compartirFicha(false)
    await p.sincronizar()
    servidor.sinSenal = false
    await telefono(a).sincronizar()
    XCTAssertTrue(servidor.fichas.isEmpty)
  }

  func testEntreDuenosHayUnaSolaFichaYCualquieraLaApaga() async throws {
    let t = try await conManada()
    XCTAssertTrue(servidor.fichas.isEmpty)
    t.leo.compartirFicha(true)
    for p in [t.leo, t.ema, t.cami] { await p.sincronizar() }
    XCTAssertEqual(servidor.fichas.count, 1)
    t.cami.compartirFicha(false)
    XCTAssertNotNil(t.cami.hogar!.secretoFicha, "quien cuida no decide")
    t.ema.compartirFicha(false)
    await t.ema.sincronizar()
    XCTAssertTrue(servidor.fichas.isEmpty)
    // Otro cambio desde un teléfono que ya se puso al día no la revive.
    await t.leo.sincronizar()
    t.leo.guardar(Tipo.peso, ["fecha": "2026-12-28", "kg": 9])
    await t.leo.sincronizar()
    XCTAssertTrue(servidor.fichas.isEmpty)
  }

  func testQuitarLaMascotaBorraSuFichaSiNadieMasLaTiene() async throws {
    let p = telefono()
    p.crearHogar(mascota: ["nombre": "Mora"], miNombre: "Leo", compartirFicha: true)
    await p.sincronizar()
    p.olvidar(p.hogar!)
    await p.sincronizar()
    XCTAssertTrue(servidor.fichas.isEmpty)
  }

  func testNadaSaleDelTelefonoHastaInvitar() async {
    let p = telefono()
    p.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    await p.sincronizar()
    XCTAssertEqual(servidor.pedidos, 0)
  }

  func testLaInvitacionDejaACadaUnoConSuIdentidad() async throws {
    let t = try await conManada()
    XCTAssertEqual(t.ema.yo?.nombre, "Ema")
    XCTAssertTrue(t.ema.soyDueno)
    XCTAssertEqual(t.cami.yo?.nombre, "Cami")
    XCTAssertFalse(t.cami.puedo(Tipo.rutina))
    XCTAssertEqual(t.cami.hogar?.rutinas.count, 1)
  }

  func testElServidorNoVeNingunDato() async throws {
    _ = try await conManada()
    for f in servidor.filas {
      let crudo = String(decoding: Data(base64Encoded: f.contenido)!, as: UTF8.self)
      for dato in ["Luna", "Ema", "Desayuno"] { XCTAssertFalse(crudo.contains(dato)) }
    }
    XCTAssertFalse(servidor.filas.isEmpty)
  }

  func testLoQueMarcaUnoLeLlegaATodos() async throws {
    let t = try await conManada()
    ahora = fecha(2026, 12, 28, 8, 5)
    t.cami.marcar(t.cami.hogar!.tareas(ahora, ahora: ahora)[0])
    for p in [t.cami, t.leo, t.ema] { await p.sincronizar() }
    for p in [t.leo, t.ema] {
      XCTAssertEqual(p.hogar!.tareas(ahora, ahora: ahora)[0].estado, .hecho)
      XCTAssertTrue(p.hogar!.detalle(p.hogar!.hechos[0]).contains("Cami"))
    }
  }

  func testSinSenalSeGuardaYSeMandaDespues() async throws {
    let t = try await conManada()
    let disco = almacen()
    let vale = telefono(disco)
    try await sumar("Vale", .dueno, t.leo, vale)
    servidor.sinSenal = true
    vale.guardar(Tipo.peso, ["kg": 12, "fecha": "2026-12-28"])
    await vale.sincronizar()
    XCTAssertEqual(vale.conexion, .sinConexion)
    XCTAssertEqual(vale.hogar!.pesos.count, 1)
    // Ni cerrar la app lo pierde.
    let despues = telefono(disco)
    XCTAssertEqual(despues.hogar!.pendientes.count, 1)
    servidor.sinSenal = false
    await despues.sincronizar()
    await t.leo.sincronizar()
    XCTAssertEqual(despues.conexion, .alDia)
    XCTAssertTrue(despues.hogar!.pendientes.isEmpty)
    XCTAssertEqual(t.leo.hogar!.pesos.count, 1)
  }

  func testSiSeCortaLaRespuestaNadaSePierdeNiSeRepite() async throws {
    let t = try await conManada()
    t.leo.guardar(Tipo.peso, ["kg": 12, "fecha": "2026-12-28"])
    servidor.cortarRespuesta = true
    await t.leo.sincronizar()
    XCTAssertEqual(t.leo.hogar!.pendientes.count, 1)
    await t.leo.sincronizar()
    await t.ema.sincronizar()
    XCTAssertEqual(t.ema.hogar!.pesos.count, 1)
    XCTAssertEqual(t.ema.hogar!.foto, t.leo.hogar!.foto)

    // Lo mismo al entrar: el enlace no queda perdido.
    let r = t.leo.guardar(Tipo.persona, ["nombre": "Vale", "rol": "dueno"])!
    let i = try await t.leo.invitar(Persona(r: r))
    let vale = telefono()
    servidor.cortarRespuesta = true
    await falla("No hay conexión") { try await vale.entrar(i) }
    try await vale.entrar(i)
    XCTAssertEqual(vale.yo?.nombre, "Vale")
  }

  func testLoQueCambiaMientrasSubeSigueSuCamino() async throws {
    let t = try await conManada()
    let id = t.leo.guardar(Tipo.peso, ["kg": 12, "fecha": "2026-12-28"])!.id
    servidor.alSincronizar = { @MainActor in t.leo.guardar(Tipo.peso, ["kg": 13], id: id) }
    await t.leo.sincronizar()
    await t.ema.sincronizar()
    XCTAssertEqual(t.ema.hogar!.pesos.map(\.kg), [13])
    XCTAssertTrue(t.leo.hogar!.pendientes.isEmpty)
  }

  func testUnCuidadorNoInvitaNiCambiaLoQueNoEsSuyoNiRecibeFotos() async throws {
    let t = try await conManada()
    await falla("No se pudo") { _ = try await t.cami.invitar(t.cami.yo!) }
    t.cami.guardar(Tipo.mascota, ["nombre": "Otra"], id: t.cami.hogar!.mascota!.id)
    t.cami.guardar(Tipo.persona, ["rol": "dueno"], id: t.cami.yo!.id)
    t.leo.guardar(Tipo.foto, ["jpg": "x"], id: "foto-0001")
    for p in [t.cami, t.leo, t.ema, t.cami] { await p.sincronizar() }
    for p in [t.leo, t.ema] {
      XCTAssertEqual(p.hogar?.mascota?.nombre, "Luna")
      XCTAssertEqual(p.hogar?.personas.first { $0.nombre == "Cami" }?.rol, .cuidador)
    }
    XCTAssertNotNil(t.ema.hogar!["foto-0001"])
    XCTAssertNil(t.cami.hogar!["foto-0001"])
  }

  func testAlSacarAAlguienDejaDeRecibir() async throws {
    let t = try await conManada()
    servidor.sinSenal = true
    t.leo.borrar(t.cami.yo!.id)
    await t.leo.sincronizar()
    servidor.sinSenal = false
    await t.leo.sincronizar()
    await t.cami.sincronizar()
    XCTAssertEqual(t.cami.hogar?.enlace?.fuera, true)
    XCTAssertEqual(t.leo.hogar?.personas.count, 2)
    XCTAssertEqual(t.ema.hogar?.enlace?.fuera, false)
    // Y puede volver con otra invitación.
    try await sumar("Cami", .cuidador, t.leo, t.cami)
    XCTAssertEqual(t.cami.yo?.nombre, "Cami")
    XCTAssertEqual(t.cami.hogares.count, 1)
  }

  private func persona(_ nombre: String, _ p: Pulga) -> Persona {
    p.hogar!.personas.first { $0.nombre == nombre }!
  }
  private func cambiarRol(_ nombre: String, _ rol: Rol, _ p: Pulga) {
    p.guardar(Tipo.persona, ["rol": .texto(rol.rawValue)], id: persona(nombre, p).id)
  }
  private func documentos(_ p: Pulga) -> Int { p.hogar!.todos.filter { $0.tipo == Tipo.foto }.count }

  func testUnDuenoCambiaElRolDeAlguienYValeEnTodosLosTelefonos() async throws {
    let t = try await conManada()
    t.leo.guardar(Tipo.foto, ["jpg": "carnet"])
    await t.leo.sincronizar()
    await t.cami.sincronizar()
    XCTAssertEqual(documentos(t.cami), 0)

    cambiarRol("Cami", .dueno, t.leo)
    await t.leo.sincronizar()
    await t.cami.sincronizar()
    XCTAssertTrue(t.cami.soyDueno)
    // Le llega lo que antes no podía ver, y lo que cambia vale para los demás.
    XCTAssertEqual(documentos(t.cami), 1)
    t.cami.guardar(Tipo.rutina, ["titulo": "Brunch"], id: t.cami.hogar!.rutinas[0].id)
    await t.cami.sincronizar()
    await t.ema.sincronizar()
    XCTAssertEqual(t.ema.hogar!.rutinas[0].titulo, "Brunch")

    cambiarRol("Cami", .cuidador, t.ema)
    await t.ema.sincronizar()
    await t.cami.sincronizar()
    XCTAssertFalse(t.cami.soyDueno)
    XCTAssertEqual(documentos(t.cami), 0)
    t.cami.guardar(Tipo.rutina, ["titulo": "Once"], id: t.cami.hogar!.rutinas[0].id)
    await t.cami.sincronizar()
    await t.ema.sincronizar()
    XCTAssertEqual(t.ema.hogar!.rutinas[0].titulo, "Brunch")
  }

  func testElRolNuevoLlegaAlServidorAntesQueALosTelefonos() async throws {
    let (a, cami) = (almacen(), telefono())
    let leo = telefono(a)
    leo.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    try await sumar("Cami", .cuidador, leo, cami)
    servidor.sinSenal = true
    cambiarRol("Cami", .dueno, leo)
    await leo.sincronizar()
    // Sigue anotado aunque se cierre la app.
    let otro = telefono(a)
    servidor.sinSenal = false
    let id = persona("Cami", otro).id
    var rol: String?
    servidor.alSincronizar = { [servidor] in
      rol = servidor.miembros.values.first { $0.persona == id }?.rol
    }
    await otro.sincronizar()
    XCTAssertEqual(rol, "dueno")
    await cami.sincronizar()
    XCTAssertTrue(cami.soyDueno)
  }

  func testQuienTodaviaNoEntraLoHaceConSuRolNuevo() async throws {
    let t = try await conManada()
    let r = t.leo.guardar(Tipo.persona, ["nombre": "Vale", "rol": "cuidador"])!
    let i = try await t.leo.invitar(Persona(r: r))
    cambiarRol("Vale", .veterinaria, t.leo)
    await t.leo.sincronizar()
    let vale = telefono()
    try await vale.entrar(i)
    XCTAssertEqual(vale.yo?.rol, .veterinaria)
    XCTAssertEqual(servidor.miembros.values.first { $0.persona == r.id }?.rol, "veterinaria")
  }

  func testQuienFueSacadoEInvitadoDeNuevoEntraAunqueSuTelefonoNoLoSepa() async throws {
    let t = try await conManada()
    t.leo.borrar(persona("Cami", t.leo).id)
    await t.leo.sincronizar()
    try await sumar("Cami", .dueno, t.leo, t.cami)
    XCTAssertTrue(t.cami.soyDueno)
  }

  func testNadieUsaPorErrorLaInvitacionDeOtro() async throws {
    let t = try await conManada()
    let r = t.leo.guardar(Tipo.persona, ["nombre": "Vale", "rol": "dueno"])!
    let i = try await t.leo.invitar(Persona(r: r))
    await falla("es para otra persona") { try await t.leo.entrar(i) }
    let vale = telefono()
    try await vale.entrar(i)
    await falla("ya se usó") { try await telefono().entrar(i) }
  }

  func testElPaseoSobreviveACerrarLaApp() {
    let a = almacen()
    let antes = telefono(a)
    antes.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    antes.empezarPaseo()
    ahora = ahora.minutos(34)

    let servicios = ServiciosMudos()
    let despues = telefono(a, servicios)
    XCTAssertTrue(servicios.enPaseo)
    XCTAssertEqual(despues.yo?.nombre, "Leo")
    despues.terminarPaseo(pipi: true, popo: false, nota: nil)
    let h = despues.hogar!.hechos[0]
    XCTAssertEqual(despues.hogar!.detalle(h), "07:00 · Leo · 34 min · pipí")
    XCTAssertFalse(servicios.enPaseo)
    XCTAssertNil(telefono(a).paseo)
  }

  func testEditarConservaLoQueEstaVersionNoConoce() {
    let p = telefono()
    p.crearHogar(mascota: ["nombre": "Luna", "del-futuro": 7], miNombre: "Leo")
    p.guardar(Tipo.mascota, ["nombre": "Luna", "chip": "1"], id: p.hogar!.mascota!.id)
    XCTAssertEqual(p.hogar!.mascota!.r.datos["del-futuro"], 7)
    p.guardar(Tipo.mascota, ["chip": nil], id: p.hogar!.mascota!.id)
    XCTAssertNil(p.hogar!.mascota!.chip)
  }

  func testQuitarUnaMascotaLaBorraDelTelefono() {
    let a = almacen()
    let p = telefono(a)
    p.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    p.crearHogar(mascota: ["nombre": "Mora"], miNombre: "Leo")
    XCTAssertEqual(p.hogar?.mascota?.nombre, "Mora")
    p.olvidar(p.hogar!)
    XCTAssertEqual(p.hogar?.mascota?.nombre, "Luna")
    XCTAssertEqual(telefono(a).hogares.count, 1)
  }

  func testAvisaSiNoPudoGuardar() {
    // Una carpeta que no se puede crear: su "padre" es un archivo.
    let a = almacen()
    try? Data().write(to: a.carpeta)
    let p = telefono(a)
    p.crearHogar(mascota: ["nombre": "Luna"], miNombre: "Leo")
    XCTAssertNotNil(p.falla)
  }
}
