import SwiftUI

struct BotonEmergencia: ToolbarContent {
  @State private var abierta = false

  var body: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Button { abierta = true } label: {
        Label("Emergencia", systemImage: "cross.case.fill").labelStyle(.titleAndIcon)
          .font(.subheadline.weight(.bold)).foregroundStyle(.white)
      }
      .buttonStyle(.borderedProminent).tint(.rojo)
      .sheet(isPresented: $abierta) { PantallaEmergencia() }
    }
  }
}

/// Pensada para alguien nervioso y que quizás no conoce a la mascota: primero
/// a quién llamar y después lo que va a preguntar el veterinario.
struct PantallaEmergencia: View {
  @Environment(Pulga.self) private var pulga
  @Environment(\.dismiss) private var cerrar
  @State private var editando: Veterinario?
  @State private var agregando = false

  var body: some View {
    NavigationStack {
      List {
        if let hogar = pulga.hogar, let m = hogar.mascota {
          contactos(hogar, edita: pulga.puedo(Tipo.veterinario))
          Seccion(titulo: "Para decirle al veterinario")
          ForEach(datos(hogar, m), id: \.0) { nombre, valor in
            VStack(alignment: .leading, spacing: 2) {
              Text(nombre).font(.subheadline).foregroundStyle(Color.gris)
              Text(valor).font(.headline).textSelection(.enabled)
            }
          }
        }
      }
      .listaBlanca()
      .navigationTitle("Emergencia")
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { cerrar() } } }
    }
    .sheet(item: $editando) { EditorVeterinario($0) }
    .sheet(isPresented: $agregando) { EditorVeterinario(nil) }
  }

  @ViewBuilder private func contactos(_ hogar: Hogar, edita: Bool) -> some View {
    if hogar.veterinarios.isEmpty {
      Vacio(
        edita
          ? "Deja anotados el veterinario y una clínica de urgencia 24 horas, para llamar desde aquí con un toque."
          : "Todavía no hay un veterinario anotado.",
        boton: edita ? "Agregar veterinario" : nil) { agregando = true }
    }
    ForEach(hogar.veterinarios) { v in
      Contacto(
        titulo: v.nombre,
        detalle: [v.urgencia ? "Atiende urgencias" : nil, v.direccion].compactMap { $0 }
          .joined(separator: " · "),
        telefono: v.telefono, direccion: v.direccion, destacado: v.urgencia,
        editar: edita ? { editando = v } : nil)
    }
    ForEach(
      hogar.personas.filter { $0.rol == .dueno && $0.id != pulga.yo?.id && $0.telefono != nil }
    ) {
      Contacto(titulo: $0.nombre, detalle: "Dueño/a", telefono: $0.telefono)
    }
    if edita, !hogar.veterinarios.isEmpty {
      Button("Agregar veterinario", systemImage: "plus") { agregando = true }
        .enLinea().sinLinea()
    }
  }

  private func datos(_ hogar: Hogar, _ m: Mascota) -> [(String, String)] {
    let remedios = hogar.rutinas.filter { $0.clase == .medicamento }
      .map { [$0.titulo, $0.detalle, $0.hora].compactMap { $0 }.joined(separator: ", ") }
      .joined(separator: "\n")
    let quien = [
      m.especie, m.raza, m.sexo, edad(m.nacimiento, pulga.ahora()),
      hogar.pesos.last.map { kilos($0.kg) },
    ].compactMap { $0 }.joined(separator: " · ")
    let todo: [(String, String?)] = [
      ("Alergias", m.alergias ?? "No hay ninguna anotada"), ("Condiciones", m.condiciones),
      ("Remedios que toma", remedios.oNada), ("Mascota", quien.oNada), ("Chip", m.chip),
    ]
    return todo.compactMap { nombre, valor in valor.map { (nombre, $0) } }
  }
}

private struct Contacto: View {
  let titulo: String
  let detalle: String
  var telefono: String?
  var direccion: String?
  var destacado = false
  var editar: (() -> Void)?

  @Environment(\.openURL) private var abrir
  @State private var error: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Fila(
        titulo, detalle, icono: destacado ? "cross.case.fill" : "phone.fill",
        final: {
          if let editar {
            Button("Editar \(titulo)", systemImage: "pencil", action: editar)
              .labelStyle(.iconOnly).buttonStyle(.borderless).frame(width: 44, height: 44)
          }
        })
      if let telefono {
        Button { llamar(telefono) } label: {
          Label("Llamar al \(telefono)", systemImage: "phone.fill").frame(maxWidth: .infinity)
        }
        .labelStyle(.titleAndIcon).buttonStyle(.borderedProminent).controlSize(.large)
        .fontWeight(.bold)
        .tint(destacado ? .rojo : .tinta)
      }
      if let direccion {
        Button { mapa(direccion) } label: {
          Label("Ver en el mapa", systemImage: "map").frame(maxWidth: .infinity)
        }
        .secundario()
      }
    }
    .padding(.vertical, 8)
    .listRowSeparator(.hidden, edges: .top)
    .alert("No se pudo abrir", isPresented: Binding { error != nil } set: { if !$0 { error = nil } }) {
    } message: {
      Text(error ?? "")
    }
  }

  private func llamar(_ telefono: String) {
    let numero = telefono.filter { "0123456789+*#".contains($0) }
    var url = URLComponents()
    url.scheme = "tel"
    url.path = numero
    let mensaje = "Llama tú al \(telefono)."
    guard let url = url.url else { return error = mensaje }
    abrir(url) { if !$0 { error = mensaje } }
  }

  private func mapa(_ direccion: String) {
    let url = URL(string: "https://maps.apple.com/")!.appending(queryItems: [
      URLQueryItem(name: "q", value: direccion)
    ])
    abrir(url) { if !$0 { error = "Busca «\(direccion)» en tu mapa." } }
  }
}

private struct EditorVeterinario: View {
  private let v: Veterinario?
  @Environment(Pulga.self) private var pulga
  @State private var nombre: String
  @State private var telefono: String
  @State private var direccion: String
  @State private var urgencia: Bool

  init(_ v: Veterinario?) {
    self.v = v
    _nombre = State(initialValue: v?.nombre ?? "")
    _telefono = State(initialValue: v?.telefono ?? "")
    _direccion = State(initialValue: v?.direccion ?? "")
    _urgencia = State(initialValue: v?.urgencia ?? false)
  }

  var body: some View {
    Editor(
      titulo: "Veterinario", listo: nombre.oNada != nil,
      borrado: v.map { v in
        .init(
          boton: "Eliminar", titulo: "¿Eliminar a \(v.nombre)?",
          texto: "Ya no aparecerá en la pantalla de emergencia.", accion: { pulga.borrar(v.id) })
      },
      guardar: {
        pulga.guardar(
          Tipo.veterinario,
          [
            "nombre": Valor(nombre.oNada), "telefono": Valor(telefono.oNada),
            "direccion": Valor(direccion.oNada), "urgencia": urgencia ? true : .nulo,
          ], id: v?.id)
      }
    ) {
      Section {
        TextField("Nombre o clínica", text: $nombre).textInputAutocapitalization(.words)
        TextField("Teléfono", text: $telefono).keyboardType(.phonePad)
        TextField("Dirección", text: $direccion).textInputAutocapitalization(.words)
      }
      Section {
        Toggle("Atiende urgencias", isOn: $urgencia).tint(.naranjo)
      } footer: {
        Text("Aparece primero en la pantalla de emergencia.")
      }
    }
  }
}
