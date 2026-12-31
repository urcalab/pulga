import Foundation

enum Estado { case pendiente, atrasado, hecho }

/// Una rutina en un día concreto, con lo que ya se hizo.
struct Tarea: Identifiable {
  static let margenAtraso = 30

  let rutina: Rutina
  let cuando: Date
  let hechos: [Hecho]
  let responsable: Persona?
  let estado: Estado
  /// Se guardó hoy, cuando su hora ya había pasado. Se puede marcar, pero no se reclama.
  let yaPaso: Bool
  var id: String { rutina.id }
  var falta: Bool { estado != .hecho && !yaPaso }
}

/// Algo que se hizo, como se muestra en el inicio.
struct Publicacion: Identifiable {
  let hecho: Hecho
  let fotos: [String]
  /// Cuántas veces se marcó ese día la misma comida o remedio: puede que haya sido doble.
  /// Va solo en la última; en las demás es uno.
  let veces: Int
  var id: String { hecho.id }
}

/// Lo que se hizo, por día y lo último primero.
struct Feed {
  struct Dia: Identifiable {
    let dia: Date
    let publicaciones: [Publicacion]
    /// Lo que quedó pendiente, en los días que ya pasaron.
    let sinMarcar: [Tarea]
    var id: String { dia.iso }
  }
  /// Hasta cuántos días atrás se ofrece marcar lo que quedó pendiente.
  static let atraso = 7

  var dias: [Dia] = []
  var hayMas = false
}

struct Reparto {
  var comidas = 0
  var paseos = 0
  var caminado: TimeInterval = 0
  var total: Int { comidas + paseos }
}

extension Hogar {
  func tareas(_ dia: Date, ahora: Date) -> [Tarea] {
    tareas(dia, ahora: ahora, hechos: hechos(el: dia.iso))
  }

  private func tareas(_ dia: Date, ahora: Date, hechos: [Hecho]) -> [Tarea] {
    let fecha = dia.iso
    let porRutina = Dictionary(grouping: hechos) { $0.rutina }
    let fuera = Set(quitadas.filter { $0.fecha == fecha }.map(\.rutina))
    return rutinas.compactMap { r in
      // Si igual se hizo, manda lo hecho.
      if fuera.contains(r.id), porRutina[r.id] == nil { return nil }
      let cuando = dia.con(hora: r.hora)
      let hechos = (porRutina[r.id] ?? []).sorted { $0.inicio < $1.inicio }
      let yaPaso =
        hechos.isEmpty && fecha == ahora.iso && cuando < ahora && r.toca(dia)
        && r.parteDespues(de: dia)
      // Lo que se marcó se ve siempre, aunque después le cambien la hora o los días.
      guard r.corre(dia) || yaPaso || !hechos.isEmpty else { return nil }
      let estado: Estado =
        !hechos.isEmpty
        ? .hecho
        : !yaPaso && ahora > cuando.minutos(Tarea.margenAtraso) ? .atrasado : .pendiente
      return Tarea(
        rutina: r, cuando: cuando, hechos: hechos,
        responsable: persona(r.turnos["\(dia.diaDeSemana)"]), estado: estado, yaPaso: yaPaso)
    }
  }

  /// Las que alguien quitó de ese día, para poder devolverlas.
  func quitadas(_ dia: Date) -> [Rutina] {
    let fecha = dia.iso
    let fuera = Set(quitadas.filter { $0.fecha == fecha }.map(\.rutina))
    if fuera.isEmpty { return [] }
    let hechas = Set(hechos(el: fecha).map(\.rutina))
    return rutinas.filter { fuera.contains($0.id) && !hechas.contains($0.id) }
  }

