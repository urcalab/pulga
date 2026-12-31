import SwiftUI

private let nombresDias = ["Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo"]
private let letrasDias = ["L", "M", "M", "J", "V", "S", "D"]

struct PantallaRutina: View {
  @Environment(Pulga.self) private var pulga
  @State private var editando: Rutina?
  @State private var agregando = false

  var body: some View {
    NavigationStack {
      List {
        if pulga.avisosApagados {
          Panel {
            VStack(alignment: .leading, spacing: 6) {
              Text("Los avisos están apagados").font(.headline)
              Text(
                "Este teléfono no va a sonar cuando toque comer, pasear o ir al veterinario."
              )
              .foregroundStyle(Color.gris)
              Button("Activar avisos") { Task { await pulga.pedirPermiso() } }
                .principal().padding(.top, 6)
            }
          }
        }
        if let hogar = pulga.hogar {
          if hogar.rutinas.isEmpty {
            Vacio(
              "Agrega comidas, paseos o remedios con su hora. Puedes repartir los días entre las personas de la casa."
            )
          }
          ForEach(hogar.rutinas) { r in
            Button { editando = r } label: {
              VStack(alignment: .leading, spacing: 12) {
                Fila(
                  r.titulo, r.detalle, icono: r.clase.icono,
                  final: { Text(r.hora).font(.title2.weight(.heavy)).monospacedDigit() })
                Semana(rutina: r, hogar: hogar)
              }
              .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .disabled(!pulga.puedo(Tipo.rutina))
          }
        }
      }
      .listaBlanca()
      .navigationTitle("Rutina")
      .toolbar {
        if pulga.puedo(Tipo.rutina) {
          Button("Agregar horario", systemImage: "plus") { agregando = true }
        }
      }
    }
    .sheet(item: $editando) { EditorRutina(rutina: $0) }
    .sheet(isPresented: $agregando) { EditorRutina(rutina: nil) }
  }
}

/// Los siete días con quién tiene cada turno.
private struct Semana: View {
  let rutina: Rutina
  let hogar: Hogar

  var body: some View {
    HStack {
      ForEach(1...7, id: \.self) { d in
        let corre = rutina.dias.contains(d)
        let persona = hogar.persona(rutina.turnos["\(d)"])
        VStack(spacing: 4) {
          Text(letrasDias[d - 1]).font(.caption).foregroundStyle(Color.gris)
          if corre {
            Avatar(persona: persona, lado: 34)
          } else {
            Text("–").foregroundStyle(Color.gris).frame(width: 34, height: 34)
          }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
          "\(nombresDias[d - 1]): \(corre ? persona?.nombre ?? "cualquiera" : "no")")
      }
    }
  }
}

struct EditorRutina: View {
  let rutina: Rutina?

  @Environment(Pulga.self) private var pulga
  @State private var clase: Clase
  @State private var titulo: String
  @State private var detalle: String
  @State private var hora: String
  @State private var dias: Set<Int>
  @State private var turnos: [String: String]

  init(rutina: Rutina?) {
    self.rutina = rutina
    _clase = State(initialValue: rutina?.clase ?? .comida)
    _titulo = State(initialValue: rutina?.titulo ?? "")
    _detalle = State(initialValue: rutina?.detalle ?? "")
    _hora = State(initialValue: rutina?.hora ?? "08:00")
    _dias = State(initialValue: rutina?.dias ?? Set(1...7))
    _turnos = State(initialValue: rutina?.turnos ?? [:])
  }

  var body: some View {
    let personas = pulga.hogar?.personas ?? []
    Editor(
      titulo: rutina == nil ? "Nuevo horario" : "Editar horario", listo: !dias.isEmpty,
      borrado: rutina.map { r in
        .init(
          boton: "Eliminar horario", titulo: "¿Eliminar \(r.titulo)?",
          texto: "Se dejará de avisar. Lo que ya se marcó queda en el historial.",
          accion: { pulga.borrar(r.id) })
      }, guardar: guardar
    ) {
      Section {
        Picker("Tipo", selection: $clase) {
          ForEach(Clase.allCases, id: \.self) { Text($0.nombre) }
        }
        TextField("Nombre, por ejemplo Desayuno", text: $titulo)
        DatePicker(
          "Hora", selection: Binding { Date().con(hora: hora) } set: { hora = $0.hora },
          displayedComponents: .hourAndMinute)
      }
      Section {
        TextField("Detalle", text: $detalle, axis: .vertical)
      } footer: {
        Text("Lo que tiene que saber quien lo haga: ración, dosis, por dónde pasear.")
      }
      Section("Días") {
        HStack(spacing: 4) {
          ForEach(1...7, id: \.self) { d in
            let puesto = dias.contains(d)
            Button {
              if puesto { dias.remove(d) } else { dias.insert(d) }
            } label: {
              Text(letrasDias[d - 1]).fontWeight(.bold).foregroundStyle(puesto ? .white : Color.tinta)
                .frame(width: 38, height: 38)
                .background(puesto ? Color.naranjo : .white, in: .circle)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nombresDias[d - 1])
            .accessibilityAddTraits(puesto ? .isSelected : [])
          }
        }
      }
      if personas.count > 1 {
        Section {
          ForEach(dias.sorted(), id: \.self) { d in
            Picker(
              nombresDias[d - 1],
              selection: Binding {
                personas.first { $0.id == turnos["\(d)"] }?.id
              } set: {
                turnos["\(d)"] = $0
              }
            ) {
              Text("Cualquiera").tag(String?.none)
              ForEach(personas) { Text($0.nombre).tag(String?.some($0.id)) }
            }
          }
        } header: {
          Text("Turnos")
        } footer: {
          Text("El aviso suena solo en el teléfono de esa persona; sin turno, suena en todos.")
        }
      }
    }
  }

  private func guardar() {
    var datos: Datos = [
      "clase": .texto(clase.rawValue), "titulo": .texto(titulo.oNada ?? clase.nombre),
      "detalle": Valor(detalle.oNada), "hora": .texto(hora),
      "dias": .lista(dias.sorted().map(Valor.entero)),
      "turnos": .mapa(
        turnos.filter { dias.contains(Int($0.key) ?? 0) }.mapValues(Valor.texto)),
    ]
    if rutina?.hora != hora || rutina?.dias != dias {
      datos["desde"] = .texto(primerDia(hora, pulga.ahora()))
    }
    pulga.guardar(Tipo.rutina, datos, id: rutina?.id)
  }
}
