import Foundation

/// Los videos los sube el sistema: sigue aunque se cierre la app, y si se corta la señal reintenta solo.
@MainActor final class Subidas: NSObject, URLSessionDataDelegate {
  static let compartidas = Subidas()
  static let nombre = "cl.urcalab.pulga.videos"

  /// iOS despertó a la app para contarle cómo le fue, y hay que decirle cuándo se terminó.
  var alEntregarTodo: (() -> Void)?

  private var esperan: [String: CheckedContinuation<(Int, Data), Error>] = [:]
  /// Las que terminaron sin que nadie las esperara, porque la app se había cerrado.
  private var llegaron: [String: (Int, Data)] = [:]
  private var cuerpos: [String: Data] = [:]

  private lazy var sesion: URLSession = {
    let c = URLSessionConfiguration.background(withIdentifier: Self.nombre)
    c.timeoutIntervalForResource = 24 * 60 * 60
    c.urlCache = nil
    c.httpCookieStorage = nil
    return URLSession(configuration: c, delegate: self, delegateQueue: .main)
  }()

  /// Para que el sistema entregue lo que terminó con la app cerrada.
  func abrir() { _ = sesion }

  func subir(_ pedido: URLRequest, _ archivo: URL, como ruta: String) async throws -> (Int, Data) {
    let hay = await sesion.allTasks
    if let r = llegaron.removeValue(forKey: ruta) { return r }
    if !hay.contains(where: { $0.taskDescription == ruta && $0.state == .running }) {
      // En un lugar propio: lo temporal se limpia al abrir la app, y esto se puede estar subiendo.
      let copia = Self.archivo(ruta)
      let f = FileManager.default
      try f.createDirectory(at: copia.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? f.removeItem(at: copia)
      try f.moveItem(at: archivo, to: copia)
      let tarea = sesion.uploadTask(with: pedido, fromFile: copia)
      tarea.taskDescription = ruta
      tarea.resume()
    }
    return try await withCheckedThrowingContinuation { esperan[ruta] = $0 }
  }

  private static func archivo(_ ruta: String) -> URL {
    .cachesDirectory.appending(path: "subiendo/" + ruta.replacingOccurrences(of: "/", with: "-"))
  }

  nonisolated func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive datos: Data) {
    MainActor.assumeIsolated { cuerpos[t.taskDescription ?? "", default: Data()] += datos }
  }

  nonisolated func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError error: Error?) {
    MainActor.assumeIsolated {
      guard let ruta = t.taskDescription else { return }
      try? FileManager.default.removeItem(at: Self.archivo(ruta))
      let datos = cuerpos.removeValue(forKey: ruta) ?? Data()
      let espera = esperan.removeValue(forKey: ruta)
      guard error == nil, let r = t.response as? HTTPURLResponse else {
        espera?.resume(throwing: error ?? Problema.sinConexion)
        return
      }
      if let espera { espera.resume(returning: (r.statusCode, datos)) } else { llegaron[ruta] = (r.statusCode, datos) }
    }
  }

  nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession s: URLSession) {
    MainActor.assumeIsolated {
      alEntregarTodo?()
      alEntregarTodo = nil
    }
  }
}
