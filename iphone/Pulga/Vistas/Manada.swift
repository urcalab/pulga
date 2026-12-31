import CoreImage.CIFilterBuiltins
import SwiftUI

struct PantallaManada: View {
  let crear: () -> Void
  let entrar: () -> Void

  @Environment(Pulga.self) private var pulga
  @State private var editando: Persona?
  @State private var agregando = false
  @State private var invitando: Persona?
  @State private var quitando: Hogar?

  var body: some View {
    NavigationStack {
      List {
        if let hogar = pulga.hogar {
          portada(hogar)
          personas(hogar, edita: pulga.soyDueno)
          estado(hogar)
        }
        mascotas
        if let hogar = pulga.hogar { privacidad(hogar) }
      }
      .listaBlanca()
      .navigationTitle("Manada")
    }
    .sheet(item: $editando) { EditorPersona($0, foto: pulga.hogar?.cara($0)) }
    .sheet(isPresented: $agregando) { EditorPersona(nil) }
    .sheet(item: $invitando) { Invitar(persona: $0) }
    .alert(
      "¿Quitar a \(quitando?.mascota?.nombre ?? "esta mascota") de este teléfono?",
      isPresented: Binding { quitando != nil } set: { if !$0 { quitando = nil } },
      presenting: quitando
    ) { h in
      Button("Cancelar", role: .cancel) {}
      Button("Quitar", role: .destructive) { pulga.olvidar(h) }
    } message: { h in
      Text(
        h.personas.count > 1 && h.enlace?.creada == true
          ? "Se borran sus datos de este teléfono. Los conservan quienes ya entraron a la manada; si nadie más ha entrado, se pierden. Para volver necesitas otra invitación."
          : "Se borran sus datos y no se pueden recuperar: nadie más los tiene.")
    }
  }

  @ViewBuilder private func portada(_ hogar: Hogar) -> some View {
    let foto = retrato(hogar.fotoManada)
    if pulga.puedo(Tipo.manada) {
      ElegirFoto(
        maximo: 1280, marco: .manada, jpg: Binding { hogar.fotoManada } set: { pulga.ponerFotoManada($0) }
      ) {
        if let foto {
          Portada(foto: foto).accessibilityLabel("Cambiar la foto de la manada")
        } else {
          Label("Agregar una foto de la manada", systemImage: "camera.fill")
            .fontWeight(.semibold).foregroundStyle(Color.acento)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(Color.suave, in: .rect(cornerRadius: 20))
        }
      }
      .buttonStyle(.borderless).sinLinea()
    } else if let foto {
      Portada(foto: foto).accessibilityLabel("Foto de la manada").sinLinea()
    }
  }

