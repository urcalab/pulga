import SwiftUI

struct PantallaHoy: View {
  private enum Hoja: Identifiable {
    case anotar, terminar, horario
    case hecho(Hecho)
    case tarea(Tarea)
    var id: String {
      switch self {
      case .anotar: "anotar"
      case .terminar: "terminar"
      case .horario: "horario"
      case .hecho(let h): h.id
      case .tarea(let t): t.id
      }
    }
  }

  @Environment(Pulga.self) private var pulga
  @Environment(\.dynamicTypeSize) private var letra
  /// Cuántos días de lo hecho se muestran. Al llegar al final aparecen más.
  @State private var dias = 7
  @State private var hoja: Hoja?
  @State private var marcadas = 0
  @State private var camara = false
  @State private var porBorrar: (hecho: Hecho, verbo: String)?

  var body: some View {
    // Para que algo pase a «atrasado» con la app abierta.
    TimelineView(.everyMinute) { _ in
      if let hogar = pulga.hogar { pantalla(hogar, pulga.ahora()) }
    }
    .sensoryFeedback(.success, trigger: marcadas)
    .sensoryFeedback(.start, trigger: pulga.ajustes.paseo?.inicio) { $1 != nil }
    .fullScreenCover(isPresented: $camara) {
      TraerFotos(origen: .camara, maximo: FotoHecho.lado, conVideo: true) { pulga.agregarFotos($0) }
    }
    .alert(
      "¿\(porBorrar?.verbo ?? "Borrar") «\(porBorrar?.hecho.titulo ?? "")»?",
      isPresented: Binding { porBorrar != nil } set: { if !$0 { porBorrar = nil } },
      presenting: porBorrar
    ) { p in
      Button("Cancelar", role: .cancel) {}
      Button(p.verbo, role: .destructive) { withAnimation { pulga.borrar(p.hecho.id) } }
    } message: { _ in
      Text("También se borran sus fotos y videos.")
    }
    .sheet(item: $hoja) {
      switch $0 {
      case .anotar: AnotarExtra()
      case .terminar: TerminarPaseo()
      case .horario: EditorRutina(rutina: nil)
      case .hecho(let h): EditorHecho(h)
      case .tarea(let t): EditorHecho(t, pulga.detalles(t))
      }
    }
  }

  private func pantalla(_ hogar: Hogar, _ ahora: Date) -> some View {
    let tareas = hogar.tareas(ahora, ahora: ahora)
    let pendientes = tareas.filter { $0.estado != .hecho && $0.id != pulga.paseo?.rutina }
    let feed = hogar.feed(ahora: ahora, dias: dias)
    // Con la letra muy grande se comería la pantalla: ahí se va con el resto.
    let fija = !letra.isAccessibilitySize
    return List {
      if !fija { arriba(hogar, pendientes) }
      if pulga.paseo == nil { acciones }
      if hogar.rutinas.isEmpty {
        Vacio(
          "Todavía no hay horarios. Agrega sus comidas y paseos para que Pulga te avise.",
          boton: pulga.puedo(Tipo.rutina) ? "Agregar un horario" : nil) { hoja = .horario }
      } else if !pendientes.isEmpty {
        titulo("Por hacer")
        ForEach(pendientes) { pendiente($0) }
      } else if pulga.paseo == nil {
        Text(descanso(hogar, ahora, hubo: !tareas.isEmpty)).foregroundStyle(Color.gris).sinLinea()
      }
      quitadas(hogar.quitadas(ahora), ahora)
      ForEach(feed.dias) { d in
        titulo(d.id == ahora.iso ? "Hoy" : d.id == ahora.mas(dias: -1).iso ? "Ayer" : largo(d.dia))
        ForEach(d.publicaciones) { publicacion($0, hogar) }
        if !d.sinMarcar.isEmpty { sinMarcar(d.sinMarcar) }
      }
      if feed.hayMas {
        // Otro cada vez, para que al llegar a él pida los que siguen.
        ProgressView().id(dias).frame(maxWidth: .infinity).sinLinea().onAppear { dias += 7 }
      }
    }
    .environment(\.defaultMinListRowHeight, 28)
    .listaBlanca()
    .refreshable { await pulga.sincronizar() }
    .safeAreaInset(edge: .top, spacing: 0) {
      if fija {
        VStack(spacing: 10) { arriba(hogar, pendientes) }
          .padding(.horizontal, 16).padding(.vertical, 8).background(.white)
      }
    }
  }

