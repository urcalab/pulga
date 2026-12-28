import XCTest

@testable import Pulga

/// Lo que hace la extensión PulgaAvisos con una notificación.
final class ClavesTests: XCTestCase {
  private var antes: [String: String] = [:]
  private let clave = Secreto.nuevo()

  // Se guardan junto a las verdaderas, que después quedan como estaban.
  override func setUp() {
    antes = Claves.leer()
    Claves.guardar(antes.merging(["manada-de-prueba": clave]) { a, _ in a })
  }
  override func tearDown() { Claves.guardar(antes) }

  func testAbreUnaNotificacion() throws {
    let r = Registro(id: "aviso-1", tipo: "aviso", datos: ["titulo": "Cami le dio el desayuno"], marca: Marca(1, 0, "a"))
    let contenido = try XCTUnwrap(Cifrado(clave: clave, hogar: "manada-de-prueba")).cerrar(r)
    let datos = ["manada": "manada-de-prueba", "id": "aviso-1", "contenido": contenido]
    XCTAssertEqual(Claves.abrir(datos)?.texto("titulo"), "Cami le dio el desayuno")
    XCTAssertNil(Claves.abrir(datos.merging(["manada": "otra"]) { $1 }))
    XCTAssertNil(Claves.abrir(datos.merging(["id": "aviso-2"]) { $1 }))
  }
}
