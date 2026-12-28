import SwiftUI

struct PantallaSalud: View {
  private enum Hoja: Identifiable {
    case ficha, peso
    case nuevo(ClaseSalud)
    case editar(Salud)
    case cumplir(Salud)
    case foto(String)
    var id: String {
      switch self {
      case .ficha: "ficha"
      case .nuevo(let c): "nuevo-\(c.rawValue)"
      case .peso: "peso"
      case .editar(let s): "editar-\(s.id)"
      case .cumplir(let s): "cumplir-\(s.id)"
      case .foto(let id): id
      }
    }
  }

  @Environment(Pulga.self) private var pulga
  @State private var hoja: Hoja?

  var body: some View {
    NavigationStack {
      List {
        if let hogar = pulga.hogar, let mascota = hogar.mascota {
          contenido(hogar, mascota, pulga.ahora(), edita: pulga.puedo(Tipo.salud))
        }
      }
      .listaBlanca()
      .navigationTitle("Salud")
      .toolbar {
        if pulga.puedo(Tipo.salud) {
          ToolbarItem { Button("Agregar", systemImage: "plus") { hoja = .nuevo(.vacuna) } }
        }
        BotonEmergencia()
      }
    }
    .sheet(item: $hoja) {
      switch $0 {
      case .ficha: EditorMascota(pulga.hogar?.mascota)
      case .nuevo(let c): EditorSalud(clase: c)
      case .peso: AnotarPeso()
      case .editar(let s):
        EditorSalud(
          salud: s, foto: pulga.hogar?[s.idFoto]?.texto("jpg"),
          kg: pulga.hogar?[s.idPeso]?.decimal("kg"))
      case .cumplir(let s): EditorSalud(cumple: s)
      case .foto(let id): VerFoto(jpg: pulga.hogar?[id]?.texto("jpg"))
      }
    }
  }

  @ViewBuilder
  private func contenido(_ hogar: Hogar, _ m: Mascota, _ ahora: Date, edita: Bool) -> some View {
    Button { hoja = .ficha } label: { Ficha(m: m, ahora: ahora, edita: edita) }
      .buttonStyle(.plain).disabled(!edita).sinLinea()

    Seccion(titulo: "Lo que viene")
    if hogar.saludPendiente.isEmpty {
      Vacio(
        "Anota la próxima vacuna o control y Pulga te avisará una semana antes, el día anterior y el mismo día."
      )
    }
    ForEach(hogar.saludPendiente) { s in
      HStack {
        Button { hoja = .editar(s) } label: {
          Fila(
            s.loQueToca, "\(cuantoFalta(s.proxima!, ahora)) · \(fechaCorta(s.proxima))",
            icono: s.clase.icono, alerta: s.proxima! < ahora.iso)
        }
        .buttonStyle(.plain).disabled(!edita)
        if edita {
          Button("Ya se hizo") { hoja = .cumplir(s) }.enLinea()
        }
      }
    }

    carnet(
      "Vacunas", hogar, hogar.hechas { $0 == .vacuna }, nueva: .vacuna, edita,
      vacio: "Copia aquí las de su carnet, con la marca y la serie de cada etiqueta.")
    carnet(
      "Desparasitación", hogar, hogar.hechas { $0 == .antiparasitario }, nueva: .antiparasitario, edita,
      vacio: "Anota la fecha, el producto y cuánto pesaba ese día.")

    PanelPeso(pesos: hogar.pesos, edita: edita) { hoja = .peso }

    carnet(
      "Controles y tratamientos", hogar, hogar.hechas { ![.vacuna, .antiparasitario].contains($0) },
      nueva: .control, edita,
      vacio: "Aquí quedan los controles, exámenes, cirugías y tratamientos.")
  }

  /// Como en el carnet de papel: la fecha a la izquierda y lo que se le dio al lado.
  @ViewBuilder
  private func carnet(
    _ titulo: String, _ hogar: Hogar, _ filas: [Salud], nueva: ClaseSalud, _ edita: Bool, vacio: String
  ) -> some View {
    Seccion(titulo: titulo, accion: edita ? "Anotar" : nil) { hoja = .nuevo(nueva) }
    if filas.isEmpty { Vacio(vacio) }
    ForEach(filas) { s in
      HStack {
        Button { hoja = .editar(s) } label: {
          Fila(titulo: s.conDosis, detalle: hogar.renglones(s).joined(separator: "\n")) {
            FechaCarnet(iso: s.fecha)
          } final: {
            EmptyView()
          }
        }
        .buttonStyle(.plain).disabled(!edita)
        if hogar[s.idFoto] != nil {
          Button("Ver foto", systemImage: "photo") { hoja = .foto(s.idFoto) }
            .labelStyle(.iconOnly).buttonStyle(.borderless).frame(width: 44, height: 44)
        }
      }
    }
  }
}

