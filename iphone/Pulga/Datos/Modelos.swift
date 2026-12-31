import Foundation

/// Un registro con nombre: le pone tipo y valores por defecto a sus campos.
protocol Vista: Identifiable, Equatable {
  var r: Registro { get }
  init(r: Registro)
}

extension Vista {
  var id: String { r.id }
}

enum Rol: String {
  case dueno, cuidador, veterinaria

  init(_ texto: String?) {
    // «familia» es como se guardaba antes. Un rol que esta versión no conoce
    // recibe el permiso mínimo.
    self = texto == nil || texto == "familia" ? .dueno : Rol(rawValue: texto!) ?? .cuidador
  }

  var nombre: String {
    switch self {
    case .dueno: "Dueño/a"
    case .cuidador: "Cuidador/a"
    case .veterinaria: "Veterinaria/o"
    }
  }

  /// Lo que puede cambiar, aparte de lo que esa misma persona marcó como hecho.
  func edita(_ tipo: String) -> Bool {
    switch self {
    case .dueno: true
    case .cuidador: false
    case .veterinaria:
      [Tipo.mascota, Tipo.salud, Tipo.peso, Tipo.foto, Tipo.veterinario].contains(tipo)
    }
  }
}

enum Clase: String, CaseIterable {
  case comida, paseo, medicamento, otra
  init(_ texto: String?) { self = texto.flatMap(Clase.init(rawValue:)) ?? .otra }

  var nombre: String {
    switch self {
    case .comida: "Comida"
    case .paseo: "Paseo"
    case .medicamento: "Medicamento"
    case .otra: "Otra"
    }
  }
}

enum ClaseSalud: String, CaseIterable {
  case vacuna, antiparasitario, control, medicamento, examen, cirugia, otra
  init(_ texto: String?) { self = texto.flatMap(ClaseSalud.init(rawValue:)) ?? .otra }

  var nombre: String {
    switch self {
    case .vacuna: "Vacuna"
    case .antiparasitario: "Antiparasitario"
    case .control: "Control veterinario"
    case .medicamento: "Tratamiento"
    case .examen: "Examen"
    case .cirugia: "Cirugía"
    case .otra: "Otro"
    }
  }

  /// Lo que se le da a la mascota tiene dosis y marca; un control o un examen, no.
  var seDa: Bool { [.vacuna, .antiparasitario, .medicamento].contains(self) }
}

struct Mascota: Vista {
  let r: Registro
  var nombre: String { r.texto("nombre") ?? "Tu mascota" }
  var especie: String? { r.texto("especie") }
  var raza: String? { r.texto("raza") }
  var sexo: String? { r.texto("sexo") }
  var nacimiento: String? { r.texto("nacimiento") }
  var chip: String? { r.texto("chip") }
  var alergias: String? { r.texto("alergias") }
  var condiciones: String? { r.texto("condiciones") }
  var notas: String? { r.texto("notas") }
  var esterilizada: Bool { r.si("esterilizada") }
  /// JPEG chico en base64.
  var foto: String? { r.texto("foto") }
}

struct Persona: Vista {
  let r: Registro
  var nombre: String { r.texto("nombre") ?? "Sin nombre" }
  var telefono: String? { r.texto("telefono") }
  var rol: Rol { Rol(r.texto("rol")) }
  var color: Int { r.entero("color") ?? 0 }

  /// Derivado, para que dos teléfonos no le guarden dos fotos.
  var idCara: String { "cara-\(id)" }
  static let ladoCara: CGFloat = 1024
}

struct Rutina: Vista {
  let r: Registro
  var clase: Clase { Clase(r.texto("clase")) }
  var titulo: String { r.texto("titulo") ?? clase.nombre }
  var detalle: String? { r.texto("detalle") }
  /// "08:30"
  var hora: String { r.texto("hora") ?? "09:00" }
  /// Desde qué día corre, para no mostrar como atrasado lo que no existía.
  var desde: String? { r.texto("desde") }

  /// 1 = lunes … 7 = domingo.
  var dias: Set<Int> {
    guard case .lista(let v) = r.datos["dias"], !v.isEmpty else { return Set(1...7) }
    return Set(v.compactMap { $0.numero.map { Int($0) } })
  }

  /// Día de la semana ("1".."7") → id de la persona a la que le toca.
  var turnos: [String: String] {
    guard case .mapa(let v) = r.datos["turnos"] else { return [:] }
    return v.compactMapValues { if case .texto(let t) = $0 { t } else { nil } }
  }

  func corre(_ dia: Date) -> Bool { toca(dia) && !parteDespues(de: dia) }
  func toca(_ dia: Date) -> Bool { dias.contains(dia.diaDeSemana) }
  func parteDespues(de dia: Date) -> Bool { desde.map { $0 > dia.iso } ?? false }
}

/// Algo que se hizo de verdad: una comida servida o un paseo dado.
struct Hecho: Vista {
  let r: Registro
  var clase: Clase { Clase(r.texto("clase")) }
  var titulo: String { r.texto("titulo") ?? clase.nombre }
  /// La rutina que cumple. Nil si fue algo extra.
  var rutina: String? { r.texto("rutina") }
  var fecha: String { r.texto("fecha") ?? "" }
  var persona: String? { r.texto("persona") }
  var nota: String? { r.texto("nota") }
  var pipi: Bool { r.si("pipi") }
  var popo: Bool { r.si("popo") }
  var inicio: Date { Date(ms: r.entero("inicio") ?? r.marca.ms) }
  var fin: Date? { r.entero("fin").map(Date.init(ms:)) }
  var duracion: TimeInterval? { fin?.timeIntervalSince(inicio) }
}