  /// Lo que está siempre a la vista: quién es, cuánto falta y, si salieron, el paseo.
  @ViewBuilder private func arriba(_ hogar: Hogar, _ pendientes: [Tarea]) -> some View {
    Cabecera(hogar: hogar, pendientes: pendientes).sinLinea()
    if let paseo = pulga.paseo { enCurso(paseo, hogar) }
  }

  private func titulo(_ t: String) -> some View {
    Text(t).font(.title3.weight(.heavy)).accessibilityAddTraits(.isHeader)
      .listRowInsets(EdgeInsets(top: 20, leading: 16, bottom: 2, trailing: 16)).sinLinea()
  }

  private func largo(_ dia: Date) -> String {
    let t = escribir(dia, "EEEE d 'de' MMMM")
    return t.prefix(1).uppercased() + t.dropFirst()
  }

  private func descanso(_ hogar: Hogar, _ ahora: Date, hubo: Bool) -> String {
    let manana = hogar.proxima(ahora: ahora).map { " Mañana: \($0.rutina.titulo), \($0.rutina.hora)." }
    return (hubo ? "Listo por hoy." : "Hoy no hay nada en la rutina.") + (manana ?? "")
  }

  // MARK: Por hacer

  private func pendiente(_ t: Tarea) -> some View {
    let toca = t.responsable.map { $0.id == pulga.yo?.id ? "te toca a ti" : "le toca a \($0.nombre)" }
    let detalle = [t.rutina.hora, t.yaPaso ? "hoy ya pasó" : nil, toca, t.rutina.detalle]
      .compactMap { $0 }.joined(separator: " · ")
    // Un paseo no se marca de un toque: se sale. El que ya se dio se anota tocando la fila.
    let sale = t.rutina.clase == .paseo
    return Fila(
      t.rutina.titulo, detalle, icono: t.rutina.clase.icono, alerta: t.estado == .atrasado,
      tocar: { hoja = .tarea(t) }
    ) {
      Button {
        if !sale {
          withAnimation { pulga.marcar(t) }
          marcadas += 1
        } else if pulga.ajustes.paseo == nil {
          withAnimation { pulga.empezarPaseo(t.rutina) }
        } else {
          hoja = .tarea(t)
        }
      } label: {
        Circle().strokeBorder(sale ? Color.naranjo : .gris, lineWidth: 2)
          .overlay {
            // El círculo no crece con la letra, así que lo de adentro tampoco.
            if sale {
              Image(systemName: "play.fill").font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.naranjo).offset(x: 1)
            }
          }
          .frame(width: 34, height: 34)
          .frame(width: 44, height: 44)
          .contentShape(.circle)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel("\(sale ? "Empezar" : "Marcar") \(t.rutina.titulo)")
    }
    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    .swipeActions {
      if pulga.puedo(Tipo.quitada) {
        Button("Quitar", systemImage: "trash") { withAnimation { pulga.quitar(t) } }.tint(.rojo)
      }
    }
  }

  /// Lo que se quitó hoy, para devolverlo si fue sin querer.
  @ViewBuilder private func quitadas(_ fuera: [Rutina], _ dia: Date) -> some View {
    if !fuera.isEmpty {
      resumen(
        "\(fuera.count == 1 ? "No va" : "No van"): \(fuera.map(\.titulo).joined(separator: ", "))",
        pulga.puedo(Tipo.quitada) ? "Devolver" : nil, fuera, { "\($0.titulo), \($0.hora)" }
      ) { r in withAnimation { pulga.devolver(r, dia) } }
    }
  }

  private func sinMarcar(_ t: [Tarea]) -> some View {
    resumen(
      "Sin marcar: \(t.map(\.rutina.titulo).joined(separator: ", "))", "Marcar", t,
      { "\($0.rutina.titulo), \($0.rutina.hora)" }) { hoja = .tarea($0) }
  }

  /// Varias cosas en una línea, con un solo botón. Si es más de una, pregunta cuál.
  private func resumen<T: Identifiable>(
    _ texto: String, _ accion: String?, _ cosas: [T], _ nombre: @escaping (T) -> String,
    _ hacer: @escaping (T) -> Void
  ) -> some View {
    HStack {
      Text(texto).font(.subheadline).foregroundStyle(Color.gris)
      Spacer()
      if let accion {
        if cosas.count == 1 {
          Button(accion) { hacer(cosas[0]) }.enLinea()
        } else {
          Menu(accion) { ForEach(cosas) { c in Button(nombre(c)) { hacer(c) } } }.enLinea()
        }
      }
    }
    .sinLinea()
  }

