package cl.urcalab.pulga

import android.graphics.Color
import android.os.SystemClock
import android.text.InputFilter
import android.text.InputType
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.Button
import android.widget.Chronometer
import android.widget.LinearLayout
import org.json.JSONArray
import org.json.JSONObject

fun MainActivity.botonEmergencia() =
    boton(conIcono(Icono.EMERGENCIA, "Emergencia"), ROJO, 0xFFFFFFFF.toInt()) { emergencia(this) }.apply {
        textSize = 15f
        minHeight = dp(44)
        margen(16, 4)
    }

// Hoy

/** Lo que está siempre a la vista: quién es, cuánto falta y, si salieron, el paseo. */
fun LinearLayout.arriba(act: MainActivity, h: Hogar) {
    val p = act.pulga
    val ahora = p.ahora()
    cabecera(act, h, pendientes(p, h, ahora))
    val paseo = p.paseo ?: return
    panel {
        val reloj = act.columna {
            poner(act.texto(h[paseo.rutina]?.texto("titulo") ?: "De paseo", color = GRIS))
            poner(Chronometer(act).apply {
                // Cuenta desde el inicio aunque la app se haya cerrado.
                base = SystemClock.elapsedRealtime() - (ahora - paseo.inicio)
                textSize = 32f
                typeface = GRUESA
                setTextColor(TINTA)
                start()
            })
        }
        val botones = act.fila {
            val n = paseo.fotos.size
            if (n < FotoHecho.MAXIMAS) poner(act.secundario(
                act.conIcono(Icono.CAMARA, if (n == 0) "" else "$n").trim()) {
                act.sumarFotos(FotoHecho.MAXIMAS - n) { p.agregarFotos(it) }
            }.apply {
                contentDescription = if (n == 0) "Agregar foto o video" else "Agregar otra foto o video, van $n"
                background = act.forma(0xFFFFFFFF.toInt(), 26)
                minWidth = act.dp(52)
                margen(14, 8)
            })
            poner(act.boton("Terminar") { terminarPaseo(act) }, antes = 8)
        }
        if (act.letraGrande) {
            poner(reloj)
            poner(botones, arriba = 8)
        } else poner(act.fila {
            poner(reloj, 0, peso = 1f)
            poner(botones)
        })
    }
}

private fun pendientes(p: Pulga, h: Hogar, ahora: Long) =
    h.tareas(ahora.dia(), ahora).filter { it.estado != EstadoTarea.HECHO && it.rutina.id != p.paseo?.rutina }

private fun LinearLayout.cabecera(act: MainActivity, h: Hogar, pendientes: List<Tarea>) {
    val m = h.mascota!!
    val atrasadas = pendientes.count { it.estado == EstadoTarea.ATRASADO }
    val faltan = pendientes.count { it.falta }
    val quien = act.fila {
        val edita = act.pulga.puedo(Tipo.MASCOTA)
        poner(act.conInsignia(act.foto(m.foto, 52), 52, Icono.CAMARA.takeIf { edita && m.foto == null }).apply {
            if (!edita) return@apply
            contentDescription = if (m.foto == null) "Poner foto de ${m.nombre}" else "Cambiar foto de ${m.nombre}"
            comoBoton(null)
            setOnClickListener {
                act.elegirFoto(Persona.LADO_CARA, Marco.REDONDO, m.foto) { act.pulga.guardar(Tipo.MASCOTA, datos("foto" to it), m.id) }
            }
        }, 57, 55)
        poner(act.columna {
            poner(act.titulo(m.nombre, 22f).apply {
                maxLines = 1
                ellipsize = android.text.TextUtils.TruncateAt.END
            })
            poner(act.texto(
                when {
                    atrasadas > 0 -> contar(atrasadas, "atrasada", "atrasadas")
                    faltan > 0 -> "${if (faltan == 1) "Queda" else "Quedan"} $faltan por hoy"
                    else -> "Todo al día"
                }, 15f, if (atrasadas > 0) ROJO else GRIS))
        }, 0, peso = 1f, antes = 8)
    }
    if (act.letraGrande) {
        poner(quien)
        poner(act.botonEmergencia(), JUSTO, arriba = 8)
    } else poner(act.fila {
        poner(quien, 0, peso = 1f)
        poner(act.botonEmergencia(), antes = 8)
    })
}

