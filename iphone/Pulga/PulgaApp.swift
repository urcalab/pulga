import BackgroundTasks
import SwiftUI

/// Lo que iOS solo entrega por aquí: a dónde mandar las notificaciones y las que
/// llegan para sincronizar en silencio.
final class Delegado: NSObject, UIApplicationDelegate {
  /// Los videos que quedaron a medio hacer si la app se cerró de golpe.
  func application(
    _ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    let f = FileManager.default
    let quedaron = try? f.contentsOfDirectory(at: f.temporaryDirectory, includingPropertiesForKeys: [.isRegularFileKey])
    for u in quedaron ?? [] where (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
      try? f.removeItem(at: u)
    }
    Subidas.compartidas.abrir()
    return true
  }

  /// Terminó de subir un video con la app cerrada.
  func application(
    _ app: UIApplication, handleEventsForBackgroundURLSession id: String, completionHandler: @escaping () -> Void
  ) {
    Subidas.compartidas.alEntregarTodo = {
      Task {
        await PulgaApp.entregarVideos()
        completionHandler()
      }
    }
  }

  func application(
    _ app: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data
  ) {
    #if DEBUG
      let plataforma = "ios-sandbox"
    #else
      let plataforma = "ios"
    #endif
    PulgaApp.pulga.destino = (plataforma, token.map { String(format: "%02x", $0) }.joined())
    Task { await PulgaApp.pulga.sincronizar() }
  }

  func application(
    _ app: UIApplication, didReceiveRemoteNotification info: [AnyHashable: Any]
  ) async -> UIBackgroundFetchResult {
    await PulgaApp.pulga.sincronizar()
    // Lo que tarda en volver a programar los avisos del teléfono.
    try? await Task.sleep(for: .seconds(2))
    return .newData
  }
}

@main
struct PulgaApp: App {
  static let tarea = "cl.urcalab.pulga.sync"

  static func agendar() {
    let pedido = BGAppRefreshTaskRequest(identifier: tarea)
    pedido.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
    try? BGTaskScheduler.shared.submit(pedido)
  }

  /// Deja el próximo video en manos del sistema, sin esperar a que llegue: iOS da pocos segundos.
  @MainActor static func entregarVideos() async {
    Task { await pulga.subirVideos() }
    try? await Task.sleep(for: .seconds(5))
  }

  @MainActor static let pulga = Pulga(.delTelefono, ServiciosTelefono(), RedPulga())
  @UIApplicationDelegateAdaptor private var delegado: Delegado
  private var pulga: Pulga { Self.pulga }

  var body: some Scene {
    WindowGroup {
      Raiz()
        .environment(pulga)
        .environment(\.locale, espanol)
        .tint(.acento)
    }
    // Así deja de insistir con el desayuno que ya sirvió otra persona. Cuándo
    // corre lo decide iOS.
    .backgroundTask(.appRefresh(PulgaApp.tarea)) {
      await pulga.sincronizar()
      await PulgaApp.entregarVideos()
      await PulgaApp.agendar()
    }
  }
}

struct Raiz: View {
  private struct Mensaje {
    var titulo: String
    var texto: String
    var boton = "Entendido"
    var pideAvisos = false
  }

  @Environment(Pulga.self) private var pulga
  @Environment(\.scenePhase) private var fase
  @State private var pestana = 0
  /// Al cambiar se cierra cualquier hoja que esté abierta.
  @State private var vuelta = 0
  @State private var mensaje: Mensaje?
  @State private var entrando = false
  /// Con mala señal entrar tarda, y sin mostrarlo parece que el QR no hizo nada.
  @State private var llegando = false
  @State private var creando = false

