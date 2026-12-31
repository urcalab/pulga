import AVFoundation
import SwiftUI

/// Los videos se achican en el teléfono antes de subirlos.
enum Video {
  /// En segundos. De uno más largo se elige qué parte.
  static let maximo = 60.0
  /// Bytes por segundo: un minuto queda en unos 16 MB.
  private static let peso = 265_000.0

  /// Uno ya guardado. Su nombre no termina en .mp4, y sin decirlo iOS no lo abre.
  static func guardado(_ archivo: URL) -> AVURLAsset {
    AVURLAsset(url: archivo, options: [AVURLAssetOverrideMIMETypeKey: "video/mp4"])
  }

  static func cuadro(_ video: AVAsset, en segundo: Double = 0) async -> UIImage? {
    let g = AVAssetImageGenerator(asset: video)
    g.appliesPreferredTrackTransform = true
    g.maximumSize = CGSize(width: 1280, height: 1280)
    g.requestedTimeToleranceBefore = .zero
    return (try? await g.image(at: CMTime(seconds: segundo, preferredTimescale: 600)).image)
      .map { UIImage(cgImage: $0) }
  }

  /// En 720p y liviano, sin lo que trae el original, como el lugar donde se grabó.
  static func achicar(
    _ video: AVAsset, desde: Double, dura: Double, avance: @escaping @MainActor (Double) -> Void
  ) async throws -> URL {
    guard let s = AVAssetExportSession(asset: video, presetName: AVAssetExportPreset1280x720)
    else { throw CocoaError(.fileReadUnsupportedScheme) }
    let largo = min(maximo, dura - desde)
    let destino = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
    s.outputURL = destino
    s.outputFileType = .mp4
    s.metadataItemFilter = .forSharing()
    s.timeRange = CMTimeRange(
      start: CMTime(seconds: desde, preferredTimescale: 600),
      duration: CMTime(seconds: largo, preferredTimescale: 600))
    s.fileLengthLimit = Int64(max(500_000, largo * peso))
    let reloj = Task { @MainActor in
      while !Task.isCancelled {
        avance(Double(s.progress))
        try? await Task.sleep(for: .milliseconds(200))
      }
    }
    defer { reloj.cancel() }
    await withTaskCancellationHandler { await s.export() } onCancel: { s.cancelExport() }
    guard s.status == .completed else {
      try? FileManager.default.removeItem(at: destino)
      throw s.error ?? CancellationError()
    }
    return destino
  }

  /// «0:35».
  static func reloj(_ segundos: Double) -> String {
    String(format: "%d:%02d", Int(segundos) / 60, Int(segundos) % 60)
  }
}

/// La señal de que algo es un video.
struct IconoVideo: View {
  var lado: CGFloat = 52
  var body: some View {
    Image(systemName: "play.fill").font(.system(size: lado * 0.42, weight: .bold)).foregroundStyle(.white)
      .offset(x: lado * 0.03)
      .frame(width: lado, height: lado).background(.black.opacity(0.5), in: .circle)
      .accessibilityHidden(true)
  }
}

/// Parte y para al tocarlo.
struct Reproductor: View {
  let player: AVPlayer
  var nombre = "Video"
  @State private var andando = false

  var body: some View {
    Pantalla(player: player)
      .overlay { if !andando { IconoVideo(lado: 64) } }
      .overlay(alignment: .bottomLeading) { avance }
      .contentShape(.rect)
      .onTapGesture(perform: tocar)
      .onReceive(player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)) {
        andando = $0 != .paused
      }
      .accessibilityElement()
      .accessibilityLabel(nombre)
      .accessibilityValue(andando ? "Andando" : "En pausa")
      .accessibilityAddTraits([.isButton, .startsMediaSession])
      .accessibilityAction(.default, tocar)
  }

  private var avance: some View {
    TimelineView(.animation(minimumInterval: 0.05, paused: !andando)) { _ in
      GeometryReader { caja in
        Color.naranjo.frame(width: caja.size.width * parte)
      }
    }
    .frame(height: 4).accessibilityHidden(true)
  }

  private var parte: CGFloat {
    guard let dura = player.currentItem?.duration.seconds, dura.isFinite, dura > 0 else { return 0 }
    return min(1, max(0, player.currentTime().seconds / dura))
  }

  private func tocar() {
    if andando { return player.pause() }
    player.partir(deNuevo: parte > 0.99)
  }

  private struct Pantalla: UIViewRepresentable {
    let player: AVPlayer

    final class Vista: UIView {
      override class var layerClass: AnyClass { AVPlayerLayer.self }
      var capa: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Vista { Vista() }
    func updateUIView(_ v: Vista, context: Context) { v.capa.player = player }
  }
}

