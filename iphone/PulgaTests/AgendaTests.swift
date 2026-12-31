import XCTest

@testable import Pulga

final class AgendaTests: XCTestCase {
  /// Lunes.
  private let hoy = fecha(2026, 12, 28)
  private func a(_ h: Int, _ m: Int = 0) -> Date { fecha(2026, 12, 28, h, m) }

  private var casa: Hogar {
    var h = Hogar("hogar-0001")
    h.poner(Tipo.mascota, "m", ["nombre": "Luna"])
    h.poner(Tipo.persona, "leo", ["nombre": "Leo", "rol": "dueno"])
    h.poner(Tipo.persona, "ema", ["nombre": "Ema", "rol": "dueno"])
    h.poner(Tipo.persona, "cami", ["nombre": "Cami", "rol": "cuidador"])
    h.poner(
      Tipo.rutina, "desayuno", ["clase": "comida", "titulo": "Desayuno", "hora": "08:00"])
    h.poner(
      Tipo.rutina, "paseo",
      [
        "clase": "paseo", "titulo": "Paseo", "hora": "19:00", "dias": .lista([1, 2, 3, 4, 5]),
        "turnos": .mapa(["1": "ema", "2": "leo"]),
      ])
    return h
  }

  private func marcar(
    _ h: inout Hogar, _ rutina: String, _ persona: String, _ clase: String = "comida",
    _ cuando: Date? = nil
  ) {
    let c = cuando ?? a(8, 5)
    h.poner(
      Tipo.hecho, nil,
      [
        "clase": .texto(clase), "rutina": .texto(rutina), "persona": .texto(persona),
        "fecha": .texto(c.iso), "inicio": .entero(c.ms),
      ])
  }

  func testEstadosDelDia() {
    var h = casa
    func de(_ ahora: Date) -> Estado { h.tareas(hoy, ahora: ahora)[0].estado }
    XCTAssertEqual(de(a(7)), .pendiente)
    XCTAssertEqual(de(a(8, 20)), .pendiente)
    XCTAssertEqual(de(a(8, 31)), .atrasado)
    marcar(&h, "desayuno", "leo")
    XCTAssertEqual(h.tareas(hoy, ahora: a(12))[0].estado, .hecho)
  }

  func testAvisaSiDosPersonasDieronLaMismaComida() {
    var h = casa
    func veces() -> [Int] { h.feed(ahora: a(20), dias: 1).dias[0].publicaciones.map(\.veces) }
    marcar(&h, "desayuno", "leo")
    XCTAssertEqual(veces(), [1])
    // Lo avisa la última, que es la que está de más.
    marcar(&h, "desayuno", "ema", "comida", a(8, 40))
    XCTAssertEqual(veces(), [2, 1])
    // Dos paseos son dos paseos.
    marcar(&h, "paseo", "leo", "paseo", a(18))
    marcar(&h, "paseo", "ema", "paseo", a(19))
    XCTAssertEqual(veces(), [1, 1, 2, 1])
  }

  func testLoHechoVaPorDiaYLoUltimoPrimero() {
    var h = casa
    marcar(&h, "desayuno", "leo")
    marcar(&h, "paseo", "ema", "paseo", a(19))
    marcar(&h, "desayuno", "ema", "comida", fecha(2026, 12, 26, 8))
    marcar(&h, "desayuno", "ema", "comida", fecha(2026, 11, 2, 8))
    marcar(&h, "desayuno", "ema", "comida", fecha(2026, 11, 1, 8))
    h.poner(Tipo.fotoHecho, "foto-0001", ["hecho": .texto(h.hechos[0].id), "persona": "ema"])

    let feed = h.feed(ahora: a(20), dias: 9)
    XCTAssertEqual(
      feed.dias.map(\.id),
      ["2026-12-28", "2026-12-27", "2026-12-26", "2026-12-25", "2026-12-24", "2026-12-23",
        "2026-12-22", "2026-12-21", "2026-11-02"])
    XCTAssertEqual(feed.dias[0].publicaciones.map(\.hecho.rutina), ["paseo", "desayuno"])
    XCTAssertEqual(feed.dias[0].publicaciones.map(\.fotos), [["foto-0001"], []])
    // Lo pendiente de hoy va arriba, y lo de hace más de una semana ya no se reclama.
    XCTAssertEqual(feed.dias[0].sinMarcar.count, 0)
    XCTAssertEqual(feed.dias[1].sinMarcar.map(\.id), ["desayuno"])
    XCTAssertEqual(feed.dias[2].sinMarcar.count, 0)
    XCTAssertEqual(feed.dias[8].sinMarcar.count, 0)
    XCTAssertTrue(feed.hayMas)
    XCTAssertFalse(h.feed(ahora: a(20), dias: 10).hayMas)
    XCTAssertEqual(h.feed(ahora: a(20), dias: 10).dias.count, 10)
  }