  // MARK: Lo que se hizo

  private func publicacion(_ p: Publicacion, _ hogar: Hogar) -> some View {
    let h = p.hecho
    return VStack(alignment: .leading, spacing: 10) {
      Button { hoja = .hecho(h) } label: {
        VStack(alignment: .leading, spacing: 8) {
          Fila(titulo: h.titulo, detalle: hogar.detalle(h, conNota: false)) {
            Avatar(persona: hogar.persona(h.persona), lado: 44)
              .overlay(alignment: .bottomTrailing) { insignia(h.clase) }
          } final: {
          }
          if let nota = h.nota { Text(nota).fixedSize(horizontal: false, vertical: true) }
        }
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      if !p.fotos.isEmpty { MuestraFotos(ids: p.fotos) }
      if p.veces > 1 {
        Label(
          h.clase == .medicamento
            ? "Se marcó \(p.veces) veces: revisen que no haya sido doble dosis."
            : "Se marcó \(p.veces) veces: puede que haya comido doble.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .font(.subheadline).foregroundStyle(Color.rojo)
      }
    }
    .padding(.vertical, 4)
    .swipeActions(allowsFullSwipe: false) {
      if pulga.puedeDeshacer(h) {
        let verbo = h.rutina == nil ? "Borrar" : "Desmarcar"
        Button(verbo, systemImage: h.rutina == nil ? "trash" : "arrow.uturn.backward") {
          if p.fotos.isEmpty {
            withAnimation { pulga.borrar(h.id) }
          } else {
            porBorrar = (h, verbo)
          }
        }
        .tint(.rojo)
      }
    }
  }

  private func insignia(_ c: Clase) -> some View {
    Image(systemName: c.icono).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
      .frame(width: 22, height: 22).background(Color.naranjo, in: .circle)
      .overlay { Circle().stroke(.white, lineWidth: 2) }
      .offset(x: 5, y: 3)
  }

  // MARK: Paseo

  private var acciones: some View {
    let caja =
      letra.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    return caja {
      Button { withAnimation { pulga.empezarPaseo() } } label: {
        Label("Salir a pasear", systemImage: "pawprint.fill").frame(maxWidth: .infinity)
      }
      .principal().disabled(pulga.ajustes.paseo != nil)
      Button("Anotar") { hoja = .anotar }.secundario()
    }
    .padding(.vertical, 4)
    .sinLinea()
  }

  private func enCurso(_ paseo: PaseoEnCurso, _ hogar: Hogar) -> some View {
    // Sin ViewThatFits: junto con el reloj y el TimelineView de la pantalla se
    // redibuja sin parar y gasta la batería durante todo el paseo.
    Panel {
      if letra.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 10) { reloj(paseo, hogar); terminar; sacarFoto(paseo) }
      } else {
        HStack { reloj(paseo, hogar); Spacer(); sacarFoto(paseo); terminar }
      }
    }
  }

  private func reloj(_ paseo: PaseoEnCurso, _ hogar: Hogar) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(hogar[paseo.rutina]?.texto("titulo") ?? "De paseo").foregroundStyle(Color.gris)
      Text(paseo.inicio, style: .timer).font(.largeTitle.weight(.black)).monospacedDigit()
    }
  }

  @ViewBuilder private func sacarFoto(_ paseo: PaseoEnCurso) -> some View {
    if UIImagePickerController.isSourceTypeAvailable(.camera), paseo.fotos.count < FotoHecho.maximas {
      let n = paseo.fotos.count
      Button { camara = true } label: {
        HStack(spacing: 6) {
          Image(systemName: "camera.fill")
          if n > 0 { Text("\(n)").monospacedDigit() }
        }
      }
      .secundario()
      .accessibilityLabel(n == 0 ? "Sacar foto o video" : "Sacar otra foto o video, van \(n)")
    }
  }

  private var terminar: some View { Button("Terminar") { hoja = .terminar }.principal() }
}

private struct Cabecera: View {
  let hogar: Hogar
  let pendientes: [Tarea]
  @Environment(Pulga.self) private var pulga
  @Environment(\.dynamicTypeSize) private var letra

