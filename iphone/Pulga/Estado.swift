import Foundation
import Observation

/// Lo que la app le pide al teléfono. En las pruebas no hace nada.
@MainActor protocol Servicios {
  /// Vuelve a programar los avisos.
  func alCambiar(_ pulga: Pulga)
  func paseoEmpezo(_ nombre: String, _ inicio: Date)
  func paseoTermino()
  func pedirPermiso() async
  /// Si los avisos de este teléfono van a sonar.
  func avisosPermitidos() async -> Bool
  /// Suena ahora en este teléfono.
  func avisar(_ n: Novedad)
}

enum Conexion { case alDia, sinConexion, lleno }

@MainActor @Observable final class Pulga {
  private(set) var ajustes: Ajustes
  private(set) var hogares: [Hogar]
  private(set) var avisosApagados = false
  private(set) var conexion = Conexion.alDia
  /// Cambia cada vez que se sincroniza con señal, para volver a buscar las fotos que faltan.
  private(set) var vuelta = 0
  /// El servidor no acepta más fotos de paseos. Las nuevas quedan en este teléfono.
  private(set) var fotosLlenas = false
  /// Lo mismo con los videos, que tienen su propio espacio.
  private(set) var videosLlenos = false
  /// Se muestra si el teléfono no pudo guardar, por ejemplo por falta de espacio.
  var falla: String?

  /// Por dónde le llegan notificaciones a este teléfono, cuando ya se sabe.
  @ObservationIgnored var destino: (plataforma: String, token: String)?
  @ObservationIgnored let ahora: () -> Date
  private let almacen: Almacen
  private let servicios: Servicios
  private let red: Red
  @ObservationIgnored private var sincronizando: Task<Void, Never>?
  @ObservationIgnored private var espera: Task<Void, Never>?
  @ObservationIgnored private var subiendo: Task<Void, Never>?
  /// Para que reintentar una invitación con mala señal no la dé por usada.
  @ObservationIgnored private var tokens: [String: String] = [:]

  init(
    _ almacen: Almacen, _ servicios: Servicios, _ red: Red, ahora: @escaping () -> Date = Date.init
  ) {
    self.almacen = almacen
    self.servicios = servicios
    self.red = red
    self.ahora = ahora
    ajustes = almacen.leerAjustes()
    hogares = almacen.leerHogares()
    // Si el teléfono se reinició a medio paseo, el cronómetro vuelve a salir.
    if let p = ajustes.paseo, let h = hogares.first(where: { $0.id == p.hogar }) {
      servicios.paseoEmpezo(h.mascota?.nombre ?? "Tu mascota", p.inicio)
    }
  }

  var hogar: Hogar? { hogares.first { $0.id == ajustes.hogarActivo } ?? hogares.first }
  var yo: Persona? { hogar.flatMap(yoEn) }
  func yoEn(_ h: Hogar) -> Persona? { h.persona(ajustes.yo[h.id]) }
  var soyDueno: Bool { yo?.rol == .dueno }
  func puedo(_ tipo: String) -> Bool { yo?.rol.edita(tipo) ?? false }

  /// La app volvió a primer plano: se corre la ventana de avisos programados.
  func refrescar() async {
    servicios.alCambiar(self)
    avisosApagados = await !servicios.avisosPermitidos()
  }

  func pedirPermiso() async {
    await servicios.pedirPermiso()
    await refrescar()
  }

  // MARK: Hogares y personas

  func crearHogar(mascota: Datos, miNombre: String, compartirFicha: Bool = false) {
    var h = Hogar()
    h.guardar(Tipo.mascota, mascota, equipo: ajustes.equipo, ahora: ahora())
    let yo = h.guardar(
      Tipo.persona, ["nombre": .texto(miNombre), "rol": "dueno", "color": 0],
      equipo: ajustes.equipo, ahora: ahora())
    hogares.append(h)
    guardarHogar(h)
    cambiarAjustes {
      $0.hogarActivo = h.id
      $0.yo[h.id] = yo.id
    }
    if compartirFicha { self.compartirFicha(true) }
  }

  /// La ficha sin nombres de la mascota activa. Apagarla la borra del servidor.
  func compartirFicha(_ si: Bool) {
    guard soyDueno, let h = hogar, let id = h.idFicha, si != (h.secretoFicha != nil) else { return }
    if si {
      guardar(Tipo.ficha, ["secreto": .texto(Secreto.nuevo())], id: id)
    } else {
      borrar(id)
    }
  }