  @ViewBuilder private func estado(_ hogar: Hogar) -> some View {
    if let e = hogar.enlace, e.creada {
      let (texto, icono) =
        switch pulga.conexion {
        case .alDia where hogar.pendientes.isEmpty: ("Todos al día", "checkmark.circle.fill")
        case .alDia: ("Sincronizando", "arrow.triangle.2.circlepath")
        case .sinConexion:
          ("Sin conexión. Lo que marques se manda solo cuando vuelva.", "wifi.slash")
        case .lleno:
          ("No queda espacio para sincronizar. Borra fotos antiguas de la ficha.",
            "exclamationmark.triangle.fill")
        }
      Label(texto, systemImage: icono)
        .font(.footnote).foregroundStyle(pulga.conexion == .lleno ? Color.rojo : .gris).sinLinea()
      if pulga.fotosLlenas {
        Label(
          "No caben más fotos de paseos. Las nuevas quedan solo en este teléfono hasta que borren algunas antiguas.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .font(.footnote).foregroundStyle(Color.rojo).sinLinea()
      }
      if pulga.videosLlenos {
        Label(
          "No caben más videos. Los nuevos quedan solo en este teléfono hasta que borren algunos antiguos.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .font(.footnote).foregroundStyle(Color.rojo).sinLinea()
      }
    }
  }

  @ViewBuilder private func personas(_ hogar: Hogar, edita: Bool) -> some View {
    let cuenta = hogar.reparto(ahora: pulga.ahora())
    Seccion(
      titulo: "Quiénes cuidan a \(hogar.mascota?.nombre ?? "tu mascota")",
      accion: edita ? "Agregar" : nil) { agregando = true }
    ForEach(hogar.personas) { p in
      let soyYo = p.id == pulga.yo?.id
      HStack {
        Fila(
          titulo: soyYo ? "\(p.nombre) (tú)" : p.nombre, detalle: resumen(p, cuenta[p.id]),
          tocar: edita ? { editando = p } : nil
        ) {
          Avatar(persona: p)
        } final: {
        }
        if soyYo { miFoto(p, hogar, edita: edita) }
        if edita, !soyYo, !hogar.estaDentro(p) {
          Button("Invitar") { invitando = p }.enLinea()
        }
      }
    }
    if !cuenta.isEmpty {
      Text("Comidas y paseos de los últimos 7 días.")
        .font(.footnote).foregroundStyle(Color.gris).sinLinea()
    }
  }

  /// Los dueños también la cambian al editar a la persona; los demás, solo aquí.
  @ViewBuilder private func miFoto(_ p: Persona, _ hogar: Hogar, edita: Bool) -> some View {
    let falta = hogar.cara(p) == nil
    if falta || !edita {
      ElegirFoto(
        maximo: Persona.ladoCara, marco: .redondo,
        jpg: Binding { hogar.cara(p) } set: { pulga.ponerFoto($0, a: p) }
      ) { Text(falta ? "Poner foto" : "Cambiar foto") }
      .enLinea()
    }
  }

  @ViewBuilder private func privacidad(_ hogar: Hogar) -> some View {
    Seccion(titulo: "Privacidad")
    if pulga.soyDueno {
      Toggle(
        "Compartir su ficha sin nombres",
        isOn: Binding { hogar.secretoFicha != nil } set: { pulga.compartirFicha($0) }
      )
      .tint(.naranjo).sinLinea()
      Text(explicacionFicha + " Si lo apagas, se borra.")
        .font(.footnote).foregroundStyle(Color.gris).sinLinea()
    }
    Link("Política de privacidad", destination: URL(string: "https://pulga.urcalab.com/privacidad")!)
      .enLinea().foregroundStyle(Color.acento).sinLinea()
    Link("Términos", destination: URL(string: "https://pulga.urcalab.com/terminos")!)
      .enLinea().foregroundStyle(Color.acento).sinLinea()
  }

  @ViewBuilder private var mascotas: some View {
    Seccion(titulo: "Mascotas en este teléfono")
    ForEach(pulga.hogares) { h in
      let activa = h.id == pulga.hogar?.id
      HStack {
        Fila(
          titulo: h.mascota?.nombre ?? "Mascota",
          detalle: activa ? "La que estás viendo" : "Toca para verla",
          tocar: activa ? nil : { pulga.activar(h) }
        ) {
          FotoMascota(jpg: h.mascota?.foto, lado: 40)
        } final: {
        }
        Button("Quitar de este teléfono", systemImage: "trash") { quitando = h }
          .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Color.gris)
          .frame(width: 44, height: 44)
      }
    }
    Button("Agregar otra mascota", systemImage: "plus", action: crear)
      .enLinea().sinLinea()
    Button("Entrar a otra manada", systemImage: "person.badge.plus", action: entrar)
      .enLinea().sinLinea()
  }

  private func resumen(_ p: Persona, _ r: Reparto?) -> String {
    guard let r, r.total > 0 else { return p.rol.nombre }
    return [
      p.rol.nombre, r.comidas > 0 ? contar(r.comidas, "comida", "comidas") : nil,
      r.paseos > 0 ? contar(r.paseos, "paseo", "paseos") : nil,
      r.caminado >= 60 ? "\(duracionTexto(r.caminado)) caminando" : nil,
    ].compactMap { $0 }.joined(separator: " · ")
  }
}

struct Portada: View {
  let foto: UIImage
  static let proporcion: CGFloat = 1.6

  var body: some View {
    Color.suave.aspectRatio(Self.proporcion, contentMode: .fit)
      .overlay { Image(uiImage: foto).resizable().scaledToFill() }
      .clipShape(.rect(cornerRadius: 20)).contentShape(.rect)
      .accessibilityElement(children: .ignore).accessibilityAddTraits(.isImage)
  }
}

/// El QR para quien está al lado y el enlace para quien está lejos.
private struct Invitar: View {
  let persona: Persona
  @Environment(Pulga.self) private var pulga
  @Environment(\.dismiss) private var cerrar
  @State private var enlace: URL?
  @State private var qr: UIImage?
  @State private var problema: String?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 20) {
          if let enlace, let qr {
            Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
              .frame(maxWidth: 260).accessibilityLabel("Código QR de la invitación")
            Text(
              "Que \(persona.nombre) le apunte con la cámara de su teléfono y toque el aviso que aparece, o mándale el enlace."
            )
              .multilineTextAlignment(.center)
            ShareLink(item: enlace) {
              Label("Mandar enlace", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .principal()
            Text(
              "Sirve una sola vez y vence en siete días. No lo publiques: quien lo abra primero entra como \(persona.nombre)."
            )
            .font(.footnote).foregroundStyle(Color.gris).multilineTextAlignment(.center)
          } else if let problema {
            Text(problema).multilineTextAlignment(.center)
            Button("Intentar de nuevo") { Task { await preparar() } }.principal()
          } else {
            ProgressView("Preparando la invitación").frame(maxWidth: .infinity, minHeight: 260)
          }
        }
        .padding(24)
      }
      .background(.white)
      .navigationTitle("Invitar a \(persona.nombre)").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } } }
    }
    .task { await preparar() }
  }

  private func preparar() async {
    problema = nil
    do {
      let url = try await pulga.invitar(persona).url
      qr = Self.codigo(url.absoluteString)
      enlace = url
    } catch {
      problema = (error as? Problema ?? .sinConexion).mensaje
    }
  }

  private static func codigo(_ texto: String) -> UIImage? {
    let filtro = CIFilter.qrCodeGenerator()
    filtro.message = Data(texto.utf8)
    guard let salida = filtro.outputImage,
      let imagen = CIContext().createCGImage(salida, from: salida.extent)
    else { return nil }
    return UIImage(cgImage: imagen)
  }
}