  var body: some View {
    let caja =
      letra.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
    let atrasadas = pendientes.filter { $0.estado == .atrasado }.count
    let faltan = pendientes.filter(\.falta).count
    caja {
      HStack(spacing: 12) {
        foto
        VStack(alignment: .leading, spacing: 0) {
          Text(hogar.mascota?.nombre ?? "Tu mascota")
            .font(.title2.weight(.black)).lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityAddTraits(.isHeader)
          Text(
            atrasadas > 0
              ? contar(atrasadas, "atrasada", "atrasadas")
              : faltan > 0 ? "\(faltan == 1 ? "Queda" : "Quedan") \(faltan) por hoy" : "Todo al día"
          )
          .font(.subheadline).foregroundStyle(atrasadas > 0 ? Color.rojo : .gris)
        }
      }
      if !letra.isAccessibilitySize { Spacer(minLength: 0) }
      BotonEmergencia()
    }
  }

  @ViewBuilder private var foto: some View {
    let m = hogar.mascota
    let cara = FotoMascota(jpg: m?.foto, lado: 52)
    if let m, pulga.puedo(Tipo.mascota) {
      ElegirFoto(
        maximo: Persona.ladoCara, marco: .redondo,
        jpg: Binding { m.foto } set: { pulga.guardar(Tipo.mascota, ["foto": Valor($0)], id: m.id) }
      ) { cara.conCamara(m.foto == nil) }
      .buttonStyle(.borderless)
      .accessibilityLabel(m.foto == nil ? "Poner foto de \(m.nombre)" : "Cambiar foto de \(m.nombre)")
    } else {
      cara.accessibilityHidden(true)
    }
  }
}

/// Con qué se marcó algo, para corregirlo. Si la tarea sigue sin marcar, para marcarla con
/// sus datos.
private struct EditorHecho: View {
  private let hecho: Hecho?
  private let tarea: Tarea?
  @Environment(Pulga.self) private var pulga
  @State private var antes: Detalles
  @State private var d: Detalles
  @State private var fotos: [Captura] = []

  init(_ h: Hecho) {
    (hecho, tarea) = (h, nil)
    _antes = State(initialValue: Detalles(h))
    _d = State(initialValue: Detalles(h))
  }

  init(_ t: Tarea, _ detalles: Detalles) {
    (hecho, tarea) = (nil, t)
    _antes = State(initialValue: detalles)
    _d = State(initialValue: detalles)
  }

  private var titulo: String { hecho?.titulo ?? tarea?.rutina.titulo ?? "" }

  var body: some View {
    let edita = hecho.map(pulga.puedeDeshacer) ?? true
    let cambio = d != antes || !fotos.isEmpty
    Editor(
      titulo: titulo, boton: !edita ? nil : hecho == nil ? "Marcar" : "Guardar",
      listo: hecho == nil || cambio, cambio: cambio, borrado: edita ? hecho.map(borrado) : nil,
      guardar: {
        if let hecho { pulga.corregir(hecho, d) }
        if let tarea { pulga.marcar(tarea, d, fotos: fotos) }
      }
    ) {
      if edita {
        Section { campos }
      } else {
        Section {
          Text(hecho.flatMap { pulga.hogar?.detalle($0) } ?? "")
        } footer: {
          Text("Solo un dueño puede cambiar lo que anotó otra persona.")
        }
      }
      seccionFotos
    }
    .presentationDetents([.large])
  }

  @ViewBuilder private var campos: some View {
    // El tipo de una tarea lo da su horario.
    if hecho != nil, hecho?.rutina == nil {
      Picker("Qué fue", selection: $d.clase) {
        ForEach(Clase.allCases, id: \.self) { Text($0.nombre) }
      }
    }
    DatePicker("Hora", selection: $d.inicio, displayedComponents: .hourAndMinute)
    if d.clase == .paseo {
      LabeledContent("Minutos") {
        TextField(
          "Sin anotar",
          text: Binding { d.minutos.map(String.init) ?? "" } set: { d.minutos = Int($0.prefix(3)) }
        )
        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
      }
    }
    // A quien cuida no se le aceptan cambios en lo que hicieron los demás.
    if pulga.puedo(Tipo.hecho) {
      Picker("Quién", selection: $d.persona) {
        ForEach(personas) { Text($0.nombre).tag(String?.some($0.id)) }
        if !personas.contains(where: { $0.id == d.persona }) { Text("Alguien").tag(d.persona) }
      }
    }
    if d.clase == .paseo {
      Toggle("Hizo pipí", isOn: $d.pipi).tint(.naranjo)
      Toggle("Hizo popó", isOn: $d.popo).tint(.naranjo)
    }
    TextField("Nota", text: $d.nota, axis: .vertical)
  }