  func activar(_ h: Hogar) { cambiarAjustes { $0.hogarActivo = h.id } }

  /// Saca un hogar de este teléfono. Los demás conservan su copia.
  func olvidar(_ h: Hogar) {
    if let e = h.enlace, e.creada, let yo = ajustes.yo[h.id] {
      // Si no hay señal no importa: este teléfono ya no guarda el token.
      Task { [red] in _ = try? await red.pedir("DELETE", "manadas/\(h.id)/miembros/\(yo)", token: e.token, nil) }
    }
    if ajustes.paseo?.hogar == h.id { descartarPaseo() }
    // Si no queda otro dueño que la mantenga, su ficha se borra del servidor.
    let hayOtro = h.enlace?.creada == true && h.personas.filter { $0.rol == .dueno }.count > 1
    let ficha = hayOtro ? nil : ajustes.fichas[h.id]
    hogares.removeAll { $0.id == h.id }
    cambiarAjustes {
      $0.yo[h.id] = nil
      $0.fichas[h.id] = nil
      if let ficha { $0.fichasPorBorrar.append(ficha.secreto) }
      if $0.hogarActivo == h.id { $0.hogarActivo = hogares.first?.id }
    }
    almacen.borrarHogar(h.id)
    if ficha != nil { sincronizarPronto() }
  }

  // MARK: Datos

  /// Guarda en el hogar activo. Al editar conserva los campos que no se tocan,
  /// incluidos los que agregue una versión más nueva; un nulo borra el campo.
  @discardableResult
  func guardar(_ tipo: String, _ datos: Datos, id: String? = nil) -> Registro? {
    cambiarHogar { h in
      let antes = h[id]
      let r = h.guardar(
        tipo, (antes?.datos ?? [:]).merging(datos) { $1 }, id: id, equipo: ajustes.equipo,
        ahora: ahora())
      if h.enlace?.creada == true, let yo = yoEn(h),
        let n = h.novedad(de: r, antes: antes, yo: yo, ahora: ahora())
      {
        h.contar(n)
      }
      if tipo == Tipo.persona, let antes, h.enlace?.creada == true {
        let rol = Persona(r: r).rol
        if rol != Persona(r: antes).rol { h.enlace?.porRol[r.id] = rol.rawValue }
      }
      return r
    }
  }

  func borrar(_ id: String) {
    cambiarHogar { h in
      if let p = h.persona(id) {
        h.enlace?.porSacar.append(id)
        h.borrar(p.idCara, equipo: ajustes.equipo, ahora: ahora())
      }
      // Un cuidador no puede borrar la foto que otro sumó a su paseo; lo hará un dueño.
      for f in h.fotos(de: id) where puedeBorrar(f) { quitar(f, de: &h) }
      if let f = h.fotos.first(where: { $0.id == id }) {
        quitar(f, de: &h)
      } else {
        h.borrar(id, equipo: ajustes.equipo, ahora: ahora())
      }
      // Se deshizo antes de que saliera: no hay nada que contar.
      h.novedades.removeAll { $0.id == "aviso-\(id)" }
    }
  }

  /// Lo que queda al marcarla de un toque. Si es de otro día, a la hora en que tocaba.
  func detalles(_ t: Tarea) -> Detalles {
    Detalles(
      clase: t.rutina.clase, inicio: t.cuando.iso == ahora().iso ? ahora() : t.cuando,
      persona: yo?.id)
  }

  func marcar(_ t: Tarea, _ d: Detalles? = nil, fotos: [Captura] = []) {
    guard let h = hogar else { return }
    hacer(
      t.rutina.titulo, t.rutina.id, d ?? detalles(t),
      fotos: guardarFotos(fotos.prefix(FotoHecho.maximas), en: h.id))
  }

  /// Guarda solo lo que cambió, para no pisar lo que otro teléfono haya corregido mientras tanto.
  func corregir(_ h: Hecho, _ d: Detalles) {
    // La desmarcaron en otro teléfono: no vuelve a aparecer.
    guard hogar?[h.id] != nil else { return }
    var cambios = d.datos.filter { (h.r.datos[$0.key] ?? .nulo) != $0.value }
    if cambios.isEmpty { return }
    if d.clase != h.clase { cambios["titulo"] = .texto(tituloExtra(d.clase)) }
    guardar(Tipo.hecho, cambios, id: h.id)
  }