  var body: some View {
    @Bindable var pulga = pulga
    contenido
      .id(vuelta)
      .overlay {
        if llegando {
          ProgressView("Entrando a la manada")
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
        }
      }
      .onOpenURL { recibir(Invitacion($0.absoluteString)) }
      .sheet(isPresented: $entrando) { Entrar(alEntrar: recibir) }
      .sheet(isPresented: $creando) {
        CrearMascota {
          pestana = 0
          Task { await pulga.pedirPermiso() }
        }
      }
      .alert(
        mensaje?.titulo ?? "",
        isPresented: Binding { mensaje != nil } set: { if !$0 { mensaje = nil } },
        presenting: mensaje
      ) { m in
        Button(m.boton) { if m.pideAvisos { Task { await pulga.pedirPermiso() } } }
      } message: {
        Text($0.texto)
      }
      .alert(
        "Algo salió mal",
        isPresented: Binding { pulga.falla != nil } set: { if !$0 { pulga.falla = nil } }
      ) {} message: {
        Text(pulga.falla ?? "")
      }
      .onChange(of: fase, initial: true) {
        if fase == .active { Task { await pulga.refrescar() } }
        if fase == .background, pulga.hogar?.enlace != nil {
          PulgaApp.agendar()
          terminarDeSubir()
        }
      }
      .task(id: fase) {
        // Con la app a la vista, lo que marcan los demás aparece solo.
        while fase == .active, !Task.isCancelled {
          await pulga.sincronizar()
          try? await Task.sleep(for: .seconds(30))
        }
      }
  }

  /// Unos segundos más para lo que se marcó justo antes de guardar el teléfono.
  private func terminarDeSubir() {
    let app = UIApplication.shared
    var permiso = UIBackgroundTaskIdentifier.invalid
    let soltar = {
      app.endBackgroundTask(permiso)
      permiso = .invalid
    }
    permiso = app.beginBackgroundTask(expirationHandler: soltar)
    Task {
      await pulga.sincronizar()
      await pulga.subirVideos()
      if permiso != .invalid { soltar() }
    }
  }

  @ViewBuilder private var contenido: some View {
    if let hogar = pulga.hogar {
      if hogar.enlace?.fuera == true || hogar.mascota == nil || pulga.yo == nil {
        SinDatos(hogar: hogar)
      } else {
        TabView(selection: $pestana) {
          PantallaHoy().tabItem { Label("Hoy", systemImage: "sun.max.fill") }.tag(0)
          PantallaRutina().tabItem { Label("Rutina", systemImage: "clock.fill") }.tag(1)
          PantallaSalud().tabItem { Label("Salud", systemImage: "heart.fill") }.tag(2)
          PantallaManada(crear: { creando = true }, entrar: { entrando = true })
            .tabItem { Label("Manada", systemImage: "person.2.fill") }.tag(3)
        }
      }
    } else {
      Bienvenida(crear: { creando = true }, entrar: { entrando = true })
    }
  }

  /// Único camino para una invitación, venga del QR, de un enlace o pegada.
  private func recibir(_ i: Invitacion?) {
    // Es fácil tocar dos veces el aviso de la cámara.
    guard !llegando else { return }
    llegando = true
    // Un aviso que quedó abierto taparía el resultado de esta.
    mensaje = nil
    creando = false
    entrando = false
    vuelta += 1
    Task {
      let nuevo: Mensaje
      do {
        guard let i else {
          throw Problema(
            "El enlace no es una invitación de Pulga, o llegó incompleto. Pide que te lo manden de nuevo.")
        }
        try await pulga.entrar(i)
        let m = pulga.hogar?.mascota?.nombre ?? "tu mascota"
        let yo = pulga.yo
        pestana = yo?.rol == .veterinaria ? 2 : 0
        nuevo = Mensaje(
          titulo: yo.map { "Hola, \($0.nombre)" } ?? "Ya entraste",
          texto: yo?.rol == .veterinaria
            ? "Ya puedes ver y completar la ficha de \(m)."
            : "Ya estás en la manada de \(m). Pulga te avisará de sus horarios si le das permiso.",
          boton: "Empezar", pideAvisos: yo?.rol != .veterinaria)
      } catch {
        nuevo = Mensaje(
          titulo: "No se pudo entrar", texto: (error as? Problema ?? .sinConexion).mensaje)
      }
      // iOS no muestra un mensaje mientras se está cerrando una hoja.
      try? await Task.sleep(for: .milliseconds(600))
      llegando = false
      mensaje = nuevo
    }
  }
}