private struct FechaCarnet: View {
  let iso: String?
  @ScaledMetric(relativeTo: .subheadline) private var ancho = 52

  var body: some View {
    let dia = Date(iso: iso) ?? .distantPast
    VStack(alignment: .leading, spacing: 2) {
      Text(escribir(dia, "d MMM")).font(.subheadline.weight(.semibold))
      Text(escribir(dia, "y")).font(.subheadline).foregroundStyle(Color.gris)
    }
    .frame(width: ancho, alignment: .leading)
  }
}

struct FotoMascota: View {
  let jpg: String?
  var lado: CGFloat = 64

  var body: some View {
    Group {
      if let foto = imagen(jpg) {
        Image(uiImage: foto).resizable().scaledToFill()
      } else {
        Image(systemName: "pawprint.fill").font(.system(size: lado * 0.4))
          .foregroundStyle(Color.gris).frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color.suave)
      }
    }
    .frame(width: lado, height: lado).clipShape(.circle)
  }
}

private struct Ficha: View {
  let m: Mascota
  let ahora: Date
  let edita: Bool

  var body: some View {
    let linea = [
      m.raza ?? m.especie, m.sexo, edad(m.nacimiento, ahora),
      m.esterilizada ? (m.sexo == "Macho" ? "castrado" : "esterilizada") : nil,
    ].compactMap { $0 }.joined(separator: " · ")
    let datos = [
      ("Alergias", m.alergias), ("Condiciones", m.condiciones), ("Chip", m.chip), ("Notas", m.notas),
    ].filter { $0.1 != nil }
    VStack(alignment: .leading, spacing: 12) {
      Fila(titulo: m.nombre, detalle: linea) { FotoMascota(jpg: m.foto) } final: {
        if edita { Image(systemName: "pencil").foregroundStyle(Color.acento) }
      }
      ForEach(datos, id: \.0) { nombre, valor in
        VStack(alignment: .leading, spacing: 2) {
          Text(nombre).font(.subheadline).foregroundStyle(Color.gris)
          Text(valor ?? "")
        }
      }
      if datos.isEmpty, edita {
        Text(
          "Completa alergias, chip y condiciones: es lo que verá quien la cuide en una emergencia."
        )
        .foregroundStyle(Color.gris)
      }
    }
  }
}

private struct VerFoto: View {
  let jpg: String?
  @Environment(\.dismiss) private var cerrar
  @State private var escala = 1.0
  @GestureState private var pellizco = 1.0

  var body: some View {
    NavigationStack {
      GeometryReader { caja in
        ScrollView([.horizontal, .vertical]) {
          if let foto = imagen(jpg) {
            Image(uiImage: foto).resizable().scaledToFit()
              .frame(width: caja.size.width * max(1, escala * pellizco))
              .frame(minHeight: caja.size.height)
          }
        }
        .gesture(
          MagnifyGesture().updating($pellizco) { v, e, _ in e = v.magnification }
            .onEnded { escala = min(6, max(1, escala * $0.magnification)) }
        )
        .onTapGesture(count: 2) { withAnimation { escala = escala > 1 ? 1 : 2.5 } }
      }
      .navigationTitle("Foto").navigationBarTitleDisplayMode(.inline)
      .toolbar { Button("Listo") { cerrar() } }
    }
  }
}

private struct EditorSalud: View {
  let salud: Salud?
  /// El pendiente que se está dando por hecho.
  let cumple: Salud?
  private let fotoInicial: String?
  private let kgInicial: Double?

  @Environment(Pulga.self) private var pulga
  @State private var clase: ClaseSalud
  @State private var titulo: String
  @State private var lugar: String
  @State private var nota: String
  @State private var fecha: String?
  @State private var proxima: String?
  @State private var foto: String?
  @State private var dosis: String
  @State private var producto: String
  @State private var serie: String
  @State private var vence: String?
  @State private var kg: String

  private static let plazos: [(String, (Date) -> Date)] = [
    ("En 3 semanas", { $0.mas(dias: 21) }), ("En un mes", { $0.mas(meses: 1) }),
    ("En 3 meses", { $0.mas(meses: 3) }), ("En un año", { $0.mas(meses: 12) }),
  ]

