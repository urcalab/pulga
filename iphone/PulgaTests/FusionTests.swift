import XCTest

@testable import Pulga

final class FusionTests: XCTestCase {
  private let t0 = fecha(2026, 12, 28, 8)

  func testDosTelefonosQueMarcanCosasDistintasQuedanConLasDos() {
    var leo = Hogar("hogar-0001")
    leo.poner(Tipo.mascota, "m", ["nombre": "Luna"])
    var ema = leo
    leo.poner(Tipo.hecho, nil, ["clase": "comida"], "A", t0.minutos(1))
    ema.poner(Tipo.hecho, nil, ["clase": "paseo"], "B", t0.minutos(2))
    let antes = leo
    leo.fusionar(ema.todos)
    ema.fusionar(antes.todos)
    XCTAssertEqual(leo.hechos.count, 2)
    XCTAssertEqual(leo.foto, ema.foto)
  }

  func testSiEditanLoMismoGanaLoUltimo() {
    var a = Hogar("hogar-0001")
    a.poner(Tipo.mascota, "m", ["nombre": "Luna"])
    var b = a
    a.poner(Tipo.mascota, "m", ["nombre": "Luna", "chip": "1"], "A", t0.minutos(1))
    b.poner(Tipo.mascota, "m", ["nombre": "Luna", "chip": "2"], "B", t0.minutos(5))
    let a2 = a
    a.fusionar(b.todos)
    b.fusionar(a2.todos)
    XCTAssertEqual(a.mascota?.chip, "2")
    XCTAssertEqual(a.foto, b.foto)
  }

  func testSePuedeCorregirLoDeUnTelefonoConLaHoraAdelantada() {
    var otro = Hogar("hogar-0001")
    otro.poner(Tipo.mascota, "m", ["nombre": "Frutila"], "B", fecha(2031, 1, 1))
    var h = otro
    h.poner(Tipo.mascota, "m", ["nombre": "Luna"], "A", t0)
    otro.fusionar(h.todos)
    XCTAssertEqual(otro.mascota?.nombre, "Luna")
  }

  func testLoBorradoNoReviveConUnaCopiaVieja() {
    var h = Hogar("hogar-0001")
    h.poner(Tipo.peso, "p", ["kg": 12])
    let viejo = h
    h.borrar("p", equipo: "A", ahora: t0.minutos(1))
    h.fusionar(viejo.todos)
    XCTAssertTrue(h.pesos.isEmpty)
  }

  func testCualquierOrdenLlegaALoMismo() {
    var azar = SystemRandomNumberGenerator()
    for ronda in 0..<200 {
      var equipos = (0..<4).map { _ in Hogar("hogar-0001") }
      for _ in 0..<40 {
        let i = Int.random(in: 0..<4, using: &azar)
        let id = "r\(Int.random(in: 0..<8))"
        let ahora = t0.minutos(Int.random(in: 0..<30))
        if Int.random(in: 0..<5) == 0 {
          equipos[i].borrar(id, equipo: "E\(i)", ahora: ahora)
        } else {
          equipos[i].poner(Tipo.peso, id, ["kg": .entero(.random(in: 0..<99))], "E\(i)", ahora)
        }
        if Int.random(in: 0..<4) == 0 {
          let de = equipos[i].todos
          equipos[Int.random(in: 0..<4)].fusionar(de)
        }
      }
      let resultados = (0..<4).map { _ in
        var destino = Hogar("hogar-0001")
        for e in (equipos + [equipos.randomElement()!]).shuffled() { destino.fusionar(e.todos) }
        return destino.foto
      }
      XCTAssertTrue(resultados.allSatisfy { $0 == resultados[0] }, "ronda \(ronda)")
    }
  }

  // MARK: Roles

  private var casa: Hogar {
    var h = Hogar("hogar-0001")
    h.poner(Tipo.mascota, "m", ["nombre": "Luna", "alergias": "Pollo"])
    h.poner(Tipo.persona, "leo", ["nombre": "Leo", "rol": "dueno"])
    h.poner(Tipo.persona, "cami", ["nombre": "Cami", "rol": "cuidador"])
    h.poner(Tipo.hecho, "h-leo", ["clase": "comida", "persona": "leo", "fecha": "2026-12-28"])
    return h
  }