  func testSalirAPasearCumpleElPaseoMasCercano() {
    var h = casa
    h.poner(Tipo.rutina, "manana", ["clase": "paseo", "titulo": "Paseo", "hora": "08:30"])
    func toca(_ ahora: Date) -> String? { h.paseoQueToca(ahora: ahora)?.id }
    XCTAssertEqual(toca(a(7)), "manana")
    XCTAssertEqual(toca(a(10, 30)), "manana")
    XCTAssertNil(toca(a(14)))
    XCTAssertEqual(toca(a(17, 5)), "paseo")
    marcar(&h, "manana", "leo", "paseo", a(8))
    XCTAssertNil(toca(a(9)))
  }

  func testRespetaDiasTurnosYFechaDeInicio() {
    var h = casa
    XCTAssertEqual(h.tareas(hoy, ahora: a(7)).last?.responsable?.nombre, "Ema")
    XCTAssertEqual(h.tareas(hoy.mas(dias: 5), ahora: a(7)).map(\.id), ["desayuno"])
    h.poner(Tipo.rutina, "cena", ["clase": "comida", "hora": "20:00", "desde": "2026-12-29"])
    XCTAssertEqual(h.tareas(hoy, ahora: a(7)).count, 2)
    XCTAssertEqual(h.tareas(hoy.mas(dias: 1), ahora: a(7)).count, 3)
  }

  func testUnHorarioCuyaHoraYaPasoSeVeHoySinReclamarse() {
    var h = casa
    marcar(&h, "desayuno", "leo")
    let ahora = a(13, 14)
    h.poner(
      Tipo.rutina, "almuerzo",
      ["clase": "comida", "titulo": "Almuerzo", "hora": "13:00", "desde": .texto(primerDia("13:00", ahora))])
    let t = h.tareas(hoy, ahora: ahora)
    XCTAssertEqual(t.map(\.id), ["desayuno", "almuerzo", "paseo"])
    XCTAssertEqual(t.map(\.yaPaso), [false, true, false])
    XCTAssertEqual(h.tareas(hoy, ahora: a(18))[1].estado, .pendiente)
    XCTAssertEqual(h.proxima(ahora: ahora)?.id, "paseo")
    XCTAssertFalse(
      Aviso.planear([(h, "leo")], ahora: ahora).contains { $0.titulo == "Almuerzo sin marcar" && $0.cuando < a(23) })
    XCTAssertEqual(h.tareas(hoy.mas(dias: -1), ahora: ahora).map(\.id), ["desayuno"])
    marcar(&h, "almuerzo", "leo", "comida", ahora)
    XCTAssertEqual(h.tareas(hoy, ahora: ahora)[1].estado, .hecho)
    let manana = hoy.mas(dias: 1).con(hora: "14:00")
    XCTAssertEqual(h.tareas(manana, ahora: manana)[1].estado, .atrasado)
  }

  func testCambiarLaHoraNoEscondeLoQueYaSeMarco() {
    var h = casa
    marcar(&h, "desayuno", "leo")
    h.poner(
      Tipo.rutina, "desayuno",
      ["clase": "comida", "titulo": "Desayuno", "hora": "08:30", "dias": .lista([2]), "desde": "2026-12-29"])
    XCTAssertEqual(h.tareas(hoy, ahora: a(13)).first?.estado, .hecho)
    XCTAssertEqual(h.tareas(hoy, ahora: fecha(2026, 12, 30, 9)).first?.estado, .hecho)
  }