fun LinearLayout.hoy(act: MainActivity, h: Hogar) {
    val p = act.pulga
    val ahora = p.ahora()
    val hoy = ahora.dia()
    // Con la letra muy grande se comería la pantalla: ahí se va con el resto.
    if (act.letraGrande) arriba(act, h)

    if (p.paseo == null) {
        val salir = act.boton(act.conIcono(Icono.HUELLA, "Salir a pasear")) { p.empezarPaseo() }
            .apply { isEnabled = p.ajustes.paseo == null }
        val anotar = act.secundario("Anotar") { anotarExtra(act) }
        if (act.letraGrande) {
            poner(salir, arriba = 12)
            poner(anotar, JUSTO, arriba = 8)
        } else poner(act.fila {
            poner(salir, 0, peso = 1f)
            poner(anotar, antes = 10)
        }, arriba = 4)
    }

    val pendientes = pendientes(p, h, ahora)
    if (h.rutinas.isEmpty()) {
        vacio(
            "Todavía no hay horarios. Agrega sus comidas y paseos para que Pulga te avise.",
            "Agregar un horario".takeIf { p.puedo(Tipo.RUTINA) }) { editarRutina(act, null) }
    } else if (pendientes.isNotEmpty()) {
        poner(act.titulo("Por hacer", 20f), arriba = 20)
        for (t in pendientes) pendiente(act, t)
    } else if (p.paseo == null) {
        val manana = h.proxima(ahora)?.let { " Mañana: ${it.rutina.titulo}, ${it.rutina.hora}." }
        val hubo = h.tareas(hoy, ahora).isNotEmpty()
        poner(act.texto(
            (if (hubo) "Listo por hoy." else "Hoy no hay nada en la rutina.") + manana.orEmpty(), color = GRIS),
            arriba = 16)
    }
    val fuera = h.quitadas(hoy)
    // Para devolverla si fue sin querer.
    if (fuera.isNotEmpty()) resumen(
        act, "${if (fuera.size == 1) "No va" else "No van"}: ${fuera.joinToString { it.titulo }}",
        "Devolver".takeIf { p.puedo(Tipo.QUITADA) }, fuera, { "${it.titulo}, ${it.hora}" }) { p.devolver(it, hoy) }

    val feed = h.feed(ahora, act.dias)
    act.hayMas = feed.hayMas
    for (d in feed.dias) {
        poner(act.titulo(when (d.dia) { hoy -> "Hoy"; hoy.minusDays(1) -> "Ayer"; else -> fechaLarga(d.dia) }, 20f),
            arriba = 24)
        for (x in d.publicaciones) publicacion(act, h, x)
        if (d.sinMarcar.isNotEmpty()) resumen(
            act, "Sin marcar: ${d.sinMarcar.joinToString { it.rutina.titulo }}", "Marcar", d.sinMarcar,
            { "${it.rutina.titulo}, ${it.rutina.hora}" }) { editarHecho(act, null, it) }
    }
}

/** Varias cosas en una línea, con un solo botón. Si es más de una, pregunta cuál. */
private fun <T> LinearLayout.resumen(
    act: MainActivity, texto: String, accion: String?, cosas: List<T>, nombre: (T) -> String, hacer: (T) -> Unit,
) = poner(act.fila {
    poner(act.texto(texto, 15f, GRIS), 0, peso = 1f)
    if (accion != null) poner(act.enlace(accion) {
        if (cosas.size == 1) hacer(cosas[0])
        else android.app.AlertDialog.Builder(act).setTitle(accion)
            .setItems(cosas.map(nombre).toTypedArray()) { _, i -> hacer(cosas[i]) }.show()
    })
    minimumHeight = act.dp(56)
})

