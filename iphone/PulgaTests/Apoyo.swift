import Foundation
import XCTest

@testable import Pulga

func fecha(_ ano: Int, _ mes: Int, _ dia: Int, _ hora: Int = 0, _ minuto: Int = 0) -> Date {
  Calendar.current.date(
    from: DateComponents(year: ano, month: mes, day: dia, hour: hora, minute: minuto))!
}

extension Hogar {
  /// Para comparar dos teléfonos: mismos registros, mismas versiones.
  var foto: [Registro] { todos }

  mutating func poner(
    _ tipo: String, _ id: String? = nil, _ datos: Datos, _ equipo: String = "A",
    _ ahora: Date = fecha(2026, 12, 28, 8)
  ) {
    guardar(tipo, datos, id: id, equipo: equipo, ahora: ahora)
  }
}

extension Pulga {
  func agregarFotos(_ jpgs: [Data]) { agregarFotos(jpgs.map { Captura(jpg: $0) }) }
  func agregarFotos(_ jpgs: [Data], a h: Hecho) { agregarFotos(jpgs.map { Captura(jpg: $0) }, a: h) }
}

/// Un archivo temporal con eso adentro.
func archivo(_ datos: Data) -> URL {
  let u = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try! datos.write(to: u)
  return u
}

@MainActor final class ServiciosMudos: Servicios {
  var enPaseo = false
  func alCambiar(_ pulga: Pulga) {}
  func paseoEmpezo(_ nombre: String, _ inicio: Date) { enPaseo = true }
  func paseoTermino() { enPaseo = false }
  func pedirPermiso() async {}
  func avisosPermitidos() async -> Bool { true }
  var sonaron: [Novedad] = []
  func avisar(_ n: Novedad) { sonaron.append(n) }
}
