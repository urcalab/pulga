import SwiftUI

struct Bienvenida: View {
  let crear: () -> Void
  let entrar: () -> Void

  var body: some View {
    GeometryReader { caja in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          Text("Pulga").font(.system(size: 72, weight: .black)).tracking(-3)
          Text("Comidas, paseos y salud de tu mascota, entre todos los que la cuidan.")
            .font(.title3)
          Spacer(minLength: 24)
          Image("PulgaGrande").resizable().scaledToFit()
            .frame(maxWidth: 330).frame(maxWidth: .infinity).accessibilityHidden(true)
          Spacer(minLength: 24)
          VStack(spacing: 12) {
            Button(action: crear) { Text("Agregar a mi mascota").frame(maxWidth: .infinity) }
              .principal()
            Button(action: entrar) { Text("Me invitaron").frame(maxWidth: .infinity) }
              .secundario()
            Text("Sin cuentas ni correos. Funciona sin conexión.")
              .font(.footnote).foregroundStyle(Color.gris).multilineTextAlignment(.center)
              .padding(.top, 4)
          }
        }
        .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 12)
        .frame(minHeight: caja.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .background(.white)
  }
}

struct CrearMascota: View {
  let alTerminar: () -> Void

  @Environment(Pulga.self) private var pulga
  @State private var mascota = ""
  @State private var yo = ""
  @State private var especie = "Perro"
  @State private var nacimiento: String?
  @State private var ejemplo = true
  @State private var compartir = true

  var body: some View {
    Editor(
      titulo: "Tu mascota", boton: "Listo", listo: mascota.oNada != nil && yo.oNada != nil,
      guardar: guardar
    ) {
      Section {
        TextField("¿Cómo se llama?", text: $mascota).textInputAutocapitalization(.words)
        Picker("Especie", selection: $especie) {
          ForEach(["Perro", "Gato", "Otro"], id: \.self) { Text($0) }
        }
        CampoFecha(titulo: "Nacimiento", iso: $nacimiento, hasta: Date())
      }
      Section {
        TextField("Tu nombre", text: $yo).textInputAutocapitalization(.words)
          .textContentType(.givenName)
      } footer: {
        Text("Para que se sepa quién hizo cada cosa.")
      }
      Section {
        Toggle("Partir con una rutina de ejemplo", isOn: $ejemplo).tint(.naranjo)
      } footer: {
        Text("Dos comidas al día y, si es perro, dos paseos. Después cambias las horas.")
      }
      Section {
        Toggle("Compartir su ficha sin nombres", isOn: $compartir).tint(.naranjo)
      } footer: {
        Text(explicacionFicha + " Lo cambias cuando quieras en Manada.")
      }
      Section {
      } footer: {
        Text("Al tocar «Listo» aceptas los [términos](https://pulga.urcalab.com/terminos) y la [política de privacidad](https://pulga.urcalab.com/privacidad).")
      }
    }
    .onAppear { yo = pulga.yo?.nombre ?? "" }
  }

  private func guardar() {
    pulga.crearHogar(
      mascota: [
        "nombre": .texto(mascota.recortado), "especie": .texto(especie),
        "nacimiento": Valor(nacimiento),
      ], miNombre: yo.recortado, compartirFicha: compartir)
    if ejemplo {
      let ahora = pulga.ahora()
      let horarios: [(Clase, String, String)] = [
        (.comida, "Desayuno", "08:00"), (.paseo, "Paseo de la mañana", "08:30"),
        (.comida, "Cena", "19:00"), (.paseo, "Paseo de la tarde", "19:30"),
      ]
      for (clase, titulo, hora) in horarios where clase != .paseo || especie == "Perro" {
        pulga.guardar(
          Tipo.rutina,
          [
            "clase": .texto(clase.rawValue), "titulo": .texto(titulo), "hora": .texto(hora),
            "dias": .lista((1...7).map(Valor.entero)), "desde": .texto(primerDia(hora, ahora)),
          ])
      }
    }
    alTerminar()
  }
}

let explicacionFicha =
  "Urcalab recibe su especie, raza, sexo, mes de nacimiento, esterilización, peso, vacunas, tratamientos y condiciones, para estudios y servicios para mascotas. Nunca nombres, teléfonos, chip, notas ni fotos."

/// Un horario nuevo cuya hora ya pasó parte mañana: si no, aparecería atrasado
/// apenas se guarda. Hoy se ve igual, ver `Tarea.yaPaso`.
func primerDia(_ hora: String, _ ahora: Date) -> String {
  ahora.mas(dias: ahora.con(hora: hora) < ahora ? 1 : 0).iso
}

/// Para quien recibió el enlace pero no lo pudo abrir directo.
struct Entrar: View {
  let alEntrar: (Invitacion) -> Void
  @Environment(\.dismiss) private var cerrar
  @State private var enlace = ""
  @State private var escaneando = false

  var body: some View {
    let invitacion = Invitacion(enlace)
    NavigationStack {
      Form {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
          Section {
            Button("Escanear código QR", systemImage: "qrcode.viewfinder") { escaneando = true }
          }
          .listRowBackground(Color.suave)
        }
        Section {
          TextField("Pega aquí el enlace", text: $enlace, axis: .vertical)
            .lineLimit(1...3).textInputAutocapitalization(.never).autocorrectionDisabled()
        } footer: {
          Text(
            enlace.oNada != nil && invitacion == nil
              ? "Ese enlace no es una invitación de Pulga, o está incompleto."
              : "Si te mandaron un enlace, tócalo o pégalo aquí."
          )
        }
        .listRowBackground(Color.suave)
      }
      .scrollContentBackground(.hidden).background(.white)
      .navigationTitle("Me invitaron").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Entrar") {
            cerrar()
            if let invitacion { alEntrar(invitacion) }
          }
          .disabled(invitacion == nil)
        }
      }
    }
    .presentationDetents([.medium, .large])
    .fullScreenCover(isPresented: $escaneando) {
      EscanearInvitacion {
        cerrar()
        alEntrar($0)
      }
    }
  }
}

/// Cuando todavía no llega nada, o cuando ya no se puede seguir.
struct SinDatos: View {
  let hogar: Hogar
  @Environment(Pulga.self) private var pulga

  var body: some View {
    let fuera = hogar.enlace?.fuera == true
    VStack(spacing: 16) {
      Image("PulgaGrande").resizable().scaledToFit().frame(maxWidth: 200).accessibilityHidden(true)
      Text(fuera ? "Ya no estás en esta manada" : "Trayendo los datos")
        .font(.title2.weight(.heavy))
      Text(
        fuera
          ? "Un dueño te sacó, o entraste desde otro teléfono. Si fue un error, pide otra invitación."
          : pulga.conexion == .sinConexion
            ? "No hay conexión. Pulga lo intenta de nuevo cuando vuelvas a abrirla."
            : "Toma unos segundos."
      )
      .foregroundStyle(Color.gris).multilineTextAlignment(.center)
      if !fuera {
        Button("Intentar de nuevo") { Task { await pulga.sincronizar() } }.principal()
      }
      Button("Quitar de este teléfono") { pulga.olvidar(hogar) }.secundario()
    }
    .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
  }
}