  init(
    clase: ClaseSalud = .vacuna, salud: Salud? = nil, cumple: Salud? = nil, foto: String? = nil,
    kg: Double? = nil
  ) {
    self.salud = salud
    self.cumple = cumple
    fotoInicial = foto
    kgInicial = kg
    let base = salud ?? cumple
    _clase = State(initialValue: base?.clase ?? clase)
    _titulo = State(initialValue: base?.r.texto("titulo") ?? "")
    _lugar = State(initialValue: base?.lugar ?? "")
    _nota = State(initialValue: salud?.nota ?? "")
    _fecha = State(initialValue: salud?.fecha ?? (cumple == nil ? nil : Date().iso))
    _proxima = State(initialValue: salud?.proxima)
    _foto = State(initialValue: foto)
    // Un antiparasitario se repite igual; en una vacuna cambian la dosis y el frasco.
    let repite = cumple.flatMap { $0.clase == .antiparasitario || $0.fecha == nil ? $0 : nil }
    _dosis = State(initialValue: (salud ?? repite)?.dosis ?? "")
    _producto = State(initialValue: base?.producto ?? "")
    _serie = State(initialValue: salud?.serie ?? "")
    _vence = State(initialValue: salud?.vence)
    _kg = State(initialValue: kg.map { kilos($0).filter { $0.isNumber || $0 == "," } } ?? "")
  }

  private var pesa: Bool { clase == .antiparasitario && fecha != nil }

  var body: some View {
    Editor(
      titulo: cumple != nil ? "Ya se hizo" : salud == nil ? "Nuevo registro" : "Editar registro",
      listo: (fecha != nil || proxima != nil) && (!pesa || kg.oNada == nil || leerKilos(kg) != nil),
      borrado: salud.map { s in
        .init(
          boton: "Eliminar", titulo: "¿Eliminar \(s.titulo)?",
          texto:
            kgInicial == nil
            ? "También se elimina en los otros teléfonos."
            : "También se elimina el peso de ese día, en todos los teléfonos.",
          accion: {
            pulga.borrar(s.id)
            pulga.borrar(s.idFoto)
            pulga.borrar(s.idPeso)
          })
      }, guardar: guardar
    ) {
      Section {
        Picker("Tipo", selection: $clase) {
          ForEach(ClaseSalud.allCases, id: \.self) { Label($0.nombre, systemImage: $0.icono) }
        }
        TextField("Nombre", text: $titulo)
        if titulo.isEmpty { Sugerencias(Catalogo.salud(clase)) { titulo = $0 } }
        if clase.seDa {
          TextField("Dosis", text: $dosis)
          if clase == .vacuna, dosis.isEmpty {
            Sugerencias(["1ª dosis", "2ª dosis", "3ª dosis", "Anual"]) { dosis = $0 }
          }
        }
      }
      Section {
        CampoFecha(titulo: "Cuándo se hizo", iso: $fecha, hasta: Date())
        CampoFecha(titulo: "Próxima vez", iso: $proxima)
        if proxima == nil {
          Sugerencias(Self.plazos.map(\.0)) { elegido in
            let desde = Date(iso: fecha) ?? pulga.ahora()
            proxima = Self.plazos.first { $0.0 == elegido }?.1(desde).iso
          }
        }
      } footer: {
        Text(
          fecha == nil && proxima == nil
            ? "Pon al menos una de las dos fechas." : "Usa la fecha que te dio el veterinario.")
      }
      if clase.seDa {
        Section {
          TextField("Marca", text: $producto).textInputAutocapitalization(.words)
          if clase == .vacuna {
            TextField("Serie", text: $serie).textInputAutocapitalization(.characters)
              .autocorrectionDisabled()
            CampoFecha(titulo: "Vencimiento", iso: $vence)
          }
          if pesa {
            LabeledContent("Kilos ese día") {
              TextField("0,0", text: $kg).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            }
          }
        } footer: {
          if clase == .vacuna { Text("Salen en la etiqueta del frasco, la que se pega en el carnet.") }
          if pesa { Text("Se suma a su curva de peso.") }
        }
      }
      Section {
        TextField("Veterinario o clínica", text: $lugar).textInputAutocapitalization(.words)
        TextField("Nota", text: $nota, axis: .vertical)
      } footer: {
        Text("Indicaciones o resultados.")
      }
      Section {
        if let vista = imagen(foto) {
          Image(uiImage: vista).resizable().scaledToFill().frame(height: 180).clipped()
            .listRowInsets(EdgeInsets()).accessibilityLabel("Foto guardada")
        }
        ElegirFoto(maximo: 1280, jpg: $foto) {
          Label(foto == nil ? "Foto del carnet o receta" : "Cambiar foto", systemImage: "camera")
        }
      }
    }
  }