  func testLoQueNoIbaSaleSoloDeEseDia() {
    var h = casa
    let id = Quitada.id("desayuno", "2026-12-28")
    h.poner(Tipo.quitada, id, ["rutina": "desayuno", "fecha": "2026-12-28", "persona": "leo"])
    XCTAssertEqual(h.tareas(hoy, ahora: a(9)).map(\.id), ["paseo"])
    XCTAssertEqual(h.quitadas(hoy).map(\.id), ["desayuno"])
    XCTAssertEqual(h.proxima(ahora: a(9))?.id, "paseo")
    let suenan = plan(h, "leo", a(7)).filter { $0.titulo.contains("esayuno") }.map(\.cuando)
    XCTAssertEqual(suenan.first, fecha(2026, 12, 29, 8))
    let manana = hoy.mas(dias: 1)
    XCTAssertEqual(h.tareas(manana, ahora: a(9)).map(\.id), ["desayuno", "paseo"])
    XCTAssertTrue(h.quitadas(manana).isEmpty)

    // Otra persona igual lo hizo: no se puede esconder.
    var hecha = h
    marcar(&hecha, "desayuno", "ema")
    XCTAssertEqual(hecha.tareas(hoy, ahora: a(9)).first?.estado, .hecho)
    XCTAssertTrue(hecha.quitadas(hoy).isEmpty)

    h.borrar(id, equipo: "A", ahora: a(9))
    XCTAssertEqual(h.tareas(hoy, ahora: a(9)).map(\.id), ["desayuno", "paseo"])
  }

  func testUnTurnoDeAlguienQueYaNoEstaQuedaLibre() {
    var h = casa
    h.borrar("ema", equipo: "A", ahora: a(7))
    XCTAssertNil(h.tareas(hoy, ahora: a(7)).last?.responsable)
  }

  func testLaProximaPasaAMananaCuandoHoyEstaListo() {
    var h = casa
    marcar(&h, "desayuno", "leo")
    marcar(&h, "paseo", "ema", "paseo")
    let t = h.proxima(ahora: a(20))
    XCTAssertEqual(t?.id, "desayuno")
    XCTAssertEqual(t?.cuando, fecha(2026, 12, 29, 8))
  }

  func testElCarnetSeLeeComoElDePapel() {
    var h = casa
    h.poner(
      Tipo.salud, "a",
      ["clase": "vacuna", "titulo": "Séxtuple", "dosis": "1ª dosis", "fecha": "2026-11-11",
        "proxima": "2026-12-01", "producto": "Marca A", "serie": "123A", "vence": "2027-05-04"])
    h.poner(
      Tipo.salud, "b",
      ["clase": "vacuna", "titulo": "Séxtuple", "dosis": "2ª dosis", "fecha": "2026-12-01"])
    h.poner(
      Tipo.salud, "c",
      ["clase": "vacuna", "titulo": "Séxtuple", "dosis": "Anual", "proxima": "2027-09-27"])
    h.poner(
      Tipo.salud, "d",
      ["clase": "antiparasitario", "titulo": "Antiparasitario externo", "dosis": "10 a 20 kg",
        "producto": "Marca B", "fecha": "2026-12-23", "proxima": "2027-01-23"])
    h.poner(Tipo.peso, "peso-d", ["fecha": "2026-12-23", "kg": 10.5])

    let vacunas = h.hechas { $0 == .vacuna }
    XCTAssertEqual(vacunas.map(\.conDosis), ["Séxtuple · 2ª dosis", "Séxtuple · 1ª dosis"])
    XCTAssertEqual(h.renglones(vacunas[1]), ["Marca A", "Serie 123A · vence 4 may 2027"])
    let d = h.hechas { $0 == .antiparasitario }[0]
    XCTAssertEqual(h.renglones(d), ["Marca B · 10,5\u{a0}kg"])
    XCTAssertEqual(h.pesos.last?.kg, 10.5)
    XCTAssertEqual(h.saludPendiente.map(\.loQueToca), ["Antiparasitario externo", "Séxtuple · Anual"])
  }

