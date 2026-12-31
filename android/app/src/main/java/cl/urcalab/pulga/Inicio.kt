package cl.urcalab.pulga

import android.text.InputType
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import org.json.JSONArray

fun MainActivity.dibujo() = ImageView(this).apply {
    setImageResource(R.drawable.pulga)
    adjustViewBounds = true
    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
}

fun LinearLayout.bienvenida(act: MainActivity) {
    poner(act.titulo("Pulga", 64f).apply { letterSpacing = -0.04f })
    poner(act.texto("Comidas, paseos y salud de tu mascota, entre todos los que la cuidan.", 20f))
    espacio()
    poner(act.dibujo(), 300, arriba = 16)
    espacio()
    poner(act.boton("Agregar a mi mascota") { crearMascota(act) }, arriba = 16)
    poner(act.secundario("Me invitaron") { meInvitaron(act) }, arriba = 12)
    poner(act.texto("Sin cuentas ni correos. Funciona sin conexión.", 14f, GRIS).apply {
        gravity = Gravity.CENTER
    }, arriba = 16)
}

/** Cuando todavía no llega nada, o cuando ya no se puede seguir. */
fun LinearLayout.sinDatos(act: MainActivity, h: Hogar) {
    val fuera = h.enlace?.fuera == true
    fun centrado(v: android.widget.TextView) = v.apply { gravity = Gravity.CENTER }
    espacio()
    poner(act.dibujo(), 200)
    poner(centrado(act.titulo(if (fuera) "Ya no estás en esta manada" else "Trayendo los datos")), arriba = 16)
    poner(centrado(act.texto(
        when {
            fuera -> "Un dueño te sacó, o entraste desde otro teléfono. Si fue un error, pide otra invitación."
            act.pulga.conexion == Conexion.SIN_CONEXION ->
                "No hay conexión. Pulga lo intenta de nuevo cuando vuelvas a abrirla."
            else -> "Toma unos segundos."
        }, color = GRIS)), arriba = 8)
    if (!fuera) poner(act.boton("Intentar de nuevo") { act.telefono.sincronizar() }, arriba = 24)
    poner(act.secundario("Quitar de este teléfono") { act.pulga.olvidar(h) }, arriba = 12)
    espacio()
}

/** Para quien recibió el enlace pero no lo pudo abrir directo. */
fun meInvitaron(act: MainActivity) {
    var enlace = ""
    Editor(act, "Me invitaron", "Entrar", { Invitacion.leer(enlace) != null }, {
        Invitacion.leer(enlace)?.let(act::entrar)
    }).apply {
        campo(
            "Pega aquí el enlace", "", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI,
            varias = true) { enlace = it }
        pie("Si te mostraron un código QR, apúntale con la cámara del teléfono y toca el enlace que aparece. Si te mandaron un enlace, tócalo o pégalo aquí.")
        mostrar()
    }
}

private const val NOMBRES = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_WORDS

