import Charts
import SwiftUI

struct PanelPeso: View {
  let pesos: [Peso]
  let edita: Bool
  let anotar: () -> Void

  var body: some View {
    Seccion(titulo: "Peso", accion: edita ? "Anotar peso" : nil, alTocar: anotar)
    if let ultimo = pesos.last {
      VStack(alignment: .leading, spacing: 2) {
        Text(kilos(ultimo.kg)).font(.largeTitle.weight(.black))
        Text(cambio).foregroundStyle(Color.gris)
        if pesos.count > 1 { GraficoPeso(pesos: pesos).padding(.top, 12) }
      }
      .sinLinea()
      NavigationLink("Ver todos") { TodosLosPesos() }.sinLinea()
    } else {
      Vacio("Anota su peso cada cierto tiempo para ver cómo crece.")
    }
  }

  private var cambio: String {
    guard pesos.count > 1 else { return fechaCorta(pesos.last?.fecha) }
    let previo = pesos[pesos.count - 2]
    let d = pesos[pesos.count - 1].kg - previo.kg
    if abs(d) < 0.05 { return "Igual que el \(fechaCorta(previo.fecha))" }
    return "\(kilos(abs(d))) \(d > 0 ? "más" : "menos") que el \(fechaCorta(previo.fecha))"
  }
}

/// Al tocar o arrastrar muestra el punto más cercano.
private struct GraficoPeso: View {
  let pesos: [Peso]
  @State private var tocada: Date?

  private func dia(_ p: Peso) -> Date { Date(iso: p.fecha) ?? .distantPast }

  private var elegido: Peso? {
    tocada.flatMap { t in
      pesos.min { abs(dia($0).timeIntervalSince(t)) < abs(dia($1).timeIntervalSince(t)) }
    }
  }

  var body: some View {
    Chart {
      ForEach(pesos) {
        LineMark(x: .value("Fecha", dia($0)), y: .value("Kilos", $0.kg))
          .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      }
      if let elegido {
        RuleMark(x: .value("Fecha", dia(elegido)))
          .foregroundStyle(Color.gris).lineStyle(StrokeStyle(lineWidth: 1))
          .annotation(
            position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
          ) {
            Text("\(kilos(elegido.kg)) · \(escribir(dia(elegido), "d MMM"))")
              .font(.footnote.weight(.bold)).foregroundStyle(Color.tinta)
          }
      }
      if let p = elegido ?? pesos.last {
        PointMark(x: .value("Fecha", dia(p)), y: .value("Kilos", p.kg)).symbolSize(90)
      }
    }
    .foregroundStyle(Color.acento)
    .chartXSelection(value: $tocada)
    .chartYScale(domain: .automatic(includesZero: false))
    .chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
        AxisGridLine()
        AxisValueLabel()
      }
    }
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 4)) {
        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
      }
    }
    .frame(height: 180)
    // Sitio para la etiqueta que aparece al tocar.
    .padding(.top, 20)
  }
}

private struct TodosLosPesos: View {
  @Environment(Pulga.self) private var pulga

  var body: some View {
    List {
      ForEach(pesos) { p in
        LabeledContent(kilos(p.kg)) { Text(fechaCorta(p.fecha)) }
      }
      .onDelete { indices in indices.map { pesos[$0].id }.forEach(pulga.borrar) }
      .deleteDisabled(!pulga.puedo(Tipo.peso))
    }
    .listaBlanca()
    .navigationTitle("Peso")
    .toolbar { if pulga.puedo(Tipo.peso) { EditButton() } }
  }

  private var pesos: [Peso] { pulga.hogar?.pesos.reversed() ?? [] }
}

struct AnotarPeso: View {
  @Environment(Pulga.self) private var pulga
  @State private var kg = ""
  @State private var fecha: String? = Date().iso
  @FocusState private var escribiendo: Bool

  var body: some View {
    Editor(titulo: "Anotar peso", listo: leerKilos(kg) != nil) {
      guard let kilos = leerKilos(kg) else { return }
      pulga.guardar(Tipo.peso, ["kg": .decimal(kilos), "fecha": Valor(fecha)])
    } contenido: {
      LabeledContent("Kilos") {
        TextField("0,0", text: $kg).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
          .focused($escribiendo)
      }
      CampoFecha(titulo: "Fecha", iso: $fecha, hasta: Date(), sePuedeQuitar: false)
    }
    .presentationDetents([.medium, .large])
    .onAppear { escribiendo = true }
  }
}