/// Lo que se dice al marcar algo, y que después se puede corregir.
struct Detalles: Equatable {
  var clase: Clase
  var inicio: Date
  /// Solo en los paseos. Nil si no se sabe.
  var duracion: TimeInterval?
  var persona: String?
  var pipi = false
  var popo = false
  var nota = ""

  /// Escribir los mismos minutos no pierde los segundos.
  var minutos: Int? {
    get { duracion.map { Int(($0 / 60).rounded()) } }
    set { if newValue != minutos { duracion = newValue.map { Double($0 * 60) } } }
  }

  var datos: Datos {
    let paseo = clase == .paseo
    return [
      "clase": .texto(clase.rawValue), "inicio": .entero(inicio.ms),
      "fin": duracion.flatMap { paseo && $0 > 0 ? .entero(inicio.addingTimeInterval($0).ms) : nil }
        ?? .nulo,
      "persona": Valor(persona), "pipi": paseo && pipi ? true : .nulo,
      "popo": paseo && popo ? true : .nulo, "nota": Valor(nota.oNada),
    ]
  }
}

extension Detalles {
  init(_ h: Hecho) {
    self.init(
      clase: h.clase, inicio: h.inicio, duracion: h.duracion, persona: h.persona, pipi: h.pipi,
      popo: h.popo, nota: h.nota ?? "")
  }
}

/// Una tarea que ese día no iba. El horario sigue igual los demás días. Su id sale
/// de los dos datos: así dos teléfonos no la quitan dos veces.
struct Quitada: Vista {
  let r: Registro
  var rutina: String? { r.texto("rutina") }
  var fecha: String? { r.texto("fecha") }

  static func id(_ rutina: String, _ fecha: String) -> String { "no-\(rutina)-\(fecha)" }
}

/// Una foto de algo que se hizo. El registro dice de qué; la imagen va aparte, en un
/// archivo con el mismo id. Es un registro por foto para que dos personas puedan
/// sumar a lo mismo sin pisarse.
///
/// Un video es una foto, su portada, con el video en otro archivo. Las versiones que no
/// conocen los videos muestran la portada.
struct FotoHecho: Vista {
  let r: Registro
  var hecho: String? { r.texto("hecho") }
  var persona: String? { r.texto("persona") }
  var esVideo: Bool { r.si("video") }

  /// El nombre del archivo del video.
  static func delVideo(_ id: String) -> String { id + sufijo }
  static let sufijo = "-video"

  /// Ancho dividido en alto, para dejarle su lugar antes de que llegue.
  var proporcion: Double? { r.decimal("proporcion") }
  /// Si se volvió a encuadrar. Si no, vale el que trae la imagen.
  var recorte: Recorte? { Recorte(r.texto("encuadre")) }
  /// Cuándo se sumó. Encuadrarla de nuevo no la cambia de lugar.
  var puesta: Marca { r.texto("puesta").flatMap(Marca.init) ?? r.marca }

  static let maximas = 10
  static let lado: CGFloat = 1600
}

/// Una foto que todavía no se guarda, o un video con su portada.
struct Captura: Equatable {
  let jpg: Data
  /// Ya comprimido. Al guardarlo se mueve de ahí.
  var video: URL?
}

struct Salud: Vista {
  let r: Registro
  var clase: ClaseSalud { ClaseSalud(r.texto("clase")) }
  var titulo: String { r.texto("titulo") ?? clase.nombre }
  /// Cuándo se hizo. Nil si solo está agendado.
  var fecha: String? { r.texto("fecha") }
  /// Cuándo toca (de nuevo).
  var proxima: String? { r.texto("proxima") }
  /// El registro pendiente que este dejó hecho.
  var cumple: String? { r.texto("cumple") }
  var nota: String? { r.texto("nota") }
  var lugar: String? { r.texto("lugar") }

  // Lo que trae el carnet de papel, con la etiqueta que se pega del frasco.
  var dosis: String? { r.texto("dosis") }
  var producto: String? { r.texto("producto") }
  var serie: String? { r.texto("serie") }
  var vence: String? { r.texto("vence") }

  /// «Séxtuple · 2ª dosis».
  var conDosis: String { [titulo, dosis].compactMap { $0 }.joined(separator: " · ") }
  /// La dosis anotada es la que ya se puso: sirve para lo que viene solo si aún no se hace.
  var loQueToca: String { fecha == nil ? conDosis : titulo }

  var grupo: String { "\(clase.rawValue)|\(titulo.recortado.lowercased())" }

  /// La foto va en un registro aparte, con id derivado: así editar el control
  /// no vuelve a copiar la imagen y dos teléfonos no crean fotos duplicadas.
  var idFoto: String { "foto-\(id)" }

  /// Lo que pesaba ese día. Es un peso más de su curva, no una copia.
  var idPeso: String { Self.pesoDe + id }
  static let pesoDe = "peso-"
}

struct Veterinario: Vista {
  let r: Registro
  var nombre: String { r.texto("nombre") ?? "Veterinario" }
  var telefono: String? { r.texto("telefono") }
  var direccion: String? { r.texto("direccion") }
  var urgencia: Bool { r.si("urgencia") }
}

struct Peso: Vista {
  let r: Registro
  var fecha: String { r.texto("fecha") ?? "" }
  var kg: Double { r.decimal("kg") ?? 0 }
}
