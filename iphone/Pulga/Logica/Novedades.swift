import Foundation

/// Algo que otras personas de la manada tienen que saber ahora. La escribe el
/// teléfono donde pasó y viaja cifrada; el servidor solo sabe a quiénes va.
struct Novedad: Equatable {
  enum Para: String { case duenos, todos }

  /// Sale de lo que la causó: así, si se repite el envío, no suena dos veces.
  let id: String
  let para: Para
  let titulo: String
  let cuerpo: String
  let cuando: Date

  /// Después de esto ya no es noticia, por ejemplo si no había señal.
  static let dura = 12 * 60

  init(_ causa: String, _ para: Para, _ titulo: String, _ cuerpo: String, _ cuando: Date) {
    id = "aviso-\(causa)"
    self.para = para
    self.titulo = titulo
    self.cuerpo = cuerpo
    self.cuando = cuando
  }

  /// Se cifra igual que los datos.
  var registro: Registro {
    Registro(
      id: id, tipo: "aviso", datos: ["titulo": .texto(titulo), "cuerpo": .texto(cuerpo)],
      marca: Marca(cuando.ms, 0, "aviso"))
  }

  var json: [String: Any] { registro.json.merging(["para": para.rawValue]) { $1 } }
  init?(json: Any) {
    guard let j = json as? [String: Any], let para = (j["para"] as? String).flatMap(Para.init(rawValue:)),
      let r = Registro(json: j)
    else { return nil }
    self.init(
      String(r.id.dropFirst("aviso-".count)), para, r.texto("titulo") ?? "", r.texto("cuerpo") ?? "",
      Date(ms: r.marca.ms))
  }
}

extension Hogar {
  private var nombre: String { mascota?.nombre ?? "tu mascota" }

  /// Lo que hay que contar de un cambio que `yo` acaba de guardar. También entre
  /// dueños: puede que no estén juntos.
  func novedad(de r: Registro, antes: Registro?, yo: Persona, ahora: Date) -> Novedad? {
    func a(_ titulo: String, _ cuerpo: String) -> Novedad {
      Novedad(r.id, .duenos, titulo, cuerpo, ahora)
    }
    switch r.tipo {
    case Tipo.hecho:
      let h = Hecho(r: r)
      let detalle = [
        h.duracion.map(duracionTexto), h.pipi ? "pipí" : nil, h.popo ? "popó" : nil,
        cuantasFotos(h), h.nota,
      ].compactMap { $0 }
      if let nota = h.nota, nota != antes?.texto("nota") {
        return a("\(yo.nombre) anotó algo de \(nombre)", ([h.titulo] + detalle).joined(separator: " · "))
      }
      guard antes == nil else { return nil }
      return h.clase == .paseo
        // Puede haberlo marcado otra persona por quien salió.
        ? a(
          "\(persona(h.persona)?.nombre ?? yo.nombre) paseó a \(nombre)",
          detalle.isEmpty ? h.titulo : detalle.joined(separator: " · "))
        : a("\(h.titulo) de \(nombre)", "\(yo.nombre) lo marcó a las \(h.inicio.hora).")
    case Tipo.salud where antes == nil:
      let s = Salud(r: r)
      return a("\(s.clase.nombre) de \(nombre)", "\(s.titulo). Lo anotó \(yo.nombre).")
    // El peso que va con un antiparasitario ya se contó con él.
    case Tipo.peso where antes == nil && !r.id.hasPrefix(Salud.pesoDe):
      return a("\(nombre) pesa \(kilos(Peso(r: r).kg))", "Lo anotó \(yo.nombre).")
    // También a quien la cuida: puede que le tocara. Corregir otro día no es noticia.
    case Tipo.quitada where antes == nil && r.texto("fecha") == ahora.iso:
      guard let rutina = self[r.texto("rutina")].map(Rutina.init(r:)) else { return nil }
      return Novedad(
        r.id, .todos, "\(rutina.titulo) de \(nombre): hoy no va", "Lo quitó \(yo.nombre).", ahora)
    default: return nil
    }
  }

  /// Llegó que alguien más ya había dado la misma comida o el mismo remedio.
  /// Avisa solo el teléfono de quien lo hizo después.
  func repetida(_ llego: Registro, yo: Persona, ahora: Date) -> Novedad? {
    let otro = Hecho(r: llego)
    guard llego.tipo == Tipo.hecho, !llego.borrado, [.comida, .medicamento].contains(otro.clase),
      let rutina = otro.rutina, otro.persona != yo.id, otro.fecha == ahora.iso,
      let mio = hechos.first(where: {
        $0.rutina == rutina && $0.fecha == otro.fecha && $0.persona == yo.id && $0.r.marca > llego.marca
      })
    else { return nil }
    return Novedad(
      "doble-\(mio.id)", .todos, "\(mio.titulo) de \(nombre), dos veces",
      "\(persona(otro.persona)?.nombre ?? "Alguien") lo marcó a las \(otro.inicio.hora) y \(yo.nombre) a las \(mio.inicio.hora).",
      ahora)
  }

  /// Una por causa: si algo se corrige antes de salir, va solo lo último.
  mutating func contar(_ n: Novedad) {
    novedades.removeAll { $0.id == n.id }
    novedades.append(n)
  }

  func entro(_ yo: Persona, ahora: Date) -> Novedad {
    Novedad("entro-\(yo.id)", .duenos, "\(yo.nombre) entró a la manada de \(nombre)", yo.rol.nombre, ahora)
  }
}
