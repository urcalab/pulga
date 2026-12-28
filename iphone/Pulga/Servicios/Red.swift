import Foundation

/// Un mensaje que se le puede mostrar a la persona.
struct Problema: LocalizedError, Equatable {
  let mensaje: String
  init(_ mensaje: String) { self.mensaje = mensaje }
  var errorDescription: String? { mensaje }

  static let sinConexion = Problema("No hay conexión. Revisa internet e intenta de nuevo.")
}

struct Respuesta {
  let estado: Int
  let json: [String: Any]
}

/// El servidor, o uno de mentira en las pruebas.
protocol Red: Sendable {
  /// `ruta` parte después de /v1/. Falla solo si no hubo respuesta.
  func pedir(_ metodo: String, _ ruta: String, token: String, _ cuerpo: [String: Any]?) async throws
    -> Respuesta
}

struct RedPulga: Red {
  private static let sesion: URLSession = {
    // Sin caché ni cookies: no queda rastro en el teléfono.
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 20
    return URLSession(configuration: c)
  }()

  func pedir(_ metodo: String, _ ruta: String, token: String, _ cuerpo: [String: Any]?) async throws
    -> Respuesta
  {
    var p = URLRequest(url: URL(string: "https://pulga.urcalab.com/v1/\(ruta)")!)
    p.httpMethod = metodo
    p.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    p.httpBody = try cuerpo.map { try JSONSerialization.data(withJSONObject: $0) }
    let (datos, r) = try await Self.sesion.data(for: p)
    let json = try? JSONSerialization.jsonObject(with: datos) as? [String: Any]
    // Una respuesta que no es JSON viene de otro lado, como el wifi de un hotel.
    guard let json, let http = r as? HTTPURLResponse else { throw Problema.sinConexion }
    return Respuesta(estado: http.statusCode, json: json)
  }
}