  private func hacer(_ titulo: String, _ rutina: String?, _ d: Detalles, fotos: [String]) {
    let id = UUID().uuidString.lowercased()
    // Las fotos van antes para que la novedad las cuente.
    for f in fotos { anotarFoto(f, de: id) }
    guardar(
      Tipo.hecho,
      d.datos.merging([
        "titulo": .texto(titulo), "rutina": Valor(rutina), "fecha": .texto(d.inicio.iso),
      ]) { $1 }, id: id)
  }

  private func tituloExtra(_ c: Clase) -> String { c == .otra ? "Nota" : "\(c.nombre) extra" }

  func puedeDeshacer(_ h: Hecho) -> Bool { puedo(Tipo.hecho) || h.persona == yo?.id }

  /// Algo que no es parte de la rutina.
  func anotar(_ clase: Clase, nota: String?, fotos: [Captura]) {
    guard let h = hogar else { return }
    hacer(
      tituloExtra(clase), nil,
      Detalles(clase: clase, inicio: ahora(), persona: yo?.id, nota: nota ?? ""),
      fotos: guardarFotos(fotos.prefix(FotoHecho.maximas), en: h.id))
  }

  /// Saca la tarea de ese día. El horario no cambia.
  func quitar(_ t: Tarea) {
    let fecha = t.cuando.iso
    guardar(
      Tipo.quitada,
      ["rutina": .texto(t.rutina.id), "fecha": .texto(fecha), "persona": Valor(yo?.id)],
      id: Quitada.id(t.rutina.id, fecha))
  }

  func devolver(_ r: Rutina, _ dia: Date) { borrar(Quitada.id(r.id, dia.iso)) }

  // MARK: Fotos

  /// Cada quien la suya; los dueños, la de todos. Sin foto, la quita.
  func ponerFoto(_ jpg: String?, a p: Persona) {
    poner(jpg, Tipo.cara, p.idCara, ["persona": .texto(p.id)])
  }

  func ponerFotoManada(_ jpg: String?) { poner(jpg, Tipo.manada, Hogar.idFotoManada) }

  private func poner(_ jpg: String?, _ tipo: String, _ id: String, _ datos: Datos = [:]) {
    if let jpg {
      guardar(tipo, datos.merging(["jpg": .texto(jpg)]) { $1 }, id: id)
    } else {
      borrar(id)
    }
  }

  func puedeBorrar(_ f: FotoHecho) -> Bool { puedo(Tipo.fotoHecho) || f.persona == yo?.id }

  /// Suma fotos a algo que ya se marcó.
  func agregarFotos(_ nuevas: [Captura], a hecho: Hecho) {
    guard let h = hogar else { return }
    let caben = max(0, FotoHecho.maximas - h.fotos(de: hecho.id).count)
    for id in guardarFotos(nuevas.prefix(caben), en: h.id) { anotarFoto(id, de: hecho.id) }
  }

  /// Suma fotos al paseo en curso. Quedan guardadas aunque se cierre la app.
  func agregarFotos(_ nuevas: [Captura]) {
    guard let p = paseo else { return }
    let ids = guardarFotos(nuevas.prefix(max(0, FotoHecho.maximas - p.fotos.count)), en: p.hogar)
    cambiarAjustes { $0.paseo?.fotos += ids }
  }

  func quitarFotoDelPaseo(_ id: String) {
    guard let p = paseo else { return }
    cambiarAjustes { $0.paseo?.fotos.removeAll { $0 == id } }
    almacen.borrarFoto(id, de: p.hogar)
  }

  private func guardarFotos(_ nuevas: some Sequence<Captura>, en hogar: String) -> [String] {
    nuevas.compactMap { c in
      let id = UUID().uuidString.lowercased()
      let guardada = intentar {
        if let v = c.video { try almacen.guardarVideo(v, id, de: hogar) }
        try almacen.guardarFoto(c.jpg, id, de: hogar)
      }
      if !guardada { almacen.borrarFoto(id, de: hogar) }
      return guardada ? id : nil
    }
  }

  private func anotarFoto(_ id: String, de hecho: String) {
    let forma = hogar.flatMap { almacen.foto(id, de: $0.id) }.flatMap { proporcionDe($0) }
    guardar(
      Tipo.fotoHecho,
      [
        "hecho": .texto(hecho), "persona": Valor(yo?.id), "proporcion": forma.map(Valor.decimal) ?? .nulo,
        "video": esVideo(id) ? .logico(true) : .nulo,
      ], id: id)
  }