  private func guardar() {
    var datos: Datos = [
      "clase": .texto(clase.rawValue), "titulo": .texto(titulo.oNada ?? clase.nombre),
      "fecha": Valor(fecha), "proxima": Valor(proxima), "lugar": Valor(lugar.oNada),
      "nota": Valor(nota.oNada), "dosis": Valor(clase.seDa ? dosis.oNada : nil),
      "producto": Valor(clase.seDa ? producto.oNada : nil),
      "serie": Valor(clase == .vacuna ? serie.oNada : nil), "vence": Valor(clase == .vacuna ? vence : nil),
    ]
    if let cumple { datos["cumple"] = .texto(cumple.id) }
    guard let s = pulga.guardar(Tipo.salud, datos, id: salud?.id).map(Salud.init(r:)) else { return }
    if pesa, let kilos = leerKilos(kg) {
      if kilos != kgInicial || fecha != salud?.fecha {
        pulga.guardar(Tipo.peso, ["kg": .decimal(kilos), "fecha": Valor(fecha)], id: s.idPeso)
      }
    } else if kgInicial != nil {
      pulga.borrar(s.idPeso)
    }
    guard foto != fotoInicial else { return }
    let id = s.idFoto
    if let foto {
      pulga.guardar(Tipo.foto, ["jpg": .texto(foto)], id: id)
    } else {
      pulga.borrar(id)
    }
  }
}

private struct EditorMascota: View {
  private let id: String?
  @Environment(Pulga.self) private var pulga
  @State private var campos: [String: String]
  @State private var sexo: String?
  @State private var nacimiento: String?
  @State private var esterilizada: Bool
  @State private var foto: String?

  private static let nombres = [
    "nombre", "especie", "raza", "chip", "alergias", "condiciones", "notas",
  ]

  init(_ m: Mascota?) {
    id = m?.id
    _campos = State(
      initialValue: Dictionary(uniqueKeysWithValues: Self.nombres.map { ($0, m?.r.texto($0) ?? "") }))
    _sexo = State(initialValue: m?.sexo)
    _nacimiento = State(initialValue: m?.nacimiento)
    _esterilizada = State(initialValue: m?.esterilizada ?? false)
    _foto = State(initialValue: m?.foto)
  }

  private func campo(_ c: String) -> Binding<String> {
    Binding { campos[c] ?? "" } set: { campos[c] = $0 }
  }

  /// Las razas que calzan con lo que se va escribiendo.
  private var parecidas: [String] {
    let escrito = Catalogo.codigo(campos["raza"] ?? "")
    let todas = Catalogo.razas(campos["especie"])
    if escrito.isEmpty || todas.contains(where: { Catalogo.codigo($0) == escrito }) { return [] }
    return Array(todas.filter { "-\(Catalogo.codigo($0))".contains("-\(escrito)") }.prefix(6))
  }

  private var faltan: [String] {
    let ya = Catalogo.codigo(campos["condiciones"] ?? "")
    return Catalogo.condiciones.filter { !ya.contains(Catalogo.codigo($0)) }
  }

  var body: some View {
    Editor(titulo: "Su ficha", listo: campos["nombre"]?.oNada != nil, guardar: guardar) {
      Section {
        ElegirFoto(maximo: 512, jpg: $foto) {
          VStack {
            FotoMascota(jpg: foto, lado: 104)
            Text(foto == nil ? "Agregar foto" : "Cambiar foto")
          }
          .frame(maxWidth: .infinity)
        }
        .listRowBackground(Color.white)
      }
      Section {
        LabeledContent("Nombre") { TextField("Nombre", text: campo("nombre")) }
        LabeledContent("Especie") { TextField("Perro, gato…", text: campo("especie")) }
        LabeledContent("Raza") { TextField("Opcional", text: campo("raza")) }
        Sugerencias(parecidas) { campos["raza"] = $0 }
        Picker("Sexo", selection: $sexo) {
          Text("Sin anotar").tag(String?.none)
          ForEach(["Hembra", "Macho"], id: \.self) { Text($0).tag(String?.some($0)) }
        }
        CampoFecha(titulo: "Nacimiento", iso: $nacimiento, hasta: Date())
        Toggle("Esterilización hecha", isOn: $esterilizada).tint(.naranjo)
        LabeledContent("Chip") {
          TextField("Número", text: campo("chip")).keyboardType(.numbersAndPunctuation)
        }
      }
      .multilineTextAlignment(.trailing)
      Section("Salud") {
        TextField("Alergias", text: campo("alergias"), axis: .vertical)
        TextField("Condiciones médicas", text: campo("condiciones"), axis: .vertical)
        Sugerencias(faltan) {
          campos["condiciones"] = [campos["condiciones"]?.oNada, $0].compactMap { $0 }.joined(separator: ", ")
        }
      }
      Section {
        TextField("Lo que hay que saber de su carácter", text: campo("notas"), axis: .vertical)
      } footer: {
        Text("Miedos, mañas, trucos para darle remedios.")
      }
    }
  }

  private func guardar() {
    var datos: Datos = campos.mapValues { Valor($0.oNada) }
    datos["sexo"] = Valor(sexo)
    datos["nacimiento"] = Valor(nacimiento)
    datos["esterilizada"] = esterilizada ? true : .nulo
    datos["foto"] = Valor(foto)
    pulga.guardar(Tipo.mascota, datos, id: id)
  }
}