  func testLoHechoDespuesReemplazaALoAnterior() {
    var h = casa
    h.poner(
      Tipo.salud, "v1",
      ["clase": "vacuna", "titulo": "Óctuple", "fecha": "2026-11-01", "proxima": "2026-11-22"])
    h.poner(
      Tipo.salud, "v2",
      ["clase": "vacuna", "titulo": " óctuple", "fecha": "2026-11-23", "proxima": "2027-11-23"])
    h.poner(Tipo.salud, "c1", ["clase": "control", "titulo": "Control", "proxima": "2027-01-05"])
    XCTAssertEqual(h.saludPendiente.map(\.id), ["c1", "v2"])
    h.poner(
      Tipo.salud, "c2",
      ["clase": "control", "titulo": "Control de peso", "fecha": "2027-01-04", "cumple": "c1"])
    XCTAssertEqual(h.saludPendiente.map(\.id), ["v2"])
  }

  func testRepartoDeLaSemana() {
    var h = casa
    marcar(&h, "desayuno", "leo")
    marcar(&h, "desayuno", "ema", "comida", fecha(2026, 12, 22, 8))
    marcar(&h, "desayuno", "ema", "comida", fecha(2026, 12, 21, 8))
    let r = h.reparto(ahora: a(12))
    XCTAssertEqual(r["leo"]?.comidas, 1)
    XCTAssertEqual(r["ema"]?.comidas, 1)
  }

  // MARK: Avisos

  private func plan(_ h: Hogar, _ yo: String?, _ ahora: Date) -> [Aviso] {
    Aviso.planear([(h, yo)], ahora: ahora)
  }

  func testMarcarUnaTareaApagaSusAvisosDeEseDia() {
    var h = casa
    func delDesayuno() -> Int {
      plan(h, "leo", a(7)).filter { $0.cuando >= a(8) && $0.cuando < a(9) }.count
    }
    XCTAssertEqual(delDesayuno(), 2)
    marcar(&h, "desayuno", "leo")
    XCTAssertEqual(delDesayuno(), 0)
  }

  func testElPaseoSuenaSoloEnElTelefonoDeQuienTieneElTurno() {
    func suena(_ yo: String, _ dia: Int) -> Bool {
      plan(casa, yo, a(7)).contains { $0.cuando == fecha(2026, 12, dia, 19) }
    }
    // Pero si nadie lo hizo, se entera también otro dueño.
    let tarde = plan(casa, "leo", a(7)).first { $0.cuando == a(19, 30) }
    XCTAssertEqual(tarde?.cuerpo, "Le tocaba a Ema. Si ya se hizo, márcalo en Pulga.")
    XCTAssertTrue(suena("ema", 28))
    XCTAssertFalse(suena("leo", 28))
    XCTAssertTrue(suena("leo", 29))
    XCTAssertTrue(suena("ema", 30) && suena("leo", 30))
  }

  func testNuncaPasaElTopeDeIOSYLasVacunasNoSePierden() {
    var h = casa
    h.poner(
      Tipo.salud, nil,
      ["clase": "vacuna", "titulo": "Antirrábica", "fecha": "2026-06-01", "proxima": "2027-06-01"])
    for i in 0..<12 {
      h.poner(Tipo.rutina, nil, ["clase": "comida", "hora": .texto("\(10 + i):15")])
    }
    let p = plan(h, "leo", a(7))
    XCTAssertLessThanOrEqual(p.count, Aviso.maximo)
    XCTAssertTrue(p.allSatisfy { $0.cuando > a(7) })
    XCTAssertEqual(p.filter { $0.titulo.hasPrefix("Antirrábica") }.count, 3)
    XCTAssertEqual(p.filter { $0.titulo.hasPrefix("Abre Pulga") }.count, 1)
  }