fun crearMascota(act: MainActivity) {
    val p = act.pulga
    var mascota = ""
    var yo = p.yo?.nombre ?: ""
    var especie = "Perro"
    var nacimiento: String? = null
    var ejemplo = true
    var compartir = true
    Editor(act, "Tu mascota", "Listo", { mascota.isNotBlank() && yo.isNotBlank() }, {
        p.crearHogar(
            datos("nombre" to mascota.trim(), "especie" to especie, "nacimiento" to nacimiento), yo.trim(),
            compartir)
        if (ejemplo) {
            for ((clase, titulo, hora) in listOf(
                Triple(Clase.COMIDA, "Desayuno", "08:00"), Triple(Clase.PASEO, "Paseo de la mañana", "08:30"),
                Triple(Clase.COMIDA, "Cena", "19:00"), Triple(Clase.PASEO, "Paseo de la tarde", "19:30"))) {
                if (clase == Clase.PASEO && especie != "Perro") continue
                p.guardar(
                    Tipo.RUTINA,
                    datos(
                        "clase" to clase.clave, "titulo" to titulo, "hora" to hora,
                        "dias" to JSONArray((1..7).toList()), "desde" to primerDia(hora, p.ahora())))
            }
        }
        act.ir(0)
        act.pedirAvisos()
    }).apply {
        campo("¿Cómo se llama?", "", NOMBRES) { mascota = it }
        elegir("Especie", listOf("Perro", "Gato", "Otro").map { it to it }, especie) { especie = it }
        fecha("Nacimiento", null, hastaHoy = true) { nacimiento = it }
        campo("Tu nombre", yo, NOMBRES) { yo = it }
        pie("Para que se sepa quién hizo cada cosa.")
        interruptor("Partir con una rutina de ejemplo", true) { ejemplo = it }
        pie("Dos comidas al día y, si es perro, dos paseos. Después cambias las horas.")
        interruptor(COMPARTIR, true) { compartir = it }
        pie("$EXPLICACION_FICHA Lo cambias cuando quieras en Manada.")
        pie("Al tocar «Listo» aceptas los términos y la política de privacidad.")
        cuerpo.legales(act)
        mostrar()
    }
}

private const val COMPARTIR = "Compartir su ficha sin nombres"
private const val EXPLICACION_FICHA =
    "Urcalab recibe su especie, raza, sexo, mes de nacimiento, esterilización, peso, vacunas, tratamientos y condiciones, para estudios y servicios para mascotas. Nunca nombres, teléfonos, chip, notas ni fotos."

private fun LinearLayout.legales(act: MainActivity) {
    for ((nombre, ruta) in listOf("Política de privacidad" to "privacidad", "Términos" to "terminos")) {
        val url = "https://pulga.urcalab.com/$ruta"
        poner(act.enlace(nombre) {
            act.abrir(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(url)), "Está en $url")
        }, JUSTO)
    }
}

// Manada