extension AVPlayer {
  /// Se oye aunque el teléfono esté en silencio: es un video que alguien abrió para verlo.
  func partir(deNuevo: Bool = false) {
    try? AVAudioSession.sharedInstance().setCategory(.playback)
    if deNuevo { seek(to: .zero) }
    play()
  }

  /// Y la música que estaba sonando sigue.
  func soltar() {
    pause()
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}

/// El video de algo que se hizo. Parte solo cuando queda a la vista; antes se ve su portada.
struct VideoDeHecho: View {
  let id: String
  let nombre: String
  let aLaVista: Bool
  @Environment(Pulga.self) private var pulga
  @State private var player: AVPlayer?
  @State private var falta = false

  var body: some View {
    ZStack {
      FotoDeHecho(id: id).allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityHidden(true)
      if let player {
        Reproductor(player: player, nombre: nombre)
      } else if falta {
        Text("El video todavía no llega. Revisa la conexión, o espera a que suba desde el otro teléfono.")
          .multilineTextAlignment(.center).padding(16)
          .background(.white.opacity(0.92), in: .rect(cornerRadius: 14)).padding(24)
      } else {
        ProgressView().controlSize(.large).tint(.white)
          .padding(18).background(.black.opacity(0.5), in: .circle)
          .accessibilityLabel("Cargando el video")
      }
    }
    .task(id: aLaVista) {
      guard aLaVista else {
        player?.pause()
        return
      }
      while player == nil, !Task.isCancelled {
        if let archivo = await pulga.video(id) {
          player = AVPlayer(playerItem: AVPlayerItem(asset: Video.guardado(archivo)))
        } else {
          falta = true
          try? await Task.sleep(for: .seconds(10))
        }
      }
      if !Task.isCancelled { player?.partir() }
    }
    .onDisappear { player?.soltar() }
  }
}

/// Uno que todavía no se guarda. Si dura más de lo que cabe, se elige desde dónde.
struct RevisarVideo: View {
  let suyo: PorEncuadrar
  @State private var desde: Double
  @State private var player: AVPlayer

  init(_ suyo: PorEncuadrar) {
    self.suyo = suyo
    _desde = State(initialValue: suyo.desde)
    _player = State(initialValue: AVPlayer(playerItem: suyo.video.map(AVPlayerItem.init(asset:))))
  }

  var body: some View {
    VStack(spacing: 16) {
      Reproductor(player: player).padding(.horizontal, 20).padding(.top, 16)
      if suyo.dura > Video.maximo {
        Slider(value: $desde, in: 0...(suyo.dura - Video.maximo)) { moviendo in
          if moviendo { player.pause() } else { player.partir() }
        }
        .tint(.naranjo).padding(.horizontal, 20)
        .accessibilityLabel("Desde dónde").accessibilityValue(Video.reloj(desde))
        Text("Dura \(Video.reloj(suyo.dura)). Se guarda un minuto, desde \(Video.reloj(desde)).").pie()
      } else {
        Text("Dura \(Video.reloj(suyo.dura)).").pie()
      }
    }
    .onChange(of: desde) {
      suyo.desde = desde
      player.seek(
        to: CMTime(seconds: desde, preferredTimescale: 600), toleranceBefore: .zero,
        toleranceAfter: CMTime(seconds: 0.2, preferredTimescale: 600))
    }
    .onDisappear { player.soltar() }
  }
}

extension Text {
  fileprivate func pie() -> some View {
    font(.subheadline).foregroundStyle(Color.gris).monospacedDigit()
      .multilineTextAlignment(.center).padding(.horizontal, 20)
  }
}
