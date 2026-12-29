import AVFoundation
import SwiftUI

/// Lee el QR de una invitación sin salir de Pulga.
struct EscanearInvitacion: View {
  let alLeer: (Invitacion) -> Void

  @Environment(\.dismiss) private var cerrar
  @Environment(\.openURL) private var abrir
  @State private var permiso = AVCaptureDevice.authorizationStatus(for: .video)
  @State private var ajeno = false

  var body: some View {
    NavigationStack {
      Group {
        switch permiso {
        case .authorized:
          Lector { texto in
            guard let i = Invitacion(texto) else { return ajeno = true }
            cerrar()
            alLeer(i)
          }
          .ignoresSafeArea(edges: .bottom)
          .overlay(alignment: .bottom) {
            Text(
              ajeno
                ? "Ese código no es una invitación de Pulga."
                : "Apunta al código QR que te muestran en Manada, al tocar «Invitar»."
            )
            .multilineTextAlignment(.center).padding(16)
            .background(.white, in: .rect(cornerRadius: 16)).padding(24)
          }
        case .notDetermined: Color.white
        default:
          VStack(spacing: 20) {
            Text("Pulga no tiene permiso para usar la cámara.").multilineTextAlignment(.center)
            Button("Abrir Ajustes") { abrir(URL(string: UIApplication.openSettingsURLString)!) }
              .principal()
          }
          .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
        }
      }
      .navigationTitle("Escanear código QR").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
      }
    }
    .task {
      guard permiso == .notDetermined else { return }
      permiso = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied
    }
  }
}

private struct Lector: UIViewRepresentable {
  let alLeer: (String) -> Void

  func makeUIView(context: Context) -> Visor { Visor() }
  func updateUIView(_ v: Visor, context: Context) { v.alLeer = alLeer }
  static func dismantleUIView(_ v: Visor, coordinator: ()) { v.parar() }

  final class Visor: UIView, AVCaptureMetadataOutputObjectsDelegate {
    var alLeer: ((String) -> Void)?
    private var ultimo: String?
    private let sesion = AVCaptureSession()
    /// Partir y parar la cámara demora: no puede ser en el hilo de la pantalla.
    private let cola = DispatchQueue(label: "cl.urcalab.pulga.qr")

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    init() {
      super.init(frame: .zero)
      backgroundColor = .black
      let salida = AVCaptureMetadataOutput()
      guard let camara = AVCaptureDevice.default(for: .video),
        let entrada = try? AVCaptureDeviceInput(device: camara), sesion.canAddInput(entrada),
        sesion.canAddOutput(salida)
      else { return }
      sesion.addInput(entrada)
      sesion.addOutput(salida)
      salida.setMetadataObjectsDelegate(self, queue: .main)
      salida.metadataObjectTypes = [.qr]
      let vista = layer as! AVCaptureVideoPreviewLayer
      vista.session = sesion
      vista.videoGravity = .resizeAspectFill
      cola.async { [sesion] in sesion.startRunning() }
    }
    required init?(coder: NSCoder) { nil }

    func parar() { cola.async { [sesion] in sesion.stopRunning() } }

    func metadataOutput(
      _ salida: AVCaptureMetadataOutput, didOutput objetos: [AVMetadataObject],
      from conexion: AVCaptureConnection
    ) {
      // La cámara lee el mismo código varias veces por segundo.
      guard let texto = (objetos.first as? AVMetadataMachineReadableCodeObject)?.stringValue,
        texto != ultimo
      else { return }
      ultimo = texto
      alLeer?(texto)
    }
  }
}