  func testElCuidadorSoloMarcaYDeshaceLoSuyo() {
    var casa = casa
    var cami = casa
    cami.poner(Tipo.hecho, "h1", ["clase": "paseo", "persona": "cami"], "C", t0.minutos(1))
    cami.poner(Tipo.hecho, "h2", ["clase": "comida", "persona": "cami"], "C", t0.minutos(1))
    cami.poner(Tipo.mascota, "m", ["nombre": "Luna"], "C", t0.minutos(2))
    cami.poner(Tipo.persona, "cami", ["nombre": "Cami", "rol": "dueno"], "C", t0.minutos(2))
    cami.borrar("h-leo", equipo: "C", ahora: t0.minutos(3))
    let r = casa.fusionar(cami.todos, autor: ("cami", .cuidador))
    XCTAssertEqual(Set(casa.hechos.map(\.id)), ["h1", "h2", "h-leo"])
    XCTAssertEqual(casa.mascota?.alergias, "Pollo")
    XCTAssertEqual(casa.persona("cami")?.rol, .cuidador)
    XCTAssertEqual(r.rechazados, 3)

    cami.borrar("h2", equipo: "C", ahora: t0.minutos(4))
    casa.fusionar(cami.todos, autor: ("cami", .cuidador))
    XCTAssertFalse(casa.hechos.contains { $0.id == "h2" })
  }

  func testCadaQuienPoneSuFotoYNoLaDeOtro() {
    var casa = casa
    let (leo, yo) = (casa.persona("leo")!, casa.persona("cami")!)
    casa.poner(Tipo.cara, leo.idCara, ["persona": "leo", "jpg": "leo"])
    var cami = casa
    cami.poner(Tipo.cara, yo.idCara, ["persona": "cami", "jpg": "cami"], "C", t0.minutos(1))
    cami.poner(Tipo.cara, leo.idCara, ["persona": "cami", "jpg": "otra"], "C", t0.minutos(1))
    cami.poner(Tipo.manada, Hogar.idFotoManada, ["jpg": "todos"], "C", t0.minutos(1))
    XCTAssertNil(cami.cara(leo))
    XCTAssertEqual(casa.fusionar(cami.todos, autor: ("cami", .cuidador)).rechazados, 2)
    XCTAssertEqual(casa.cara(yo), "cami")
    XCTAssertEqual(casa.cara(leo), "leo")
    XCTAssertNil(casa.fotoManada)
  }

  func testLaVeterinariaEditaLaFichaPeroNoLaRutinaNiLaManada() {
    var casa = casa
    var vet = casa
    vet.poner(Tipo.mascota, "m", ["nombre": "Luna", "alergias": "Trigo"], "V", t0.minutos(1))
    vet.poner(Tipo.salud, "s", ["clase": "vacuna"], "V", t0.minutos(1))
    vet.poner(Tipo.rutina, "r", ["clase": "comida"], "V", t0.minutos(1))
    vet.borrar("leo", equipo: "V", ahora: t0.minutos(1))
    vet.borrar("h-leo", equipo: "V", ahora: t0.minutos(1))
    let r = casa.fusionar(vet.todos, autor: ("vet", .veterinaria))
    XCTAssertEqual(casa.mascota?.alergias, "Trigo")
    XCTAssertEqual(casa.salud.count, 1)
    XCTAssertEqual(r.rechazados, 3)
  }

  func testUnRolDesconocidoRecibeElPermisoMinimo() {
    XCTAssertEqual(Rol("familia"), .dueno)
    XCTAssertEqual(Rol(nil), .dueno)
    XCTAssertEqual(Rol("del-futuro"), .cuidador)
  }
}

/// Lo mismo que Android. Ver ejemplos/README.md.
final class EjemplosTests: XCTestCase {
  private func json(_ nombre: String) throws -> [String: Any] {
    let url = try XCTUnwrap(
      Bundle(for: Self.self).url(forResource: nombre, withExtension: nil), "falta \(nombre)")
    return try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
  }

  private func registros(_ lista: Any?) throws -> [Registro] {
    try XCTUnwrap(lista as? [Any]).map { try XCTUnwrap(Registro(json: $0)) }
  }

  func testUnaFotoCifradaPorFueraSeLeeIgual() throws {
    let e = try json("cifrado.json")
    let f = try XCTUnwrap(e["foto"] as? [String: String])
    let c = try XCTUnwrap(Cifrado(clave: e["clave"] as! String, hogar: e["hogar"] as! String))
    let (id, jpg) = (f["id"]!, Data(base64Encoded: f["jpg"]!)!)
    XCTAssertEqual(c.abrirFoto(Data(base64Encoded: f["contenido"]!)!, id: id), jpg)
    XCTAssertEqual(c.abrirFoto(try c.cerrarFoto(jpg, id: id), id: id), jpg)
    // Ni con otro nombre ni cambiada.
    XCTAssertNil(c.abrirFoto(try c.cerrarFoto(jpg, id: id), id: "otra-foto"))
    XCTAssertNil(c.abrirFoto(Data([1, 2, 3]), id: id))
  }

