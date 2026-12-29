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
  /// Días hacia atrás. Se cuenta desde hoy para que a medianoche avance solo.
  @State private var atras = 0
  @State private var hoja: Hoja?
  @State private var marcadas = 0
  @State private var camara = false
  @State private var porBorrar: (hecho: Hecho, verbo: String)?
  /// La tarea que se marcó varias veces y en la que falta elegir cuál abrir.
  @State private var varias: String?

  var body: some View {
    NavigationStack {
      // Para que algo pase a «atrasado» con la app abierta.
      TimelineView(.everyMinute) { _ in
        if let hogar = pulga.hogar { lista(hogar, pulga.ahora()) }
      }
      .toolbar { BotonEmergencia() }
      .navigationBarTitleDisplayMode(.inline)
    }
    .sensoryFeedback(.success, trigger: marcadas)
    .fullScreenCover(isPresented: $camara) {
      Camara { pulga.agregarFotos([achicar($0, maximo: FotoHecho.lado)]) }.ignoresSafeArea()
    }
    .alert(
      "¿\(porBorrar?.verbo ?? "Borrar") «\(porBorrar?.hecho.titulo ?? "")»?",
      isPresented: Binding { porBorrar != nil } set: { if !$0 { porBorrar = nil } },
      presenting: porBorrar
    ) { p in
      Button("Cancelar", role: .cancel) {}
      Button(p.verbo, role: .destructive) { withAnimation { pulga.borrar(p.hecho.id) } }
    } message: { _ in
      Text("También se borran sus fotos.")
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

  private func lista(_ hogar: Hogar, _ ahora: Date) -> some View {
    let dia = ahora.mas(dias: -atras)
    let tareas = hogar.tareas(dia, ahora: ahora)
    return List {
      Cabecera(hogar: hogar, ahora: ahora).sinLinea()
      if let paseo = pulga.paseo { enCurso(paseo) } else { acciones }
      dias(dia).sinLinea()
      if hogar.rutinas.isEmpty {
        Vacio(
          "Todavía no hay horarios. Agrega sus comidas y paseos para que Pulga te avise.",
          boton: pulga.puedo(Tipo.rutina) ? "Agregar un horario" : nil) { hoja = .horario }
      } else if tareas.isEmpty {
        Vacio("Este día no hay nada en la rutina.")
      }
      ForEach(tareas) { fila($0, hogar) }
      ForEach(hogar.extras(dia)) { extra($0, hogar) }
      quitadas(hogar.quitadas(dia), dia)
    }
    .listaBlanca()
    .refreshable { await pulga.sincronizar() }
  }

  private func dias(_ dia: Date) -> some View {
    HStack(spacing: 0) {
      Text(atras == 0 ? "Hoy" : atras == 1 ? "Ayer" : titulo(dia))
        .font(.title2.weight(.heavy)).accessibilityAddTraits(.isHeader)
      Spacer()
      Group {
        Button("Día anterior", systemImage: "chevron.left") { atras += 1 }
        Button("Día siguiente", systemImage: "chevron.right") { atras -= 1 }.disabled(atras == 0)
      }
      .fontWeight(.semibold).frame(width: 44, height: 44)
    }
    .labelStyle(.iconOnly).buttonStyle(.borderless)
  }

  private func titulo(_ dia: Date) -> String {
    let t = escribir(dia, "EEEE d 'de' MMMM")
    return t.prefix(1).uppercased() + t.dropFirst()
  }

  private func fila(_ t: Tarea, _ hogar: Hogar) -> some View {
    let hecha = t.estado == .hecho
    let toca = t.responsable.map { $0.id == pulga.yo?.id ? "te toca a ti" : "le toca a \($0.nombre)" }
    let detalle =
      hecha
      ? t.hechos.map(hogar.detalle).joined(separator: "\n")
      : [t.rutina.hora, t.yaPaso ? "hoy ya pasó" : nil, toca, t.rutina.detalle]
        .compactMap { $0 }.joined(separator: " · ")
    return VStack(alignment: .leading, spacing: 8) {
      Fila(
        t.rutina.titulo, detalle, icono: t.rutina.clase.icono, alerta: t.estado == .atrasado,
        tocar: { abrir(t) }
      ) {
        HStack(spacing: 4) {
          if t.rutina.clase == .paseo, !hecha, atras == 0, pulga.ajustes.paseo == nil {
            Button("Empezar \(t.rutina.titulo)", systemImage: "play.fill") {
              pulga.empezarPaseo(t.rutina)
            }
            .labelStyle(.iconOnly).foregroundStyle(Color.acento).frame(width: 44, height: 44)
          }
          Button {
            if hecha {
              abrir(t)
            } else {
              withAnimation { pulga.marcar(t) }
              marcadas += 1
            }
          } label: {
            Circle()
              .fill(hecha ? Color.naranjo : .clear)
              .strokeBorder(hecha ? Color.naranjo : Color.gris, lineWidth: 2)
              .overlay {
                if hecha {
                  // El círculo no crece con la letra, así que el visto tampoco.
                  Image(systemName: "checkmark").font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(Color.tinta)
                }
              }
              .frame(width: 34, height: 34)
              .frame(width: 44, height: 44)
          }
          .accessibilityLabel(hecha ? "\(t.rutina.titulo), listo" : "Marcar \(t.rutina.titulo)")
        }
        .buttonStyle(.borderless)
      }
      .confirmationDialog(
        "¿Cuál quieres ver?", isPresented: Binding { varias == t.id } set: { if !$0 { varias = nil } },
        titleVisibility: .visible
      ) {
        ForEach(t.hechos, id: \.id) { h in Button(hogar.detalle(h)) { hoja = .hecho(h) } }
      }
      muestra(t.hechos, hogar)
      if t.repetida {
        Label(
          t.rutina.clase == .medicamento
            ? "Se marcó \(t.hechos.count) veces: revisen que no haya sido doble dosis."
            : "Se marcó \(t.hechos.count) veces: puede que haya comido doble.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .font(.subheadline).foregroundStyle(Color.rojo)
      }
    }
    .swipeActions(allowsFullSwipe: !hecha) {
      if let ultimo = t.hechos.last {
        borrar(ultimo, "Desmarcar", "arrow.uturn.backward")
      } else if pulga.puedo(Tipo.quitada) {
        Button("Quitar", systemImage: "trash") { withAnimation { pulga.quitar(t) } }.tint(.rojo)
      }
    }
  }

  private func abrir(_ t: Tarea) {
    if t.hechos.count > 1 {
      varias = t.id
    } else {
      hoja = t.hechos.first.map(Hoja.hecho) ?? .tarea(t)
    }
  }

  private func extra(_ h: Hecho, _ hogar: Hogar) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Button { hoja = .hecho(h) } label: {
        Fila(
          h.titulo, hogar.detalle(h), icono: h.clase.icono,
          final: {
            Image(systemName: "chevron.right").foregroundStyle(Color.gris).frame(width: 44)
              .accessibilityHidden(true)
          })
      }
      .buttonStyle(.plain)
      muestra([h], hogar)
    }
    .swipeActions(allowsFullSwipe: false) { borrar(h, "Borrar", "trash") }
  }

  @ViewBuilder private func borrar(_ h: Hecho, _ verbo: String, _ icono: String) -> some View {
    if pulga.puedeDeshacer(h) {
      Button(verbo, systemImage: icono) {
        if pulga.hogar?.fotos(de: h.id).isEmpty == false {
          porBorrar = (h, verbo)
        } else {
          withAnimation { pulga.borrar(h.id) }
        }
      }
      .tint(.rojo)
    }
  }

  @ViewBuilder private func muestra(_ hechos: [Hecho], _ hogar: Hogar) -> some View {
    let ids = hechos.flatMap { hogar.fotos(de: $0.id) }.map(\.id)
    // Bajo el texto, no bajo el ícono.
    if !ids.isEmpty { MuestraFotos(ids: ids).padding(.leading, 42).padding(.bottom, 4) }
  }

  /// Lo que se quitó ese día, para devolverlo si fue sin querer.
  @ViewBuilder private func quitadas(_ fuera: [Rutina], _ dia: Date) -> some View {
    if !fuera.isEmpty {
      HStack {
        Text("\(fuera.count == 1 ? "No va" : "No van"): \(fuera.map(\.titulo).joined(separator: ", "))")
          .font(.subheadline).foregroundStyle(Color.gris)
        Spacer()
        if !pulga.puedo(Tipo.quitada) {
        } else if fuera.count == 1 {
          Button("Devolver") { withAnimation { pulga.devolver(fuera[0], dia) } }.enLinea()
        } else {
          Menu("Devolver") {
            ForEach(fuera) { r in
              Button("\(r.titulo), \(r.hora)") { withAnimation { pulga.devolver(r, dia) } }
            }
          }
          .enLinea()
        }
      }
      .sinLinea()
    }
  }

  private var acciones: some View {
    HStack(spacing: 10) {
      Button { pulga.empezarPaseo() } label: {
        Label("Salir a pasear", systemImage: "pawprint.fill").frame(maxWidth: .infinity)
      }
      .principal().disabled(pulga.ajustes.paseo != nil)
      Button("Anotar") { hoja = .anotar }.secundario()
    }
    .padding(.vertical, 4)
    .sinLinea()
  }

  private func enCurso(_ paseo: PaseoEnCurso) -> some View {
    // Sin ViewThatFits: junto con el reloj y el TimelineView de la pantalla se
    // redibuja sin parar y gasta la batería durante todo el paseo.
    Panel {
      if letra.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 10) { reloj(paseo); terminar; sacarFoto(paseo) }
      } else {
        HStack { reloj(paseo); Spacer(); sacarFoto(paseo); terminar }
      }
    }
  }

  private func reloj(_ paseo: PaseoEnCurso) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("De paseo").foregroundStyle(Color.gris)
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
      .accessibilityLabel(n == 0 ? "Sacar foto" : "Sacar otra foto, van \(n)")
    }
  }

  private var terminar: some View { Button("Terminar") { hoja = .terminar }.principal() }
}