  /// Las del paseo en curso todavía no tienen registro.
  func esVideo(_ id: String) -> Bool {
    guard let h = hogar else { return false }
    return h[id].map { FotoHecho(r: $0).esVideo } ?? (almacen.video(id, de: h.id) != nil)
  }

  /// Cambia qué parte se ve. La imagen no se toca ni se vuelve a subir.
  func encuadrar(_ id: String, _ jpg: Data) {
    // La pueden haber borrado mientras se encuadraba.
    guard let f = hogar?[id].map(FotoHecho.init(r:)) else { return }
    let r = recorteDe(jpg) ?? Recorte()
    guardar(
      Tipo.fotoHecho,
      [
        "encuadre": .texto(r.texto), "proporcion": proporcionDe(jpg, r).map(Valor.decimal) ?? .nulo,
        "puesta": .texto("\(f.puesta)"),
      ], id: id)
  }

  private func quitar(_ f: FotoHecho, de h: inout Hogar) {
    h.borrar(f.id, equipo: ajustes.equipo, ahora: ahora())
    // Aunque no haya alcanzado a subir: puede ir en camino.
    h.enlace?.fotosPorBorrar.append(f.id)
    almacen.borrarFoto(f.id, de: h.id)
    // Puede que ahora sí quepan los que esperaban.
    if f.esVideo { videosLlenos = false }
  }

  /// La imagen, de este teléfono o del servidor. Nil si no hay señal o si quien la
  /// sacó todavía no la sube.
  func foto(_ id: String) async -> Data? {
    guard let h = hogar else { return nil }
    if let jpg = almacen.foto(id, de: h.id) { return jpg }
    guard let e = h.enlace, e.creada, let cifrado = Cifrado(clave: e.clave, hogar: h.id),
      let datos = try? await red.bajar("manadas/\(h.id)/fotos/\(id)", token: e.token),
      let jpg = cifrado.abrirFoto(datos, id: id)
    else { return nil }
    // Si la borraron mientras bajaba, no se guarda.
    if hogares.first(where: { $0.id == h.id })?[id] != nil {
      try? almacen.guardarFoto(jpg, id, de: h.id, subida: true)
    }
    return jpg
  }

  /// El archivo del video, de este teléfono o del servidor. Nil por lo mismo que `foto`.
  func video(_ id: String) async -> URL? {
    guard let h = hogar else { return nil }
    if let ya = almacen.video(id, de: h.id) { return ya }
    guard let e = h.enlace, e.creada, let cifrado = Cifrado(clave: e.clave, hogar: h.id),
      let bajado = try? await red.bajarArchivo(
        "manadas/\(h.id)/fotos/\(FotoHecho.delVideo(id))", token: e.token)
    else { return nil }
    let abierto = Self.temporal()
    defer { [bajado, abierto].forEach { try? FileManager.default.removeItem(at: $0) } }
    let bien = await Task.detached { (try? cifrado.abrirVideo(bajado, en: abierto, id: id)) != nil }.value
    // Si lo borraron mientras bajaba, no se guarda.
    guard bien, hogares.first(where: { $0.id == h.id })?[id] != nil else { return nil }
    try? almacen.guardarVideo(abierto, id, de: h.id, subido: true)
    return almacen.video(id, de: h.id)
  }