  func testUnVideoCifradoPorFueraSeLeeIgual() throws {
    let e = try json("cifrado.json")
    let v = try XCTUnwrap(e["video"] as? [String: Any])
    let c = try XCTUnwrap(Cifrado(clave: e["clave"] as! String, hogar: e["hogar"] as! String))
    let (id, mp4) = (v["id"] as! String, Data(base64Encoded: v["mp4"] as! String)!)
    let salida = archivo(Data())
    func abrir(_ d: Data, _ id: String) -> Data? {
      (try? c.abrirVideo(archivo(d), en: salida, id: id)).flatMap { try? Data(contentsOf: salida) }
    }
    func cerrar(_ d: Data) throws -> Data {
      try c.cerrarVideo(archivo(d), en: salida, id: id)
      return try Data(contentsOf: salida)
    }
    XCTAssertEqual(abrir(Data(base64Encoded: v["contenido"] as! String)!, id), mp4)
    XCTAssertNil(abrir(try cerrar(mp4), "otro-video"))
    XCTAssertNil(abrir(Data(), id))

    // De varios trozos: completo sí; sin el último, desordenado o cambiado, no.
    let trozo = v["trozo"] as! Int
    let largo = Data((0..<trozo * 2 + 5).map { UInt8(truncatingIfNeeded: $0 / 3) })
    let cerrado = try cerrar(largo)
    XCTAssertEqual(cerrado.count, largo.count + 3 * 28)
    XCTAssertEqual(abrir(cerrado, id), largo)
    let uno = trozo + 28
    XCTAssertNil(abrir(cerrado.prefix(uno * 2), id))
    XCTAssertNil(abrir(cerrado[uno..<uno * 2] + cerrado.prefix(uno) + cerrado.suffix(33), id))
  }

  func testEntiendeLoCifradoYElEnlace() throws {
    let e = try json("cifrado.json")
    func t(_ campo: String) -> String { e[campo] as! String }
    let c = try XCTUnwrap(Cifrado(clave: t("clave"), hogar: t("hogar")))
    let r = try XCTUnwrap(Registro(json: e["registro"]!))
    XCTAssertEqual(c.abrir(t("contenido"), id: t("id")), r)
    XCTAssertEqual(c.abrir(try c.cerrar(r), id: r.id), r)
    XCTAssertNotEqual(try c.cerrar(r), try c.cerrar(r))
    // Ni otro id, ni otro hogar, ni otra clave, ni un contenido cambiado.
    XCTAssertNil(c.abrir(t("contenido"), id: "otro"))
    XCTAssertNil(Cifrado(clave: t("clave"), hogar: "otro")!.abrir(t("contenido"), id: t("id")))
    XCTAssertNil(Cifrado(clave: Secreto.nuevo(), hogar: t("hogar"))!.abrir(t("contenido"), id: t("id")))
    XCTAssertNil(c.abrir("AAAA" + t("contenido").dropFirst(4).dropLast(8) + "AAAAAAA=", id: t("id")))

    let i = Invitacion(hogar: t("hogar"), codigo: t("codigo"), clave: t("clave"))
    XCTAssertEqual(i.url.absoluteString, t("enlace"))
    XCTAssertEqual(Invitacion("Hola! Entra aquí: \(t("enlace")) 🐾"), i)
    XCTAssertEqual(
      Invitacion(t("enlace").replacingOccurrences(of: "https://pulga.urcalab.com/i", with: "pulga://i")), i)
    XCTAssertNil(Invitacion(String(t("enlace").dropLast())))
    XCTAssertNil(Invitacion(t("enlace").replacingOccurrences(of: "urcalab", with: "otro")))
  }

  func testLaFichaNoLlevaNadaQueDigaDeQuienEs() throws {
    let caso = try json("ficha.json")
    var h = Hogar("hogar-0001")
    h.fusionar(try registros(caso["registros"]))
    XCTAssertEqual(try XCTUnwrap(h.ficha()) as NSDictionary, caso["ficha"] as? NSDictionary)
    XCTAssertGreaterThan(Catalogo.razas("Gato").count, 10)
  }

  func testEnUnConflictoGanaLoMismoQueEnAndroid() throws {
    let caso = try json("fusion.json")
    let (a, b) = (try registros(caso["a"]), try registros(caso["b"]))
    for (uno, otro) in [(a, b), (b, a)] {
      var h = Hogar("hogar-0001")
      h.fusionar(uno)
      h.fusionar(otro)
      XCTAssertEqual(
        Dictionary(uniqueKeysWithValues: h.todos.map { ($0.id, "\($0.marca)") }),
        caso["ganan"] as? [String: String])
    }
  }
}