/** Una fila que se puede deslizar, si hay algo que hacer con ella. */
private fun LinearLayout.deslizable(
    act: MainActivity, otra: Pair<String, () -> Unit>?, vuelve: Boolean, armar: LinearLayout.() -> Unit,
) {
    val caja = act.columna(armar)
    poner(if (otra == null) caja else Deslizable(act, caja, otra.first, vuelve, otra.second))
    linea()
}

private fun LinearLayout.pendiente(act: MainActivity, t: Tarea) {
    val p = act.pulga
    val titulo = t.rutina.titulo
    val tarde = t.estado == EstadoTarea.ATRASADO
    val toca = t.responsable?.let { if (it.id == p.yo?.id) "te toca a ti" else "le toca a ${it.nombre}" }
    // Un paseo no se marca de un toque: se sale. El que ya se dio se anota tocando la fila.
    val sale = t.rutina.clase == Clase.PASEO
    val otra = if (p.puedo(Tipo.QUITADA)) "Quitar" to { p.quitar(t) } else null
    deslizable(act, otra, vuelve = false) {
        renglon(
            titulo, listOfNotNull(t.rutina.hora, "hoy ya pasó".takeIf { t.yaPaso }, toca, t.rutina.detalle)
                .joinToString(" · "),
            act.icono(t.rutina.clase.icono, color = if (tarde) ROJO else TINTA), alerta = tarde,
            tocar = { editarHecho(act, null, t) }
        ) {
            poner(act.fila {
                gravity = Gravity.CENTER
                contentDescription = if (sale) "Empezar $titulo" else "Marcar $titulo"
                comoBoton(null)
                poner((if (sale) act.icono(Icono.EMPEZAR, 22f, NARANJO) else View(act)).apply {
                    background = act.forma(0xFFFFFFFF.toInt(), 17, if (sale) NARANJO else GRIS)
                }, 34, 34)
                setOnClickListener {
                    if (sale && p.ajustes.paseo != null) return@setOnClickListener editarHecho(act, null, t)
                    it.performHapticFeedback(
                        if (android.os.Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM
                        else HapticFeedbackConstants.VIRTUAL_KEY)
                    if (sale) p.empezarPaseo(t.rutina) else p.marcar(t)
                }
            }, 48, 48)
        }.getChildAt(0).comoBoton(otra)
    }
}

/** Algo que se hizo: quién, qué, su nota y sus fotos. */
private fun LinearLayout.publicacion(act: MainActivity, h: Hogar, x: Publicacion) {
    val e = x.hecho
    val verbo = if (e.rutina == null) "Borrar" else "Desmarcar"
    val otra = if (!act.pulga.puedeDeshacer(e)) null else verbo to {
        act.preguntar(
            "¿$verbo «${e.titulo}»?",
            if (x.fotos.isNotEmpty()) "También se borran sus fotos y videos."
            else if (e.rutina == null) "No se puede recuperar." else "Queda otra vez como pendiente.",
            verbo) { act.pulga.borrar(e.id) }
    }
    deslizable(act, otra, vuelve = true) {
        renglon(
            e.titulo, h.detalle(e, conNota = false),
            act.conInsignia(act.avatar(h.persona(e.persona), 44), 44, e.clase.icono),
            tocar = { abrirHecho(act, e) }
        ).getChildAt(0).comoBoton(otra)
        e.nota?.let { n ->
            poner(act.texto(n)).apply {
                setPadding(0, 0, 0, act.dp(12))
                setOnClickListener { abrirHecho(act, e) }
            }
        }
        if (x.fotos.isNotEmpty()) muestraFotos(act, x.fotos)
        if (x.veces > 1) poner(act.texto(act.conIcono(
            Icono.ALERTA,
            if (e.clase == Clase.MEDICAMENTO) "Se marcó ${x.veces} veces: revisen que no haya sido doble dosis."
            else "Se marcó ${x.veces} veces: puede que haya comido doble."), 15f, ROJO))
            .setPadding(0, 0, 0, act.dp(12))
    }
}

private fun abrirHecho(act: MainActivity, e: Hecho) =
    if (act.pulga.puedeDeshacer(e)) editarHecho(act, e, null) else verHecho(act, e)

/** Lo que anotó otra persona, para quien no puede cambiarlo. */
private fun verHecho(act: MainActivity, e: Hecho) {
    Hoja(act, e.titulo, "Listo").apply {
        cuerpo.poner(act.texto(act.pulga.hogar!!.detalle(e)), arriba = 12)
        cuerpo.poner(act.texto("Solo un dueño puede cambiar lo que anotó otra persona.", 14f, GRIS), arriba = 6)
        fotosDe(e)
        abrir()
    }
}

/** Las fotos de algo ya marcado. Se guardan al tiro, sin esperar el botón. */
private fun Hoja.fotosDe(e: Hecho) {
    val p = act.pulga
    val tira = cuerpo.poner(act.columna {}, arriba = 12)
    // Solo la tira se redibuja: lo escrito arriba queda igual.
    pintar = {
        tira.removeAllViews()
        val h = p.hogar
        // Lo desmarcó otra persona mientras se miraba.
        if (h?.get(e.id) == null) dismiss()
        else {
            val fotos = h.fotosDe(e.id)
            // Quien la cuida puede sumar las suyas, aunque lo haya anotado otra persona.
            val agrega = p.yo?.rol != Rol.VETERINARIA
            if (agrega || fotos.isNotEmpty()) tira.tiraFotos(
                act, fotos.map { it.id }, if (agrega) { nuevas -> p.agregarFotos(nuevas, e) } else null,
                { id -> fotos.any { it.id == id && p.puedeBorrar(it) } }, p::borrar, e.id)
        }
    }
}

/** Con qué se marcó algo, para corregirlo. Si la tarea sigue sin marcar, para marcarla con sus datos. */
private fun editarHecho(act: MainActivity, e: Hecho?, t: Tarea?) {
    val p = act.pulga
    val titulo = e?.titulo ?: t!!.rutina.titulo
    val antes = if (e != null) Detalles(e) else p.detalles(t!!)
    var d = antes
    val nuevas = ArrayList<Captura>()
    Editor(act, titulo, if (e == null) "Marcar" else "Guardar", { e == null || d != antes }, {
        if (e != null) p.corregir(e, d) else p.marcar(t!!, d, nuevas)
    }).apply {
        val soloPaseo = ArrayList<(Boolean) -> Unit>()
        // El tipo de una tarea lo da su horario.
        if (e != null && e.rutina == null) elegir("Qué fue", Clase.entries.map { it.nombre to it }, d.clase) { c ->
            d = d.copy(clase = c)
            soloPaseo.forEach { it(c == Clase.PASEO) }
        }
        hora("Hora", d.inicio.hora()) { d = d.conHora(it) }
        // A quien cuida no se le aceptan cambios en lo que hicieron los demás.
        if (p.puedo(Tipo.HECHO)) {
            val personas = p.hogar?.personas.orEmpty()
                .filter { it.rol != Rol.VETERINARIA || it.id == d.persona }.map { it.nombre to it.id as String? }
            elegir(
                "Quién", if (personas.any { it.second == d.persona }) personas else personas + ("Alguien" to d.persona),
                d.persona) { d = d.copy(persona = it) }
        }
        soloPaseo += juntos {
            interruptor("Hizo pipí", d.pipi) { d = d.copy(pipi = it) }
            interruptor("Hizo popó", d.popo) { d = d.copy(popo = it) }
            campo("Minutos", d.minutos?.toString(), InputType.TYPE_CLASS_NUMBER) { d = d.conMinutos(it.toIntOrNull()) }
                .apply {
                    hint = "Sin anotar"
                    filters = arrayOf(InputFilter.LengthFilter(3))
                }
        }
        soloPaseo.forEach { it(d.clase == Clase.PASEO) }
        campo("Nota", d.nota, varias = true) { d = d.copy(nota = it) }
        grupo("Fotos y videos")
        if (e != null) {
            fotosDe(e)
            val verbo = if (e.rutina == null) "Borrar" else "Desmarcar"
            borrado(verbo, "¿$verbo «$titulo»?", {
                if (p.hogar?.fotosDe(e.id).orEmpty().isNotEmpty()) "También se borran sus fotos y videos."
                else if (e.rutina == null) "No se puede recuperar." else "Queda otra vez como pendiente."
            }) { p.borrar(e.id) }
        } else fotosPorGuardar(nuevas)
        mostrar()
    }
}

private fun Editor.fotosPorGuardar(fotos: MutableList<Captura>) {
    val tira = cuerpo.poner(act.columna {})
    fun dibujar() {
        tira.removeAllViews()
        tira.fotosNuevas(act, fotos) { cambio(); dibujar() }
    }
    dibujar()
}

private fun anotarExtra(act: MainActivity) {
    var clase = Clase.COMIDA
    var nota = ""
    val fotos = ArrayList<Captura>()
    Editor(act, "Anotar algo", "Anotar", { true }, { act.pulga.anotar(clase, nota.oNada(), fotos) }).apply {
        elegir("Qué fue", Clase.entries.map { it.nombre to it }, clase) { clase = it }
        campo("Nota", "", varias = true) { nota = it }
        pie("Por ejemplo: un premio, vomitó, jugó en la plaza.")
        grupo("Fotos y videos")
        fotosPorGuardar(fotos)
        mostrar()
    }
}

private fun terminarPaseo(act: MainActivity) {
    var pipi = false
    var popo = false
    var nota = ""
    Editor(act, "¿Cómo les fue?", listo = { true }, guardar = {
        act.pulga.terminarPaseo(pipi, popo, nota.oNada())
    }).apply {
        interruptor("Hizo pipí", false) { pipi = it }
        interruptor("Hizo popó", false) { popo = it }
        campo("Nota", "", varias = true) { nota = it }
        grupo("Fotos y videos")
        val fotos = cuerpo.poner(act.columna {})
        val p = act.pulga
        // Solo la tira se redibuja: lo escrito arriba queda igual.
        pintar = {
            fotos.removeAllViews()
            fotos.tiraFotos(act, p.paseo?.fotos.orEmpty(), { p.agregarFotos(it) }, { true }, p::quitarFotoDelPaseo)
        }
        borrado("Descartar, no salimos", "¿Descartar el paseo?", "No quedará anotado y se borran sus fotos y videos.") {
            p.descartarPaseo()
        }
        mostrar()
    }
}

// Rutina

private const val LETRAS = "LMMJVSD"

fun LinearLayout.rutina(act: MainActivity, h: Hogar) {
    val edita = act.pulga.puedo(Tipo.RUTINA)
    poner(act.fila {
        poner(act.titulo("Rutina", 32f), 0, peso = 1f)
        if (edita) poner(act.botonIcono(Icono.AGREGAR, "Agregar horario") { editarRutina(act, null) })
    })
    val apagados = !act.telefono.avisosPermitidos()
    if (act.pulga.yo?.rol != Rol.VETERINARIA && (apagados || !act.telefono.horaJusta())) panel {
        poner(act.texto(if (apagados) "Los avisos están apagados" else "Los avisos pueden atrasarse", 17f, letra = NEGRITA))
        poner(act.texto(
            if (apagados) "Este teléfono no va a sonar cuando toque comer, pasear o ir al veterinario."
            else "Para que suenen a la hora justa, permite a Pulga usar alarmas.", color = GRIS), arriba = 4)
        poner(act.boton(if (apagados) "Activar avisos" else "Permitir alarmas") { act.pedirAvisos() }, JUSTO, arriba = 12)
    }
    if (h.rutinas.isEmpty()) {
        vacio("Agrega comidas, paseos o remedios con su hora. Puedes repartir los días entre las personas de la casa.")
    }
    for (r in h.rutinas) {
        poner(act.columna {
            renglon(r.titulo, r.detalle, act.icono(r.clase.icono)) { poner(act.titulo(r.hora)) }
            poner(act.fila {
                for (d in 1..7) {
                    val corre = d in r.dias
                    val persona = h.persona(r.turno(d))
                    poner(act.columna {
                        gravity = Gravity.CENTER_HORIZONTAL
                        poner(act.texto(LETRAS[d - 1].toString(), 13f, GRIS).apply { gravity = Gravity.CENTER })
                        if (corre) addView(act.avatar(persona, 34))
                        else poner(act.texto("–", color = GRIS).apply { gravity = Gravity.CENTER }, 34, 34)
                        contentDescription =
                            "${nombreDia(d)}: ${if (corre) persona?.nombre ?: "cualquiera" else "no"}"
                    }, 0, peso = 1f)
                }
            }).setPadding(0, 0, 0, act.dp(14))
            if (edita) tocable { editarRutina(act, r) }
        })
        linea()
    }
}

fun editarRutina(act: MainActivity, r: Rutina?) {
    val p = act.pulga
    var clase = r?.clase ?: Clase.COMIDA
    var titulo = r?.titulo ?: ""
    var detalle = r?.detalle ?: ""
    var hora = r?.hora ?: "08:00"
    val dias = (r?.dias ?: (1..7).toSet()).toSortedSet()
    val turnos = HashMap<Int, String?>()
    for (d in 1..7) turnos[d] = r?.turno(d)
    Editor(act, if (r == null) "Nuevo horario" else "Editar horario", listo = { dias.isNotEmpty() }, guardar = {
        val d = datos(
            "clase" to clase.clave, "titulo" to (titulo.oNada() ?: clase.nombre), "detalle" to detalle.oNada(),
            "hora" to hora, "dias" to JSONArray(dias.toList()),
            "turnos" to JSONObject().also { j -> dias.forEach { n -> j.put("$n", turnos[n]) } })
        if (r?.hora != hora || r.dias != dias) d.put("desde", primerDia(hora, p.ahora()))
        p.guardar(Tipo.RUTINA, d, r?.id)
    }).apply {
        elegir("Tipo", Clase.entries.map { it.nombre to it }, clase) { clase = it }
        campo("Nombre, por ejemplo Desayuno", titulo) { titulo = it }
        hora("Hora", hora) { hora = it }
        campo("Detalle", detalle, varias = true) { detalle = it }
        pie("Lo que tiene que saber quien lo haga: ración, dosis, por dónde pasear.")
        grupo("Días")
        val caja = cuerpo.poner(act.columna {})
        val personas = p.hogar?.personas.orEmpty()
        fun pintarDias() {
            caja.removeAllViews()
            caja.poner(act.fila {
                for (d in 1..7) poner(act.fila {
                    gravity = Gravity.CENTER
                    poner(act.texto(LETRAS[d - 1].toString(), 16f, if (d in dias) Color.WHITE else TINTA, NEGRITA).apply {
                        gravity = Gravity.CENTER
                        background = act.forma(if (d in dias) NARANJO else SUAVE, 20)
                    }, 40, 40)
                    contentDescription = nombreDia(d)
                    isSelected = d in dias
                    setOnClickListener {
                        if (!dias.remove(d)) dias += d
                        cambio()
                        pintarDias()
                    }
                }, 0, 48, 1f)
            })
            if (personas.size < 2) return
            caja.poner(act.texto("Turnos", 15f, GRIS, NEGRITA), arriba = 20)
            for (d in dias) {
                elegir(
                    nombreDia(d), listOf("Cualquiera" to null) + personas.map { it.nombre to it.id }, turnos[d],
                    caja) { turnos[d] = it }
            }
            caja.poner(act.texto(
                "El aviso suena solo en el teléfono de esa persona; sin turno, suena en todos.", 14f, GRIS), arriba = 6)
        }
        pintarDias()
        if (r != null) borrado(
            "Eliminar horario", "¿Eliminar ${r.titulo}?",
            "Se dejará de avisar. Lo que ya se marcó queda en el historial.") { p.borrar(r.id) }
        mostrar()
    }
}