  private var personas: [Persona] {
    (pulga.hogar?.personas ?? []).filter { $0.rol != .veterinaria || $0.id == antes.persona }
  }

  @ViewBuilder private var seccionFotos: some View {
    let guardadas = hecho.flatMap { pulga.hogar?.fotos(de: $0.id) } ?? []
    // Quien la cuida puede sumar las suyas, aunque lo haya anotado otra persona.
    let agrega = pulga.yo?.rol != .veterinaria
    if agrega || !guardadas.isEmpty {
      Section("Fotos y videos") {
        Group {
          if let hecho {
            TiraFotos(
              ids: guardadas.map(\.id), agregar: agrega ? { pulga.agregarFotos($0, a: hecho) } : nil,
              sePuedeQuitar: { id in guardadas.first { $0.id == id }.map(pulga.puedeBorrar) ?? false },
              quitar: pulga.borrar)
          } else {
            FotosNuevas(nuevas: $fotos)
          }
        }
        .filaDeFotos()
      }
    }
  }

  private func borrado(_ h: Hecho) -> Borrado {
    let verbo = h.rutina == nil ? "Borrar" : "Desmarcar"
    let conFotos = pulga.hogar?.fotos(de: h.id).isEmpty == false
    return .init(
      boton: verbo, titulo: "¿\(verbo) «\(h.titulo)»?",
      texto: conFotos
        ? "También se borran sus fotos y videos."
        : h.rutina == nil ? "No se puede recuperar." : "Queda otra vez como pendiente.",
      accion: { pulga.borrar(h.id) })
  }
}

extension View {
  /// Para que las fotos sigan de largo hasta el borde del formulario.
  fileprivate func filaDeFotos() -> some View {
    listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 0))
      .listRowBackground(Color.white)
  }
}

private struct AnotarExtra: View {
  @Environment(Pulga.self) private var pulga
  @State private var clase = Clase.comida
  @State private var nota = ""
  @State private var fotos: [Captura] = []

  var body: some View {
    Editor(
      titulo: "Anotar algo", boton: "Anotar", listo: true,
      guardar: { pulga.anotar(clase, nota: nota.oNada, fotos: fotos) }
    ) {
      Section {
        Picker("Qué fue", selection: $clase) {
          ForEach(Clase.allCases, id: \.self) { Text($0.nombre) }
        }
        TextField("Nota", text: $nota, axis: .vertical)
      } footer: {
        Text("Por ejemplo: un premio, vomitó, jugó en la plaza.")
      }
      Section("Fotos y videos") {
        FotosNuevas(nuevas: $fotos).filaDeFotos()
      }
    }
    .presentationDetents([.large])
  }
}

private struct TerminarPaseo: View {
  @Environment(Pulga.self) private var pulga
  @State private var pipi = false
  @State private var popo = false
  @State private var nota = ""

  var body: some View {
    Editor(
      titulo: "¿Cómo les fue?", listo: true,
      borrado: .init(
        boton: "Descartar, no salimos", titulo: "¿Descartar el paseo?",
        texto: pulga.paseo?.fotos.isEmpty == false
          ? "No quedará anotado y se borran sus fotos y videos." : "No quedará anotado.", accion: pulga.descartarPaseo),
      guardar: { pulga.terminarPaseo(pipi: pipi, popo: popo, nota: nota.oNada) }
    ) {
      Section {
        Toggle("Hizo pipí", isOn: $pipi)
        Toggle("Hizo popó", isOn: $popo)
        TextField("Nota", text: $nota, axis: .vertical)
      }
      .tint(.naranjo)
      Section("Fotos y videos") {
        TiraFotos(
          ids: pulga.paseo?.fotos ?? [], agregar: { pulga.agregarFotos($0) },
          quitar: pulga.quitarFotoDelPaseo
        )
        .filaDeFotos()
      }
    }
    .presentationDetents([.large])
  }
}