  private static func temporal() -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  }

  // MARK: Paseo

  var paseo: PaseoEnCurso? {
    ajustes.paseo.flatMap { $0.hogar == hogar?.id ? $0 : nil }
  }

  /// Si no se dice cuál es, cuenta como el que tocaba a esta hora.
  func empezarPaseo(_ rutina: Rutina? = nil) {
    guard ajustes.paseo == nil, let h = hogar else { return }
    let inicio = ahora()
    let rutina = rutina ?? h.paseoQueToca(ahora: inicio)
    cambiarAjustes { $0.paseo = PaseoEnCurso(hogar: h.id, inicio: inicio, rutina: rutina?.id) }
    servicios.paseoEmpezo(h.mascota?.nombre ?? "Tu mascota", inicio)
  }

  func terminarPaseo(pipi: Bool, popo: Bool, nota: String?) {
    guard let p = paseo, let h = hogar else { return }
    // Primero se guarda y después se cierra: si algo falla, no se pierde.
    hacer(
      h[p.rutina]?.texto("titulo") ?? "Paseo", p.rutina,
      Detalles(
        clase: .paseo, inicio: p.inicio, duracion: ahora().timeIntervalSince(p.inicio),
        persona: yo?.id, pipi: pipi, popo: popo, nota: nota ?? ""),
      fotos: p.fotos)
    cerrarPaseo()
  }

  func descartarPaseo() {
    if let p = ajustes.paseo { p.fotos.forEach { almacen.borrarFoto($0, de: p.hogar) } }
    cerrarPaseo()
  }

  private func cerrarPaseo() {
    cambiarAjustes { $0.paseo = nil }
    servicios.paseoTermino()
  }

  // MARK: Sincronizar

  /// Junta varios cambios seguidos en un solo pedido.
  private func sincronizarPronto() {
    guard
      hogar?.enlace != nil || hogar?.secretoFicha != nil || !ajustes.fichas.isEmpty
        || !ajustes.fichasPorBorrar.isEmpty
    else { return }
    espera?.cancel()
    espera = Task {
      try? await Task.sleep(for: .seconds(1))
      if !Task.isCancelled { await sincronizar() }
    }
  }

  /// Sube lo pendiente y trae lo nuevo. Sin señal no pasa nada: todo sigue
  /// guardado y se manda la próxima vez.
  func sincronizar() async {
    while let t = sincronizando { await t.value }
    let t = Task {
      for h in hogares {
        do { try await sincronizar(h.id) } catch { conexion = .sinConexion }
      }
      // Sin señal quedan para la próxima.
      try? await mandarFichas()
      sincronizando = nil
    }
    sincronizando = t
    await t.value
    Task { await subirVideos() }
  }

  /// Aparte de lo demás: un video tarda, y mientras tanto lo que se marca tiene que llegar igual.
  func subirVideos() async {
    if let t = subiendo { return await t.value }
    let t = Task {
      for id in hogares.map(\.id) {
        while let video = videoPorSubir(id), await subirVideo(video, de: id) {}
      }
      subiendo = nil
    }
    subiendo = t
    await t.value
  }

  private func videoPorSubir(_ id: String) -> String? {
    guard !videosLlenos, let h = hogares.first(where: { $0.id == id }), let e = h.enlace, e.creada, !e.fuera
    else { return nil }
    // Los del paseo en curso esperan a que termine.
    return almacen.videosSinSubir(id).first { h[$0] != nil }
  }

  /// Falso si hay que dejarlo para la próxima vuelta.
  private func subirVideo(_ video: String, de id: String) async -> Bool {
    guard let e = hogares.first(where: { $0.id == id })?.enlace, let cifrado = Cifrado(clave: e.clave, hogar: id),
      let abierto = almacen.video(video, de: id)
    else { return false }
    let cerrado = Self.temporal()
    defer { try? FileManager.default.removeItem(at: cerrado) }
    guard await Task.detached(operation: { (try? cifrado.cerrarVideo(abierto, en: cerrado, id: video)) != nil }).value,
      let r = try? await red.subir(
        "manadas/\(id)/fotos/\(FotoHecho.delVideo(video))", token: e.token, archivo: cerrado)
    else { return false }
    if r.estado == 413 { videosLlenos = true }
    guard r.estado == 200 else { return false }
    if hogares.first(where: { $0.id == id })?[video] != nil {
      try? almacen.guardarVideo(abierto, video, de: id, subido: true)
    } else {
      // La quitaron mientras subía, quizás desde otro teléfono: que no quede en el servidor.
      cambiar(id) { $0.enlace?.fotosPorBorrar.append(video) }
      sincronizarPronto()
    }
    return true
  }

  private func sincronizar(_ id: String) async throws {
    var falta = true
    while falta {
      try await cambiarRoles(id)
      guard let h = hogares.first(where: { $0.id == id }), let e = h.enlace, e.creada, !e.fuera,
        let cifrado = Cifrado(clave: e.clave, hogar: id)
      else { return }
      let lote = h.lote(cifrado)
      let novedades = h.novedades.suffix(20)
      let avisos = novedades.filter { $0.cuando.minutos(Novedad.dura) > ahora() }
        .compactMap { n in
          (try? cifrado.cerrar(n.registro)).map {
            ["id": n.id, "para": n.para.rawValue, "contenido": $0]
          }
        }
      let r = try await red.pedir(
        "POST", "manadas/\(id)/sync", token: e.token,
        [
          "desde": e.hasta, "avisos": avisos,
          "cambios": lote.map {
            [
              "id": $0.registro.id, "contenido": $0.contenido,
              "privado": $0.registro.tipo == Tipo.foto,
            ]
          },
        ])
      switch r.estado {
      case 200: conexion = .alDia
      case 401:
        cambiar(id) { $0.enlace?.fuera = true }
        return
      case 413:
        conexion = .lleno
        return
      default: throw Problema.sinConexion
      }
      let llegaron = (r.json["registros"] as? [[String: Any]] ?? []).compactMap {
        j -> (Registro, String, Rol)? in
        guard let rid = j["id"] as? String, let autor = j["autor"] as? String,
          let contenido = j["contenido"] as? String, let registro = cifrado.abrir(contenido, id: rid)
        else { return nil }
        return (registro, autor, Rol(j["rol"] as? String))
      }
      let hasta = r.json["hasta"] as? Int ?? e.hasta
      // Si le cambiaron el rol, lo que ya no le toca ver sale de su teléfono.
      let soloCuida = r.json["rol"] as? String == Rol.cuidador.rawValue
      let dentro = r.json["dentro"] as? [String] ?? e.dentro
      var repetidas: [Novedad] = []
      if !lote.isEmpty || hasta != e.hasta || !novedades.isEmpty || dentro != e.dentro
        || (soloCuida && h.tienePrivados)
      {
        cambiar(id) { h in
          h.subidos(lote.map(\.registro))
          h.novedades.removeAll { novedades.contains($0) }
          for (registro, autor, rol) in llegaron {
            let nuevo = h.fusionar([registro], autor: (autor, rol)).nuevos > 0
            if nuevo, let yo = yoEn(h), let n = h.repetida(registro, yo: yo, ahora: ahora()) {
              repetidas.append(n)
              h.contar(n)
            }
          }
          if soloCuida { h.olvidarPrivados() }
          h.enlace?.hasta = hasta
          h.enlace?.dentro = dentro
        }
      }
      repetidas.forEach(servicios.avisar)
      let quedan = hogares.first { $0.id == id }?.pendientes.isEmpty == false
      falta = !repetidas.isEmpty || r.json["mas"] as? Bool == true || (!lote.isEmpty && quedan)
    }
    try await sacarPendientes(id)
    try await registrarDestino(id)
    try await sincronizarFotos(id)
  }

  /// Sube las fotos que faltan y borra del servidor las que se quitaron.
  private func sincronizarFotos(_ id: String) async throws {
    guard let h = hogares.first(where: { $0.id == id }), let e = h.enlace,
      let cifrado = Cifrado(clave: e.clave, hogar: id)
    else { return }
    if yoEn(h)?.rol == .dueno, !h.fotosSueltas.isEmpty {
      cambiar(id) { h in h.fotosSueltas.forEach { quitar($0, de: &h) } }
      sincronizarPronto()
    }
    limpiarFotos(id)
    var llenas = false
    for foto in almacen.fotosSinSubir(id) {
      // Las del paseo en curso esperan a que termine.
      guard hogares.first(where: { $0.id == id })?[foto] != nil,
        let jpg = almacen.foto(foto, de: id)
      else { continue }
      let r = try await red.subir(
        "manadas/\(id)/fotos/\(foto)", token: e.token, cifrado.cerrarFoto(jpg, id: foto))
      switch r.estado {
      case 200:
        // Si la quitaron mientras subía, ya está anotada para borrarse.
        if hogares.first(where: { $0.id == id })?[foto] != nil {
          try almacen.guardarFoto(jpg, foto, de: id, subida: true)
          almacen.fotoSubida(foto, de: id)
        }
      case 413: llenas = true
      // Muchas seguidas: el resto va en la próxima vuelta.
      case 429: return
      default: throw Problema.sinConexion
      }
      if llenas { break }
    }
    if fotosLlenas != llenas { fotosLlenas = llenas }
    vuelta += 1
    while let foto = hogares.first(where: { $0.id == id })?.enlace?.fotosPorBorrar.first {
      let r = try await red.pedir("DELETE", "manadas/\(id)/fotos/\(foto)", token: e.token, nil)
      guard [200, 403].contains(r.estado) else { throw Problema.sinConexion }
      cambiar(id) { $0.enlace?.fotosPorBorrar.removeAll { $0 == foto } }
    }
  }

  /// Borra de este teléfono las que quitó otra persona.
  private func limpiarFotos(_ id: String) {
    guard let h = hogares.first(where: { $0.id == id }) else { return }
    let sirven = Set(h.fotos.map(\.id) + (ajustes.paseo?.fotos ?? []))
    for f in almacen.fotosGuardadas(id) where !sirven.contains(f) { almacen.borrarFoto(f, de: id) }
  }

  /// Le dice al servidor a dónde mandar las notificaciones de esta manada.
  private func registrarDestino(_ id: String) async throws {
    guard let destino, let e = hogares.first(where: { $0.id == id })?.enlace,
      e.push != destino.token
    else { return }
    let r = try await red.pedir(
      "POST", "manadas/\(id)/telefono", token: e.token,
      ["plataforma": destino.plataforma, "destino": destino.token])
    if r.estado == 200 { cambiar(id) { $0.enlace?.push = destino.token } }
  }

  /// Manda las fichas que cambiaron y borra las que se apagaron. Solo desde los
  /// teléfonos de los dueños.
  private func mandarFichas() async throws {
    for h in hogares where yoEn(h)?.rol == .dueno && h.enlace?.fuera != true {
      let previa = ajustes.fichas[h.id]
      if let previa, previa.secreto != h.secretoFicha {
        cambiarAjustes {
          $0.fichas[h.id] = nil
          $0.fichasPorBorrar.append(previa.secreto)
        }
      }
      guard let secreto = h.secretoFicha, let ficha = h.ficha(),
        let datos = try? JSONSerialization.data(withJSONObject: ficha, options: .sortedKeys)
      else { continue }
      let nueva = FichaEnviada(secreto: secreto, contenido: String(decoding: datos, as: UTF8.self))
      if nueva == previa { continue }
      let r = try await red.pedir("PUT", "fichas", token: secreto, ficha)
      guard r.estado == 200 else { throw Problema.sinConexion }
      // Si la quitaron mientras se mandaba, queda anotada para borrarse.
      cambiarAjustes {
        if hogares.contains(where: { $0.id == h.id }) {
          $0.fichas[h.id] = nueva
        } else {
          $0.fichasPorBorrar.append(secreto)
        }
      }
    }
    for secreto in ajustes.fichasPorBorrar {
      let r = try await red.pedir("DELETE", "fichas", token: secreto, nil)
      guard r.estado == 200 else { throw Problema.sinConexion }
      cambiarAjustes { $0.fichasPorBorrar.removeAll { $0 == secreto } }
    }
  }

  /// Va antes que los datos: si la persona se entera primero por ellos, lo que haga mientras
  /// tanto llega con su rol anterior y los demás teléfonos no se lo aceptan.
  private func cambiarRoles(_ id: String) async throws {
    while let e = hogares.first(where: { $0.id == id })?.enlace, e.creada, !e.fuera,
      let (persona, rol) = e.porRol.first
    {
      let r = try await red.pedir(
        "POST", "manadas/\(id)/miembros/\(persona)", token: e.token, ["rol": rol])
      // Lo sacaron de la manada: se entera al pedir los datos.
      if r.estado == 401 { return }
      guard [200, 403].contains(r.estado) else { throw Problema.sinConexion }
      cambiar(id) { if $0.enlace?.porRol[persona] == rol { $0.enlace?.porRol[persona] = nil } }
    }
  }

  private func sacarPendientes(_ id: String) async throws {
    while let e = hogares.first(where: { $0.id == id })?.enlace, let persona = e.porSacar.first {
      let r = try await red.pedir("DELETE", "manadas/\(id)/miembros/\(persona)", token: e.token, nil)
      guard [200, 403].contains(r.estado) else { throw Problema.sinConexion }
      cambiar(id) { $0.enlace?.porSacar.removeAll { $0 == persona } }
    }
  }

  /// Un enlace para que `p` entre a la manada. Sirve una vez y dura siete días.
  func invitar(_ p: Persona) async throws -> Invitacion {
    guard let h = hogar, let yo else { throw Problema.sinConexion }
    if h.enlace == nil { cambiar(h.id) { $0.enlace = Enlace() } }
    let e = hogares.first { $0.id == h.id }!.enlace!
    if !e.creada {
      try await exigir(red.pedir("POST", "manadas/\(h.id)", token: e.token, ["persona": yo.id]))
      cambiar(h.id) { $0.enlace?.creada = true }
    }
    // Primero los datos: quien entra tiene que encontrar algo.
    await sincronizar()
    guard conexion == .alDia else {
      throw conexion == .lleno
        ? Problema("No queda espacio para sincronizar. Borra fotos antiguas de la ficha.")
        : Problema.sinConexion
    }
    let codigo = Secreto.nuevo()
    try await exigir(
      red.pedir(
        "POST", "manadas/\(h.id)/invitaciones", token: e.token,
        ["codigo": codigo, "persona": p.id, "rol": p.rol.rawValue]))
    return Invitacion(hogar: h.id, codigo: codigo, clave: e.clave)
  }

  /// Entra a una manada con el enlace que mandó un dueño.
  func entrar(_ i: Invitacion) async throws {
    func previo() -> Hogar? { hogares.first { $0.id == i.hogar && $0.enlace?.fuera != true } }
    // Quizás lo sacaron para invitarlo de nuevo y este teléfono todavía no lo sabe.
    if previo() != nil { await sincronizar() }
    if let previo = previo() {
      let m = previo.mascota?.nombre ?? "esta mascota"
      throw Problema("Ya estás en la manada de \(m). Si el enlace es para otra persona, ábrelo en su teléfono.")
    }
    let token = tokens[i.codigo] ?? Secreto.nuevo()
    tokens[i.codigo] = token
    let r: Respuesta
    do {
      r = try await red.pedir("POST", "manadas/\(i.hogar)/entrar", token: token, ["codigo": i.codigo])
    } catch { throw Problema.sinConexion }
    if r.estado == 410 {
      throw Problema("Esta invitación ya se usó o venció. Pide que te manden otra.")
    }
    try exigir(r)
    guard let persona = r.json["persona"] as? String else { throw Problema.sinConexion }
    // Lo que había de antes se vuelve a traer completo.
    hogares.removeAll { $0.id == i.hogar }
    let h = Hogar(i.hogar, enlace: Enlace(token: token, clave: i.clave))
    hogares.append(h)
    guardarHogar(h)
    cambiarAjustes {
      $0.hogarActivo = h.id
      $0.yo[h.id] = persona
    }
    await sincronizar()
    // Con los datos ya aquí, los dueños se enteran de quién entró.
    if let h = hogares.first(where: { $0.id == i.hogar }), let yo = yoEn(h) {
      cambiar(h.id) { $0.contar(h.entro(yo, ahora: ahora())) }
      await sincronizar()
    }
  }

  private func exigir(_ r: Respuesta) throws {
    guard r.estado == 200 else {
      throw r.estado == 429 || r.estado >= 500
        ? Problema("El servidor no pudo responder. Intenta de nuevo en un minuto.")
        : Problema("No se pudo completar. Actualiza Pulga e intenta de nuevo.")
    }
  }

  // MARK: Interno

  @discardableResult
  private func cambiarHogar<T>(_ cambio: (inout Hogar) -> T) -> T? {
    guard var h = hogar, let i = hogares.firstIndex(where: { $0.id == h.id }) else { return nil }
    let resultado = cambio(&h)
    hogares[i] = h
    guardarHogar(h)
    servicios.alCambiar(self)
    sincronizarPronto()
    return resultado
  }

  /// Como `cambiarHogar`, para lo que llega o se anota al sincronizar.
  private func cambiar(_ id: String, _ cambio: (inout Hogar) -> Void) {
    guard let i = hogares.firstIndex(where: { $0.id == id }) else { return }
    var h = hogares[i]
    cambio(&h)
    hogares[i] = h
    guardarHogar(h)
    servicios.alCambiar(self)
  }

  private func cambiarAjustes(_ cambio: (inout Ajustes) -> Void) {
    var nuevos = ajustes
    cambio(&nuevos)
    ajustes = nuevos
    intentar { try almacen.guardar(nuevos) }
    servicios.alCambiar(self)
  }

  private func guardarHogar(_ h: Hogar) { intentar { try almacen.guardar(h) } }

  @discardableResult
  private func intentar(_ accion: () throws -> Void) -> Bool {
    do {
      try accion()
      return true
    } catch {
      falla = "No se pudo guardar el último cambio. Revisa si queda espacio en el teléfono."
      return false
    }
  }
}