  func testAlCuidadorNoLeLleganLosDeSalud() {
    var h = casa
    h.poner(
      Tipo.salud, nil, ["clase": "vacuna", "titulo": "Antirrábica", "proxima": "2027-01-20"])
    XCTAssertFalse(plan(h, "cami", a(7)).contains { $0.titulo.hasPrefix("Antirrábica") })
    XCTAssertTrue(plan(h, "ema", a(7)).contains { $0.titulo.hasPrefix("Antirrábica") })
  }

  func testALaVeterinariaNoLeSuenaNada() {
    var h = casa
    h.poner(Tipo.persona, "vet", ["nombre": "Vale", "rol": "veterinaria"])
    XCTAssertTrue(plan(h, "vet", a(7)).isEmpty)
  }

  func testSinRutinasNoInventaAvisos() {
    XCTAssertTrue(plan(Hogar("hogar-0002"), nil, a(7)).isEmpty)
  }

  /// En Chile el cambio de hora es a medianoche: un día al año parte a la 01:00.
  func testSumarDiasNoSeCorreConElCambioDeHora() {
    let previa = NSTimeZone.default
    NSTimeZone.default = TimeZone(identifier: "America/Santiago")!
    defer { NSTimeZone.default = previa }
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = .gmt
    var d = Date(iso: "2026-01-01")!
    for i in 1...800 {
      let previo = d
      d = d.mas(dias: 1)
      let c = utc.dateComponents(
        [.year, .month, .day],
        from: utc.date(from: DateComponents(year: 2026, month: 1, day: 1 + i))!)
      XCTAssertEqual(d.iso, String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))
      XCTAssertEqual(d.con(hora: "08:00").hora, "08:00")
      XCTAssertEqual(d.con(hora: "08:00").iso, d.iso)
      XCTAssertEqual(previo.dias(hasta: d), 1)
    }
  }

  func testTextos() {
    let ahora = a(9)
    XCTAssertEqual(edad("2026-05-10", ahora), "7 meses")
    XCTAssertEqual(edad("2024-11-28", ahora), "2 años y 1 mes")
    XCTAssertEqual(edad("2026-12-14", ahora), "2 semanas")
    XCTAssertNil(edad("2027-01-01", ahora))
    XCTAssertEqual(cuantoFalta("2026-12-26", ahora), "Venció hace 2 días")
    XCTAssertEqual(cuantoFalta("2027-12-28", ahora), "En 12 meses")
    XCTAssertEqual(kilos(32.5), "32,5\u{a0}kg")
    XCTAssertEqual(kilos(32), "32\u{a0}kg")
    XCTAssertEqual(leerKilos(" 12,5 "), 12.5)
    XCTAssertNil(leerKilos("nan"))
    XCTAssertEqual(duracionTexto(34 * 60 + 5), "34 min")
    XCTAssertEqual(duracionTexto(65 * 60), "1 h 5 min")
  }

  // MARK: Encuadrar fotos

  /// La mitad de la izquierda roja y la otra azul.
  private func foto(_ ancho: Int, _ alto: Int) -> UIImage {
    let formato = UIGraphicsImageRendererFormat()
    formato.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: ancho, height: alto), format: formato).image { c in
      UIColor.red.setFill()
      c.fill(CGRect(x: 0, y: 0, width: ancho / 2, height: alto))
      UIColor.blue.setFill()
      c.fill(CGRect(x: ancho / 2, y: 0, width: ancho - ancho / 2, height: alto))
    }
  }

  func testElMarcoPartePorElMedioYLoMasGrandeQueCabe() {
    XCTAssertEqual(zonaCentrada(foto: 2, marco: 1), CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
    XCTAssertEqual(zonaCentrada(foto: 0.5, marco: 1), CGRect(x: 0, y: 0.25, width: 1, height: 0.5))
    XCTAssertEqual(zonaCentrada(foto: 1.5, marco: 1.5), CGRect(x: 0, y: 0, width: 1, height: 1))
  }

  func testSeVeSoloLoQueQuedoEnElMarcoYSeGuardaEntera() throws {
    let f = PorEncuadrar(foto(800, 400), .redondo)
    f.zona = CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
    let jpg = f.jpg(maximo: 400)
    XCTAssertEqual(recorteDe(jpg), Recorte(zona: f.zona))
    XCTAssertEqual(proporcionDe(jpg), 1)
    // Una versión que no conoce el encuadre la abre igual.
    XCTAssertEqual(UIImage(data: jpg)?.size, CGSize(width: 400, height: 200))
    let i = try XCTUnwrap(abrirEncuadrada(jpg)?.cgImage)
    XCTAssertEqual(i.width, 200)
    var punto = [UInt8](repeating: 0, count: 4)
    CGContext(
      data: &punto, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
      .draw(i, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    XCTAssertLessThan(punto[0], 30)
    XCTAssertGreaterThan(punto[2], 200)
  }

  func testSePuedeVolverAEncuadrarSinPerderNada() throws {
    let antes = achicar(foto(800, 400), maximo: 800)
    XCTAssertNil(recorteDe(antes))
    let r = Recorte(giro: 1, zona: CGRect(x: 0, y: 0.25, width: 1, height: 0.5))
    let otra = conRecorte(antes, r)
    XCTAssertEqual(recorteDe(otra), r)
    XCTAssertEqual(proporcionDe(otra), 1)
    XCTAssertEqual(abrirEncuadrada(otra)?.size, CGSize(width: 400, height: 400))
    // Parte como quedó, y al dejarla entera vuelve a ser la misma.
    let f = PorEncuadrar(try XCTUnwrap(abrirFoto(otra)), .libre, recorteDe(otra))
    XCTAssertEqual(f.recorte, r)
    XCTAssertEqual(f.forma, .cuadrada)
    XCTAssertEqual(conRecorte(otra, Recorte()), antes)
  }

  func testUnaFotoMuyCargadaIgualCabeEnUnRegistro() throws {
    let lado = 1280
    var puntos = [UInt8](repeating: 255, count: lado * lado * 4)
    for i in puntos.indices where i % 4 != 3 { puntos[i] = .random(in: 0...255) }
    let ruido = try XCTUnwrap(
      CGContext(
        data: &puntos, width: lado, height: lado, bitsPerComponent: 8, bytesPerRow: lado * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      )?.makeImage())
    let foto = UIImage(cgImage: ruido)
    XCTAssertGreaterThan(achicar(foto, maximo: 1280).count, 800_000)
    let f = PorEncuadrar(foto, .manada)
    XCTAssertLessThan(f.jpg(maximo: 1280).count, 800_100)
    // Las del día van aparte y no se achican más.
    XCTAssertGreaterThan(f.jpg(maximo: FotoHecho.lado).count, 800_100)
  }

  func testUnEncuadreQueNoSeEntiendeNoCuenta() {
    XCTAssertEqual(Recorte("3 2500 0 5000 10000")?.texto, "3 2500 0 5000 10000")
    for malo in [nil, "", "0 0 0 1", "4 0 0 10000 10000", "0 6000 0 5000 10000", "0 -1 0 10 10", "a b c d e"] {
      XCTAssertNil(Recorte(malo))
    }
    XCTAssertNil(recorteDe(Data()))
    XCTAssertNil(recorteDe(Data("no es una foto".utf8)))
  }

  func testAlGirarLaCompletaSigueCompleta() {
    let f = PorEncuadrar(foto(800, 400), .libre)
    f.girar(.libre)
    XCTAssertEqual(f.foto.size, CGSize(width: 400, height: 800))
    XCTAssertEqual(f.proporcion(.libre), 0.5)
    XCTAssertEqual(f.zona, CGRect(x: 0, y: 0, width: 1, height: 1))
    f.forma = .cuadrada
    f.centrar(.libre)
    XCTAssertEqual(f.zona, CGRect(x: 0, y: 0.25, width: 1, height: 0.5))
  }

  func testLaProporcionSeLeeDelEncabezado() {
    XCTAssertEqual(proporcionDe(achicar(foto(1200, 800), maximo: 300)), 1.5)
    XCTAssertNil(proporcionDe(Data("no es una foto".utf8)))
  }
}