fun LinearLayout.manada(act: MainActivity, h: Hogar) {
    val p = act.pulga
    val edita = p.soyDueno
    poner(act.titulo("Manada", 32f))
    val portada = retrato(h.fotoManada)
    val cambiar = { act.elegirFoto(1280, Marco.MANADA, h.fotoManada) { p.ponerFotoManada(it) } }
    if (portada != null) poner(act.fotoAncha(portada).apply {
        contentDescription = if (edita) "Cambiar la foto de la manada" else "Foto de la manada"
        if (edita) setOnClickListener { cambiar() }
    }, alto = (act.anchoUtil / PROPORCION_MANADA).toInt(), arriba = 12)
    else if (edita) poner(
        act.secundario(act.conIcono(Icono.CAMARA, "Agregar una foto de la manada"), cambiar), arriba = 12)
    seccion("Quiénes cuidan a ${h.mascota?.nombre}", "Agregar".takeIf { edita }) { editarPersona(act, null) }
    val cuenta = h.reparto(p.ahora())
    for (persona in h.personas) {
        val soyYo = persona.id == p.yo?.id
        val r = cuenta[persona.id]
        val resumen = listOfNotNull(
            persona.rol.nombre, r?.comidas?.takeIf { it > 0 }?.let { contar(it, "comida", "comidas") },
            r?.paseos?.takeIf { it > 0 }?.let { contar(it, "paseo", "paseos") },
            r?.caminado?.takeIf { it >= MINUTO }?.let { "${duracionTexto(it)} caminando" })
        renglon(
            if (soyYo) "${persona.nombre} (tú)" else persona.nombre, resumen.joinToString(" · "),
            act.avatar(persona), tocar = if (edita) ({ editarPersona(act, persona) }) else null
        ) {
            // Los dueños también la cambian al editar a la persona; los demás, solo aquí.
            val falta = h.cara(persona) == null
            if (soyYo && (falta || !edita)) poner(act.enlace(if (falta) "Poner foto" else "Cambiar foto") {
                act.elegirFoto(Persona.LADO_CARA, Marco.REDONDO, h.cara(persona)) { p.ponerFoto(it, persona) }
            })
            if (edita && !soyYo && !h.estaDentro(persona)) poner(act.enlace("Invitar") { invitar(act, persona) })
        }
        linea()
    }
    if (cuenta.isNotEmpty()) poner(act.texto("Comidas y paseos de los últimos 7 días.", 14f, GRIS), arriba = 12)
    if (h.enlace?.creada == true) {
        val (icono, texto) = when (p.conexion) {
            Conexion.AL_DIA ->
                if (h.pendientes.isEmpty()) Icono.AL_DIA to "Todos al día" else Icono.SINCRONIZAR to "Sincronizando"
            Conexion.SIN_CONEXION -> Icono.SIN_SENAL to "Sin conexión. Lo que marques se manda solo cuando vuelva."
            Conexion.LLENO -> Icono.ALERTA to "No queda espacio para sincronizar. Borra fotos antiguas de la ficha."
        }
        poner(act.texto(act.conIcono(icono, texto), 14f, if (p.conexion == Conexion.LLENO) ROJO else GRIS), arriba = 8)
        if (p.fotosLlenas) poner(act.texto(act.conIcono(
            Icono.ALERTA,
            "No caben más fotos de paseos. Las nuevas quedan solo en este teléfono hasta que borren algunas antiguas."),
            14f, ROJO), arriba = 8)
        if (p.videosLlenos) poner(act.texto(act.conIcono(
            Icono.ALERTA,
            "No caben más videos. Los nuevos quedan solo en este teléfono hasta que borren algunos antiguos."),
            14f, ROJO), arriba = 8)
    }

    seccion("Mascotas en este teléfono")
    for (otro in p.hogares) {
        val activa = otro === h
        renglon(
            otro.mascota?.nombre ?: "Mascota", if (activa) "La que estás viendo" else "Toca para verla",
            act.foto(otro.mascota?.foto, 40), tocar = if (activa) null else ({ p.activar(otro) })
        ) {
            poner(act.botonIcono(Icono.BORRAR, "Quitar de este teléfono", GRIS) {
                val acompanada = otro.personas.size > 1 && otro.enlace?.creada == true
                act.preguntar(
                    "¿Quitar a ${otro.mascota?.nombre ?: "esta mascota"} de este teléfono?",
                    if (acompanada)
                        "Se borran sus datos de este teléfono. Los conservan quienes ya entraron a la manada; si nadie más ha entrado, se pierden. Para volver necesitas otra invitación."
                    else "Se borran sus datos y no se pueden recuperar: nadie más los tiene.",
                    "Quitar") { p.olvidar(otro) }
            })
        }
        linea()
    }
    poner(act.enlace(act.conIcono(Icono.AGREGAR, "Agregar otra mascota")) { crearMascota(act) }, JUSTO, arriba = 8)
    poner(act.enlace(act.conIcono(Icono.INVITAR, "Entrar a otra manada")) { meInvitaron(act) }, JUSTO)

    seccion("Privacidad")
    if (edita) {
        poner(android.widget.Switch(act).apply {
            text = COMPARTIR
            textSize = 17f
            minHeight = act.dp(52)
            isChecked = h.secretoFicha != null
            setOnCheckedChangeListener { _, si -> p.compartirFicha(si) }
        })
        poner(act.texto("$EXPLICACION_FICHA Si lo apagas, se borra.", 14f, GRIS), arriba = 6)
    }
    legales(act)
}

