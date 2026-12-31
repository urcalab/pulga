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
  /// Una foto ya cifrada.
  func subir(_ ruta: String, token: String, _ datos: Data) async throws -> Respuesta
  /// Nil si no está.
  func bajar(_ ruta: String, token: String) async throws -> Data?
  /// Un video ya cifrado. Sigue aunque se cierre la app; pedirlo otra vez espera al que ya va en camino.
  func subir(_ ruta: String, token: String, archivo: URL) async throws -> Respuesta
  /// Nil si no está. El archivo que entrega es temporal y lo borra quien lo pidió.
  func bajarArchivo(_ ruta: String, token: String) async throws -> URL?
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
    try respuesta(
      await mandar(metodo, ruta, token, cuerpo.map { try JSONSerialization.data(withJSONObject: $0) }))
  }

  func subir(_ ruta: String, token: String, _ datos: Data) async throws -> Respuesta {
    try respuesta(await mandar("PUT", ruta, token, datos))
  }

  func bajar(_ ruta: String, token: String) async throws -> Data? {
    let (estado, datos) = try await mandar("GET", ruta, token, nil)
    return estado == 200 ? datos : nil
  }

  func subir(_ ruta: String, token: String, archivo: URL) async throws -> Respuesta {
    try respuesta(await Subidas.compartidas.subir(pedido("PUT", ruta, token), archivo, como: ruta))
  }

  func bajarArchivo(_ ruta: String, token: String) async throws -> URL? {
    let (archivo, r) = try await Self.sesion.download(for: pedido("GET", ruta, token))
    if try estado(r) == 200 { return archivo }
    try? FileManager.default.removeItem(at: archivo)
    return nil
  }

  private func pedido(_ metodo: String, _ ruta: String, _ token: String) -> URLRequest {
    var p = URLRequest(url: URL(string: "https://pulga.urcalab.com/v1/\(ruta)")!)
    p.httpMethod = metodo
    p.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    return p
  }

  private func estado(_ r: URLResponse) throws -> Int {
    guard let http = r as? HTTPURLResponse else { throw Problema.sinConexion }
    return http.statusCode
  }

  private func mandar(_ metodo: String, _ ruta: String, _ token: String, _ cuerpo: Data?) async throws
    -> (Int, Data)
  {
    var p = pedido(metodo, ruta, token)
    p.httpBody = cuerpo
    let (datos, r) = try await Self.sesion.data(for: p)
    return (try estado(r), datos)
  }

  private func respuesta(_ r: (Int, Data)) throws -> Respuesta {
    // Una respuesta que no es JSON viene de otro lado, como el wifi de un hotel.
    guard let json = try? JSONSerialization.jsonObject(with: r.1) as? [String: Any]
    else { throw Problema.sinConexion }
    return Respuesta(estado: r.0, json: json)
  }
}