private struct EditorPersona: View {
  private let p: Persona?
  @Environment(Pulga.self) private var pulga
  @State private var nombre: String
  @State private var telefono: String
  @State private var rol: Rol
  @State private var foto: String?
  @State private var invitando = false

  init(_ p: Persona?, foto: String? = nil) {
    self.p = p
    _foto = State(initialValue: foto)
    _nombre = State(initialValue: p?.nombre ?? "")
    _telefono = State(initialValue: p?.telefono ?? "")
    _rol = State(initialValue: p?.rol ?? .cuidador)
  }

  var body: some View {
    let soyYo = p != nil && p?.id == pulga.yo?.id
    Editor(
      titulo: p?.nombre ?? "Nueva persona", listo: nombre.oNada != nil,
      borrado: soyYo
        ? nil
        : p.map { p in
          .init(
            boton: "Sacar de la manada", titulo: "¿Sacar a \(p.nombre)?",
            texto:
              "Sus turnos quedan libres y deja de recibir cambios. Lo que marcó sigue en el historial.",
            accion: { pulga.borrar(p.id) })
        }, guardar: guardar
    ) {
      Section {
        ElegirFoto(maximo: Persona.ladoCara, marco: .redondo, jpg: $foto) {
          VStack {
            Cara(foto: foto, nombre: nombre, color: p?.color ?? pulga.hogar?.personas.count ?? 0, lado: 104)
            Text(foto == nil ? "Agregar foto" : "Cambiar foto")
          }
          .frame(maxWidth: .infinity)
        }
        .listRowBackground(Color.white)
      }
      Section {
        TextField("Nombre", text: $nombre).textInputAutocapitalization(.words)
        TextField("Teléfono", text: $telefono).keyboardType(.phonePad)
      } footer: {
        Text("El teléfono es para que quien cuide pueda llamarle desde la pantalla de emergencia.")
      }
      if soyYo {
        Text("Tu rol lo puede cambiar otro dueño.")
          .foregroundStyle(Color.gris).listRowBackground(Color.white)
      } else {
        Section {
          Picker("Rol", selection: $rol) {
            ForEach([Rol.dueno, .cuidador, .veterinaria], id: \.self) { Text($0.nombre) }
          }
          .pickerStyle(.inline).labelsHidden()
        } footer: {
          Text(rol.explicacion)
        }
      }
      if p == nil {
        Text("Después de guardar, toca «Invitar» para que entre desde su teléfono.")
          .foregroundStyle(Color.gris).listRowBackground(Color.white)
      } else if let p, !soyYo, pulga.hogar?.estaDentro(p) == true {
        Section {
          Button("Invitar de nuevo") { invitando = true }.foregroundStyle(Color.acento)
        } footer: {
          Text("Ya está en la manada. Si cambió de teléfono, al entrar con el nuevo se desconecta el anterior.")
        }
      }
    }
    .sheet(isPresented: $invitando) { if let p { Invitar(persona: p) } }
  }

  private func guardar() {
    var datos: Datos = [
      "nombre": .texto(nombre.recortado), "telefono": Valor(telefono.oNada),
    ]
    if rol != p?.rol { datos["rol"] = .texto(rol.rawValue) }
    if p == nil { datos["color"] = .entero(pulga.hogar?.personas.count ?? 0) }
    guard let r = pulga.guardar(Tipo.persona, datos, id: p?.id) else { return }
    let persona = Persona(r: r)
    if foto != pulga.hogar?.cara(persona) { pulga.ponerFoto(foto, a: persona) }
  }
}

extension Rol {
  fileprivate var explicacion: String {
    switch self {
    case .dueno: "Ve y edita todo, e invita a otras personas."
    case .cuidador:
      "Ve la rutina, la ficha y las emergencias, y marca comidas y paseos. No ve las fotos de documentos."
    case .veterinaria:
      "Ve todo, y edita la ficha, la salud y el peso. No recibe avisos de la rutina."
    }
  }
}