/** El QR para quien está al lado y el enlace para quien está lejos. */
private fun invitar(act: MainActivity, persona: Persona) {
    val hoja = Hoja(act, "Invitar a ${persona.nombre}", "Listo")
    fun centrado(t: String, sp: Float = 16f, color: Int = TINTA) =
        act.texto(t, sp, color).apply { gravity = Gravity.CENTER }
    fun preparar() {
        hoja.cuerpo.removeAllViews()
        hoja.cuerpo.gravity = Gravity.CENTER_HORIZONTAL
        hoja.cuerpo.poner(centrado("Preparando la invitación", color = GRIS), arriba = 80)
        act.telefono.pedir({ act.pulga.invitar(persona) }) { i, problema ->
            hoja.cuerpo.removeAllViews()
            if (i == null) {
                hoja.cuerpo.poner(centrado(problema?.message ?: SIN_CONEXION), arriba = 40)
                hoja.cuerpo.poner(act.boton("Intentar de nuevo") { preparar() }, JUSTO, arriba = 16)
                return@pedir
            }
            hoja.cuerpo.poner(ImageView(act).apply {
                setImageDrawable(android.graphics.drawable.BitmapDrawable(act.resources, qr(i.url)).apply {
                    setFilterBitmap(false)
                })
                contentDescription = "Código QR de la invitación"
            }, 280, 280, arriba = 8)
            hoja.cuerpo.poner(
                centrado("Que ${persona.nombre} le apunte con la cámara de su teléfono y toque el aviso que aparece, o mándale el enlace."), arriba = 8)
            hoja.cuerpo.poner(act.boton(act.conIcono(Icono.COMPARTIR, "Mandar enlace")) {
                act.startActivity(android.content.Intent.createChooser(
                    android.content.Intent(android.content.Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(android.content.Intent.EXTRA_TEXT, i.url), null))
            }, arriba = 20)
            hoja.cuerpo.poner(centrado(
                "Sirve una sola vez y vence en siete días. No lo publiques: quien lo abra primero entra como ${persona.nombre}.",
                14f, GRIS), arriba = 16)
        }
    }
    hoja.abrir()
    preparar()
}

private fun editarPersona(act: MainActivity, persona: Persona?) {
    val p = act.pulga
    val soyYo = persona != null && persona.id == p.yo?.id
    var nombre = persona?.nombre ?: ""
    var telefono = persona?.telefono ?: ""
    var rol = persona?.rol ?: Rol.CUIDADOR
    val color = persona?.color ?: p.hogar?.personas?.size ?: 0
    val antes = persona?.let { p.hogar?.cara(it) }
    var foto = antes
    Editor(act, persona?.nombre ?: "Nueva persona", listo = { nombre.isNotBlank() }, guardar = {
        val d = datos("nombre" to nombre.trim(), "telefono" to telefono.oNada())
        if (rol != persona?.rol) d.put("rol", rol.clave)
        if (persona == null) d.put("color", color)
        val r = p.guardar(Tipo.PERSONA, d, persona?.id)
        if (r != null && foto != antes) p.ponerFoto(foto, Persona(r))
    }).apply {
        foto(Persona.LADO_CARA, foto, "Agregar foto", { act.cara(it, nombre, color, 104) }) { foto = it }
        campo("Nombre", nombre, NOMBRES) { nombre = it }
        campo("Teléfono", telefono, InputType.TYPE_CLASS_PHONE) { telefono = it }
        pie("El teléfono es para que quien cuide pueda llamarle desde la pantalla de emergencia.")
        if (soyYo) {
            pie("Tu rol lo puede cambiar otro dueño.")
        } else {
            var explicacion: android.widget.TextView? = null
            elegir("Rol", Rol.entries.map { it.nombre to it }, rol) {
                rol = it
                explicacion?.text = it.explicacion
            }
            explicacion = pie(rol.explicacion)
        }
        if (persona == null) {
            pie("Después de guardar, toca «Invitar» para que entre desde su teléfono.")
        } else if (!soyYo) {
            if (p.hogar?.estaDentro(persona) == true) {
                cuerpo.poner(act.enlace("Invitar de nuevo") { invitar(act, persona) }, JUSTO, arriba = 24)
                pie("Ya está en la manada. Si cambió de teléfono, al entrar con el nuevo se desconecta el anterior.")
            }
            borrado(
                "Sacar de la manada", "¿Sacar a ${persona.nombre}?",
                "Sus turnos quedan libres y deja de recibir cambios. Lo que marcó sigue en el historial."
            ) { p.borrar(persona.id) }
        }
        mostrar()
    }
}
