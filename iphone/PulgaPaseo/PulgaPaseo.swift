import ActivityKit
import SwiftUI
import WidgetKit

/// Cronómetro del paseo en la pantalla bloqueada y la Dynamic Island.
@main
struct PulgaPaseo: WidgetBundle {
  var body: some Widget { PaseoEnVivo() }
}

struct PaseoEnVivo: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: PaseoAttributes.self) { contexto in
      HStack(spacing: 14) {
        Image("Pulga").resizable().scaledToFit().frame(height: 58).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text("\(contexto.attributes.nombre) está de paseo").font(.subheadline)
          Text(contexto.state.inicio, style: .timer)
            .font(.system(size: 34, weight: .heavy)).monospacedDigit()
        }
        Spacer(minLength: 0)
      }
      .foregroundStyle(Color.tinta)
      .padding(16)
      .activityBackgroundTint(.white)
      .activitySystemActionForegroundColor(.tinta)
    } dynamicIsland: { contexto in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(contexto.attributes.nombre, systemImage: "pawprint.fill")
            .foregroundStyle(Color.naranjo)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(contexto.state.inicio, style: .timer)
            .font(.title2.weight(.heavy)).monospacedDigit()
            .multilineTextAlignment(.trailing).frame(maxWidth: 110)
        }
        DynamicIslandExpandedRegion(.bottom) {
          Text("Toca para terminar el paseo").font(.footnote).foregroundStyle(.secondary)
        }
      } compactLeading: {
        Image(systemName: "pawprint.fill").foregroundStyle(Color.naranjo)
      } compactTrailing: {
        Text(contexto.state.inicio, style: .timer)
          .monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 52)
      } minimal: {
        Image(systemName: "pawprint.fill").foregroundStyle(Color.naranjo)
      }
      .keylineTint(.naranjo)
    }
  }
}
