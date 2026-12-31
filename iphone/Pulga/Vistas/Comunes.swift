import SwiftUI

extension Clase {
  var icono: String {
    switch self {
    case .comida: "fork.knife"
    case .paseo: "pawprint.fill"
    case .medicamento: "pills.fill"
    case .otra: "checklist"
    }
  }
}

extension ClaseSalud {
  var icono: String {
    switch self {
    case .vacuna: "syringe.fill"
    case .antiparasitario: "ladybug.fill"
    case .control: "stethoscope"
    case .medicamento: "pills.fill"
    case .examen: "testtube.2"
    case .cirugia: "bandage.fill"
    case .otra: "note.text"
    }
  }
}

extension View {
  /// Lista blanca de lado a lado; las filas se separan con una línea fina.
  func listaBlanca() -> some View {
    listStyle(.plain).environment(\.defaultMinListRowHeight, 56)
  }

  // El estilo de etiqueta va explícito: dentro de una lista, iOS pinta el ícono
  // con el color de acento y sobre un botón de color no se lee.
  func principal() -> some View {
    labelStyle(.titleAndIcon).buttonStyle(.borderedProminent).controlSize(.large).tint(.naranjo)
      .foregroundStyle(Color.tinta).fontWeight(.bold)
  }

  func secundario() -> some View {
    labelStyle(.titleAndIcon).buttonStyle(.bordered).controlSize(.large).tint(.tinta)
      .fontWeight(.semibold)
  }

  func enLinea() -> some View {
    labelStyle(.titleAndIcon).buttonStyle(.borderless).fontWeight(.semibold)
  }

  func sinLinea() -> some View { listRowSeparator(.hidden) }
}

/// Recuadro para lo que tiene que destacar entre las filas.
struct Panel<Contenido: View>: View {
  @ViewBuilder let contenido: Contenido

  var body: some View {
    contenido
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.suave, in: .rect(cornerRadius: 20))
      .sinLinea()
  }
}

struct Seccion: View {
  let titulo: String
  var accion: String?
  var alTocar: () -> Void = {}

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(titulo).font(.title2.weight(.heavy)).accessibilityAddTraits(.isHeader)
      Spacer()
      if let accion { Button(accion, action: alTocar).enLinea() }
    }
    .padding(.top, 20)
    .sinLinea()
  }
}

/// Fila de ícono, título, detalle y algo al final.
struct Fila<Inicio: View, Final: View>: View {
  let titulo: String
  var detalle: String?
  var alerta = false
  /// Lo que hace tocar la fila, sin contar lo del final.
  var tocar: (() -> Void)?
  @ViewBuilder var inicio: Inicio
  @ViewBuilder var final: Final
  @Environment(\.dynamicTypeSize) private var letra

  var body: some View {
    // Con la letra muy grande, lo del final va debajo para no apretar el texto.
    let caja =
      letra.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    caja {
      if let tocar {
        Button(action: tocar) { centro }.buttonStyle(.plain)
      } else {
        centro
      }
      final
    }
    .contentShape(.rect)
    // Todas las líneas parten del borde, tengan ícono, foto o nada.
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    .listRowSeparator(.hidden, edges: .top)
  }

  private var centro: some View {
    HStack(spacing: 14) {
      inicio.frame(minWidth: 28).foregroundStyle(alerta ? Color.rojo : .tinta)
      VStack(alignment: .leading, spacing: 2) {
        Text(titulo).font(.headline)
        if let detalle, !detalle.isEmpty {
          Text(detalle).font(.subheadline).foregroundStyle(alerta ? Color.rojo : .gris)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 0)
    }
    .frame(minHeight: 44)
    .contentShape(.rect)
  }
}

extension Fila where Inicio == Image {
  init(
    _ titulo: String, _ detalle: String? = nil, icono: String, alerta: Bool = false,
    tocar: (() -> Void)? = nil, @ViewBuilder final: () -> Final = { EmptyView() }
  ) {
    self.init(
      titulo: titulo, detalle: detalle, alerta: alerta, tocar: tocar, inicio: { Image(systemName: icono) },
      final: final)
  }
}

struct Avatar: View {
  let persona: Persona?
  var lado: CGFloat = 40
  @Environment(Pulga.self) private var pulga

  var body: some View {
    if let persona {
      Cara(
        foto: pulga.hogar?.cara(persona), nombre: persona.nombre, color: persona.color, lado: lado)
    } else {
      Image(systemName: "person.2.fill")
        .font(.system(size: lado * 0.38))
        .foregroundStyle(Color.gris)
        .frame(width: lado, height: lado)
        .background(Color.suave, in: .circle)
        .accessibilityHidden(true)
    }
  }
}

/// La foto de una persona o, si no tiene, su inicial.
struct Cara: View {
  let foto: String?
  let nombre: String
  let color: Int
  let lado: CGFloat

