import Foundation

struct Aviso: Equatable {
  let cuando: Date
  let titulo: String
  let cuerpo: String

  /// iOS guarda como máximo 64 avisos por app y descarta el resto en silencio.
  static let maximo = 60
  static let insistirTras = 30

  /// Arma todos los avisos que este teléfono tiene que programar.
  ///
  /// Se recalcula cada vez que algo cambia. Al marcar una tarea sus avisos
  /// desaparecen de la lista, y por lo tanto del teléfono.
  static func planear(_ hogares: [(hogar: Hogar, yo: String?)], ahora: Date) -> [Aviso] {
    var salud: [Aviso] = []
    var rutina: [Aviso] = []

    for (hogar, yo) in hogares {
      let nombre = hogar.mascota?.nombre ?? "Tu mascota"
      let rol = hogar.persona(yo)?.rol
      // A la veterinaria no le toca ni el desayuno ni recordar los controles.
      if rol == .veterinaria { continue }
      if rol != .cuidador { salud += deSalud(hogar, nombre) }
      for i in 0..<14 {
        for t in hogar.tareas(ahora.mas(dias: i), ahora: ahora) where t.estado != .hecho {
          // Con turno, suena solo donde corresponde. Sin turno, a todos.
          let ajeno = t.responsable.flatMap { $0.id == yo ? nil : $0 }
          if ajeno != nil, rol != .dueno { continue }
          if ajeno == nil { rutina.append(
            Aviso(
              cuando: t.cuando, titulo: titulo(t.rutina, nombre),
              cuerpo: t.rutina.detalle ?? "Márcalo en Pulga cuando esté listo.")) }
          // Que nadie lo haya hecho les importa a los dueños aunque no les tocara.
          if i < 2 {
            rutina.append(
              Aviso(
                cuando: t.cuando.minutos(insistirTras), titulo: "\(t.rutina.titulo) sin marcar",
                cuerpo: (ajeno.map { "Le tocaba a \($0.nombre). " } ?? "")
                  + "Si ya se hizo, márcalo en Pulga."))
          }
        }
      }
    }

    func futuros(_ lista: [Aviso]) -> [Aviso] {
      lista.filter { $0.cuando > ahora }.sorted { $0.cuando < $1.cuando }
    }
    // Una vacuna se avisa una vez al año: tiene prioridad sobre el paseo de
    // dentro de diez días.
    var elegidos = Array(futuros(salud).prefix(maximo / 3))
    let deRutina = futuros(rutina).prefix(maximo - elegidos.count - 1)
    elegidos += deRutina
    if let ultimo = deRutina.last {
      elegidos.append(
        Aviso(
          cuando: ultimo.cuando.minutos(5), titulo: "Abre Pulga para seguir recibiendo avisos",
          cuerpo: "Hace días que no la abres y se acabaron los avisos programados."))
    }
    return elegidos.sorted { $0.cuando < $1.cuando }
  }

  private static func deSalud(_ hogar: Hogar, _ nombre: String) -> [Aviso] {
    hogar.saludPendiente.flatMap { s -> [Aviso] in
      guard let dia = Date(iso: s.proxima) else { return [] }
      return [(7, "Es en una semana."), (1, "Es mañana."), (0, "Es hoy.")].map { antes, texto in
        Aviso(
          cuando: dia.mas(dias: -antes).con(hora: "10:00"), titulo: "\(s.titulo) de \(nombre)",
          cuerpo: texto)
      }
    }
  }

  private static func titulo(_ r: Rutina, _ nombre: String) -> String {
    switch r.clase {
    case .comida: "\(nombre) tiene hambre: \(r.titulo.lowercased())"
    case .paseo: "Hora de pasear a \(nombre)"
    case .medicamento: "\(r.titulo) de \(nombre)"
    case .otra: "\(r.titulo) · \(nombre)"
    }
  }
}
