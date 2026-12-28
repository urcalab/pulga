import UserNotifications

/// La notificación llega cifrada: aquí se descifra antes de mostrarla. Si no se
/// puede, queda el texto que mandó el servidor.
final class PulgaAvisos: UNNotificationServiceExtension {
  private var mostrar: (() -> Void)?

  override func didReceive(
    _ pedido: UNNotificationRequest, withContentHandler listo: @escaping (UNNotificationContent) -> Void
  ) {
    let c = pedido.content.mutableCopy() as! UNMutableNotificationContent
    mostrar = { listo(c) }
    if let r = Claves.abrir(c.userInfo) {
      c.title = r.texto("titulo") ?? c.title
      c.body = r.texto("cuerpo") ?? c.body
    }
    listo(c)
  }

  override func serviceExtensionTimeWillExpire() { mostrar?() }
}