  private static let colores = [0xF3B26B, 0xF5A8A6, 0xBCD0EA, 0xBFD8C4, 0xE3C9EE, 0xE9DDA8].map {
    Color(
      red: Double($0 >> 16) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255)
  }

  var body: some View {
    Group {
      if let foto = retrato(foto) {
        Image(uiImage: foto).resizable().scaledToFill().frame(width: lado, height: lado)
          .clipShape(.circle)
      } else {
        Text(nombre.prefix(1).uppercased())
          .font(.system(size: lado * 0.45, weight: .heavy))
          .foregroundStyle(Color.tinta)
          .frame(width: lado, height: lado)
          .background(Self.colores[abs(color) % Self.colores.count], in: .circle)
      }
    }
    .accessibilityHidden(true)
  }
}

extension View {
  /// La señal de que tocando se pone una foto.
  func conCamara(_ si: Bool = true) -> some View {
    overlay(alignment: .bottomTrailing) {
      if si {
        Image(systemName: "camera.fill").font(.system(size: 10, weight: .bold))
          .foregroundStyle(.white).frame(width: 22, height: 22)
          .background(Color.acento, in: .circle).overlay { Circle().stroke(.white, lineWidth: 2) }
          .offset(x: 4, y: 2)
      }
    }
  }
}

/// Lo que se ve cuando todavía no hay nada, con qué hacer para que lo haya.
struct Vacio: View {
  let texto: String
  var boton: String?
  var alTocar: () -> Void = {}

  init(_ texto: String, boton: String? = nil, alTocar: @escaping () -> Void = {}) {
    self.texto = texto
    self.boton = boton
    self.alTocar = alTocar
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(texto).foregroundStyle(Color.gris)
      if let boton { Button(boton, action: alTocar).secundario() }
    }
    .padding(.vertical, 4)
    .sinLinea()
  }
}

/// El último botón de un formulario, que antes de borrar pregunta.
struct Borrado {
  let boton: String
  let titulo: String
  let texto: String
  let accion: () -> Void
}

/// Formulario: el título, los campos y un solo botón para guardar.
struct Editor<Contenido: View>: View {
  let titulo: String
  /// Sin botón cuando solo se puede mirar.
  var boton: String? = "Guardar"
  let listo: Bool
  /// Si hay algo que perder al cerrar.
  var cambio = true
  var borrado: Borrado?
  let guardar: () -> Void
  @ViewBuilder let contenido: Contenido

  @Environment(\.dismiss) private var cerrar
  @State private var confirmando = false

  var body: some View {
    NavigationStack {
      Form {
        Group {
          contenido
          if let borrado {
            Button(borrado.boton, role: .destructive) { confirmando = true }
              .alert(borrado.titulo, isPresented: $confirmando) {
                Button("Cancelar", role: .cancel) {}
                Button(borrado.boton, role: .destructive) {
                  borrado.accion()
                  cerrar()
                }
              } message: {
                Text(borrado.texto)
              }
          }
        }
        .listRowBackground(Color.suave)
      }
      .scrollContentBackground(.hidden)
      .background(.white)
      .navigationTitle(titulo)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(cambio ? "Cancelar" : "Cerrar") { cerrar() }
        }
        if let boton {
          ToolbarItem(placement: .confirmationAction) {
            Button(boton) {
              guardar()
              cerrar()
            }
            .disabled(!listo)
          }
        }
      }
    }
    // Un gesto sin querer no puede perder lo escrito.
    .interactiveDismissDisabled(cambio)
  }
}

/// Fecha que puede faltar. Se guarda como "2026-12-28".
struct CampoFecha: View {
  let titulo: String
  @Binding var iso: String?
  var hasta: Date?
  var sePuedeQuitar = true

  var body: some View {
    if iso == nil {
      Button { iso = min(Date(), hasta ?? .distantFuture).iso } label: {
        LabeledContent(titulo) { Text("Elegir").foregroundStyle(Color.acento) }
      }
      .foregroundStyle(Color.tinta)
    } else {
      HStack {
        DatePicker(
          titulo, selection: Binding { Date(iso: iso) ?? Date() } set: { iso = $0.iso },
          in: Date.distantPast...(hasta ?? .distantFuture), displayedComponents: .date)
        if sePuedeQuitar {
          Button("Quitar fecha", systemImage: "xmark.circle.fill") { iso = nil }
            .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Color.gris)
        }
      }
    }
  }
}

/// Opciones para tocar en vez de escribir.
struct Sugerencias: View {
  let opciones: [String]
  let elegir: (String) -> Void

  init(_ opciones: [String], elegir: @escaping (String) -> Void) {
    self.opciones = opciones
    self.elegir = elegir
  }

  var body: some View {
    if !opciones.isEmpty {
      ScrollView(.horizontal) {
        HStack {
          ForEach(opciones, id: \.self) { o in
            Button(o) { elegir(o) }.buttonStyle(.bordered).tint(.tinta)
          }
        }
      }
      .scrollIndicators(.hidden)
    }
  }
}
