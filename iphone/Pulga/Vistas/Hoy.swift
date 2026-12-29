import SwiftUI

struct PantallaHoy: View {
  private enum Hoja: Identifiable {
    case anotar, terminar, horario
    case hecho(Hecho)
    var id: String {
      switch self {
      case .anotar: "anotar"
      case .terminar: "terminar"
      case .horario: "horario"
      case .hecho(let h): h.id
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
      Camara { pulga.agregarFotos([achicar($0, maximo: FotoPaseo.lado)]) }.ignoresSafeArea()
    }
    .sheet(item: $hoja) {
      switch $0 {
      case .anotar: AnotarExtra()
      case .terminar: TerminarPaseo()
      case .horario: EditorRutina(rutina: nil)
      case .hecho(let h): VerHecho(hecho: h)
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
      ForEach(hogar.extras(dia)) { h in
        Button { hoja = .hecho(h) } label: {
          Fila(h.titulo, hogar.detalle(h), icono: h.clase.icono) {
            Image(systemName: "chevron.right").foregroundStyle(Color.gris).frame(width: 44)
          }
        }
        .buttonStyle(.plain)
      }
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
      Fila(t.rutina.titulo, detalle, icono: t.rutina.clase.icono, alerta: t.estado == .atrasado) {
        HStack(spacing: 4) {
          if t.rutina.clase == .paseo, !hecha, atras == 0, pulga.ajustes.paseo == nil {
            Button("Empezar \(t.rutina.titulo)", systemImage: "play.fill") {
              pulga.empezarPaseo(t.rutina)
            }
            .labelStyle(.iconOnly).foregroundStyle(Color.acento).frame(width: 44, height: 44)
          }
          Button {
            if let ultimo = t.hechos.last {
              hoja = .hecho(ultimo)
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
                  Image(systemName: "checkmark").fontWeight(.heavy).foregroundStyle(Color.tinta)
                }
              }
              .frame(width: 34, height: 34)
              .frame(width: 44, height: 44)
          }
          .accessibilityLabel(hecha ? "\(t.rutina.titulo), listo" : "Marcar \(t.rutina.titulo)")
        }
        .buttonStyle(.borderless)
      }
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
    if UIImagePickerController.isSourceTypeAvailable(.camera), paseo.fotos.count < FotoPaseo.maximas {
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

private struct VerHecho: View {
  let hecho: Hecho
  @Environment(Pulga.self) private var pulga
  @Environment(\.dismiss) private var cerrar

  var body: some View {
    let fotos = pulga.hogar?.fotos(de: hecho.id) ?? []
    // Quien ve el paseo puede sumar las suyas, aunque lo haya anotado otra persona.
    let agrega = hecho.clase == .paseo && pulga.yo?.rol != .veterinaria
    ScrollView {
      VStack(alignment: .leading, spacing: 6) {
        Text(hecho.titulo).font(.title2.weight(.heavy))
        Text(pulga.hogar?.detalle(hecho) ?? "")
        if agrega || !fotos.isEmpty {
          TiraFotos(
            ids: fotos.map(\.id), agregar: agrega ? { pulga.agregarFotos($0, a: hecho) } : nil,
            sePuedeQuitar: { id in fotos.first { $0.id == id }.map(pulga.puedeBorrar) ?? false },
            quitar: pulga.borrar
          )
          .padding(.top, 14)
        }
        Group {
          if pulga.puedeDeshacer(hecho) {
            Button {
              pulga.borrar(hecho.id)
              cerrar()
            } label: {
              Text("Desmarcar").frame(maxWidth: .infinity)
            }
            .secundario()
          } else {
            Text("Solo un dueño puede desmarcar lo que anotó otra persona.")
              .foregroundStyle(Color.gris)
          }
        }
        .padding(.top, 20)
      }
      .padding(24).padding(.top, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .scrollBounceBehavior(.basedOnSize)
    .presentationDetents([.height(hecho.clase == .paseo ? 340 : 230), .large])
    .presentationBackground(.white)
  }
}

private struct AnotarExtra: View {
  @Environment(Pulga.self) private var pulga
  @State private var clase = Clase.comida
  @State private var nota = ""

  var body: some View {
    Editor(titulo: "Anotar algo", boton: "Anotar", listo: true, guardar: guardar) {
      Section {
        Picker("Qué fue", selection: $clase) {
          ForEach(Clase.allCases, id: \.self) { Label($0.nombre, systemImage: $0.icono) }
        }
        TextField("Nota", text: $nota, axis: .vertical)
      } footer: {
        Text("Por ejemplo: un premio, vomitó, jugó en la plaza.")
      }
    }
    .presentationDetents([.medium, .large])
  }

  private func guardar() {
    let ahora = pulga.ahora()
    pulga.guardar(
      Tipo.hecho,
      [
        "clase": .texto(clase.rawValue),
        "titulo": .texto(clase == .otra ? "Nota" : "\(clase.nombre) extra"),
        "fecha": .texto(ahora.iso), "inicio": .entero(ahora.ms), "persona": Valor(pulga.yo?.id),
        "nota": Valor(nota.oNada),
      ])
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
        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 0))
        .listRowBackground(Color.white)
      }
    }
    .presentationDetents([.large])
  }
}