private struct Cabecera: View {
  let hogar: Hogar
  let ahora: Date
  @Environment(\.dynamicTypeSize) private var letra

  var body: some View {
    let p = hogar.proxima(ahora: ahora)
    let antes =
      p.map {
        $0.estado == .atrasado
          ? "Falta marcar"
          : $0.cuando <= ahora ? "Ahora toca" : $0.cuando.iso == ahora.iso ? "Lo próximo" : "Mañana"
      }
    HStack(alignment: .bottom, spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text(hogar.mascota?.nombre ?? "Tu mascota")
          .font(.system(.largeTitle, weight: .black)).lineLimit(1).minimumScaleFactor(0.6)
        if let anos = edad(hogar.mascota?.nacimiento, ahora) { Text(anos).foregroundStyle(Color.gris) }
        Spacer(minLength: 24)
        if let antes {
          Text(antes).foregroundStyle(p?.estado == .atrasado ? Color.rojo : .gris)
        }
        Text(p.map { "\($0.rutina.titulo), \($0.rutina.hora)" } ?? "Todo al día")
          .font(.title3.weight(.heavy))
      }
      Spacer(minLength: 0)
      if !letra.isAccessibilitySize {
        Image("PulgaGrande").resizable().scaledToFit().frame(width: 188).accessibilityHidden(true)
      }
    }
    .padding(.bottom, 8)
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
  @State private var fotos: [Data] = []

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
      Section("Fotos") {
        Group {
          if let hecho {
            TiraFotos(
              ids: guardadas.map(\.id), agregar: agrega ? { pulga.agregarFotos($0, a: hecho) } : nil,
              sePuedeQuitar: { id in guardadas.first { $0.id == id }.map(pulga.puedeBorrar) ?? false },
              quitar: pulga.borrar)
          } else {
            FotosNuevas(jpgs: $fotos)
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
        ? "También se borran sus fotos."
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
  @State private var fotos: [Data] = []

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
      Section("Fotos") {
        FotosNuevas(jpgs: $fotos).filaDeFotos()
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
          ? "No quedará anotado y se borran sus fotos." : "No quedará anotado.", accion: pulga.descartarPaseo),
      guardar: { pulga.terminarPaseo(pipi: pipi, popo: popo, nota: nota.oNada) }
    ) {
      Section {
        Toggle("Hizo pipí", isOn: $pipi)
        Toggle("Hizo popó", isOn: $popo)
        TextField("Nota", text: $nota, axis: .vertical)
      }
      .tint(.naranjo)
      Section("Fotos") {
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
