import ActivityKit
import UIKit
import UserNotifications

/// Avisos, notificaciones y paseo en vivo.
@MainActor final class ServiciosTelefono: NSObject, Servicios {
  private let centro = UNUserNotificationCenter.current()
  private var programando: Task<Void, Never>?

  override init() {
    super.init()
    centro.delegate = self
  }

  func alCambiar(_ pulga: Pulga) {
    let manadas = pulga.hogares.filter { $0.enlace?.creada == true && $0.enlace?.fuera != true }
    Claves.guardar(Dictionary(uniqueKeysWithValues: manadas.map { ($0.id, $0.enlace!.clave) }))
    // Quien usa Pulga sin manada no necesita que Apple sepa de su teléfono.
    if !manadas.isEmpty, pulga.destino == nil { UIApplication.shared.registerForRemoteNotifications() }
    // Al sincronizar cambian muchas cosas juntas: se programa una vez, y
    // nunca dos a la vez.
    let previa = programando
    previa?.cancel()
    programando = Task { [centro] in
      await previa?.value
      try? await Task.sleep(for: .milliseconds(300))
      if Task.isCancelled { return }
      let plan = Aviso.planear(
        pulga.hogares.map { ($0, pulga.yoEn($0)?.id) }, ahora: pulga.ahora())
      centro.removeAllPendingNotificationRequests()
      for (i, aviso) in plan.enumerated() {
        if Task.isCancelled { return }
        let contenido = UNMutableNotificationContent()
        contenido.title = aviso.titulo
        contenido.body = aviso.cuerpo
        contenido.sound = .default
        contenido.threadIdentifier = "rutina"
        // Por hora local: en un viaje, el desayuno sigue siendo a las 8.
        let cuando = UNCalendarNotificationTrigger(
          dateMatching: aviso.cuando.componentes, repeats: false)
        // Sin permiso falla, y Rutina ya muestra que están apagados.
        try? await centro.add(
          UNNotificationRequest(identifier: "aviso-\(i)", content: contenido, trigger: cuando))
      }
    }
  }

  func pedirPermiso() async {
    if await centro.notificationSettings().authorizationStatus == .denied {
      // Ya dijo que no: el sistema no vuelve a preguntar y hay que ir a Ajustes.
      if let ajustes = URL(string: UIApplication.openNotificationSettingsURLString) {
        await UIApplication.shared.open(ajustes)
      }
    } else {
      _ = try? await centro.requestAuthorization(options: [.alert, .sound])
    }
  }

  func avisosPermitidos() async -> Bool {
    await centro.notificationSettings().authorizationStatus == .authorized
  }

  func avisar(_ n: Novedad) {
    let c = UNMutableNotificationContent()
    c.title = n.titulo
    c.body = n.cuerpo
    c.sound = .default
    centro.add(UNNotificationRequest(identifier: n.id, content: c, trigger: nil))
  }

  func paseoEmpezo(_ nombre: String, _ inicio: Date) {
    guard ActivityAuthorizationInfo().areActivitiesEnabled,
      // Al abrir la app se vuelve a pedir: si ya está a la vista, no se repite.
      !Activity<PaseoAttributes>.activities.contains(where: { $0.activityState == .active })
    else { return }
    // Si falla, el paseo se cuenta igual dentro de la app.
    _ = try? Activity.request(
      attributes: PaseoAttributes(nombre: nombre),
      content: .init(state: .init(inicio: inicio), staleDate: nil))
  }

  func paseoTermino() {
    Task {
      for actividad in Activity<PaseoAttributes>.activities {
        await actividad.end(nil, dismissalPolicy: .immediate)
      }
    }
  }
}

extension ServiciosTelefono: UNUserNotificationCenterDelegate {
  /// Con la app abierta también tiene que sonar.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
}