  /// Los últimos `dias` en que hay algo que mostrar.
  func feed(ahora: Date, dias: Int) -> Feed {
    let porDia = Dictionary(grouping: hechos, by: \.fecha)
    let fotos = Dictionary(grouping: fotos, by: \.hecho)
    let recientes = Set((1...Feed.atraso).map { ahora.mas(dias: -$0).iso })
    var feed = Feed()
    for fecha in recientes.union(porDia.keys).sorted(by: >) {
      guard let dia = Date(iso: fecha) else { continue }
      let hechos = porDia[fecha] ?? []
      let sinMarcar =
        recientes.contains(fecha)
        ? tareas(dia, ahora: ahora, hechos: hechos).filter { $0.estado != .hecho } : []
      if hechos.isEmpty, sinMarcar.isEmpty { continue }
      if feed.dias.count == dias {
        feed.hayMas = true
        break
      }
      var veces = Dictionary(grouping: hechos.filter { $0.clase != .paseo }) { $0.rutina }
        .mapValues(\.count)
      feed.dias.append(
        .init(
          dia: dia,
          publicaciones: hechos.map { h in
            let n = h.clase == .paseo ? nil : h.rutina.flatMap { veces.removeValue(forKey: $0) }
            return Publicacion(hecho: h, fotos: (fotos[h.id] ?? []).map(\.id), veces: n ?? 1)
          }, sinMarcar: sinMarcar))
    }
    return feed
  }

  /// El paseo que se cumple al salir a esta hora: el más cercano de hoy que siga sin marcar,
  /// hasta dos horas antes o después.
  func paseoQueToca(ahora: Date) -> Rutina? {
    func lejos(_ t: Tarea) -> TimeInterval { abs(t.cuando.timeIntervalSince(ahora)) }
    return tareas(ahora, ahora: ahora)
      .filter { $0.rutina.clase == .paseo && $0.estado != .hecho && lejos($0) <= 2 * 3600 }
      .min { lejos($0) < lejos($1) }?.rutina
  }

  /// Lo próximo por hacer, mirando hoy y mañana.
  func proxima(ahora: Date) -> Tarea? {
    (0..<2).lazy.flatMap { tareas(ahora.mas(dias: $0), ahora: ahora) }
      .first(where: \.falta)
  }

  /// Vacunas, controles y tratamientos con fecha por delante (o vencida),
  /// ordenados por urgencia.
  var saludPendiente: [Salud] {
    let todo = salud
    let cumplidos = Set(todo.compactMap(\.cumple))
    func cubierto(_ r: Salud) -> Bool {
      if cumplidos.contains(r.id) { return true }
      // Aunque no se haya usado «Ya se hizo», un registro posterior de lo mismo
      // deja sin efecto al anterior.
      return todo.contains { s in
        guard s.id != r.id, s.grupo == r.grupo, let hecho = s.fecha else { return false }
        if let fecha = r.fecha { return hecho > fecha }
        return hecho >= r.proxima!
      }
    }
    return todo.filter { $0.proxima != nil && !cubierto($0) }
      .sorted { ($0.proxima!, $0.id) < ($1.proxima!, $1.id) }
  }

  /// Lo que ya se hizo, lo último primero.
  func hechas(_ cuales: (ClaseSalud) -> Bool) -> [Salud] {
    salud.filter { $0.fecha != nil && cuales($0.clase) }
  }

  /// Lo que va bajo el nombre en el carnet, una cosa por línea.
  func renglones(_ s: Salud) -> [String] {
    let kg = self[s.idPeso].map { kilos(Peso(r: $0).kg) }
    let frasco = [s.serie.map { "Serie \($0)" }, s.vence.map { "vence \(fechaCorta($0))" }]
    return [[s.producto, kg], frasco, [s.lugar], [s.nota]]
      .map { $0.compactMap { $0 }.joined(separator: " · ") }.filter { !$0.isEmpty }
  }

  /// Cuánto hizo cada persona en los últimos `dias`, contando hoy.
  func reparto(ahora: Date, dias: Int = 7) -> [String: Reparto] {
    let rango = ahora.mas(dias: 1 - dias).iso...ahora.iso
    var cuenta: [String: Reparto] = [:]
    for h in hechos where rango.contains(h.fecha) {
      guard let quien = h.persona else { continue }
      cuenta[quien, default: Reparto()].comidas += h.clase == .comida ? 1 : 0
      if h.clase == .paseo {
        cuenta[quien]!.paseos += 1
        cuenta[quien]!.caminado += h.duracion ?? 0
      }
    }
    return cuenta
  }
}
