package cl.urcalab.pulga

import android.os.SystemClock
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

fun LinearLayout.hoy(act: MainActivity, h: Hogar) {
    val p = act.pulga
    val ahora = p.ahora()
    val dia = ahora.dia().minusDays(act.atras.toLong())
    poner(act.fila { espacio(); poner(act.botonEmergencia()) })
    cabecera(act, h, ahora)

    val paseo = p.paseo
    if (paseo != null) {
        panel {
            poner(act.fila {
                poner(act.columna {
                    poner(act.texto("De paseo", color = GRIS))
                    poner(Chronometer(act).apply {
                        // Cuenta desde el inicio aunque la app se haya cerrado.
                        base = SystemClock.elapsedRealtime() - (ahora - paseo.inicio)
                        textSize = 32f
                        typeface = GRUESA
                        setTextColor(TINTA)
                        start()
                    })
                }, 0, peso = 1f)
                val n = paseo.fotos.size
                if (n < FotoPaseo.MAXIMAS) poner(act.secundario(
                    act.conIcono(Icono.CAMARA, if (n == 0) "" else "$n").trim()) {
                    act.pedirFotos(camara = true, FotoPaseo.LADO) { p.agregarFotos(it) }
                }.apply {
                    contentDescription = if (n == 0) "Sacar foto" else "Sacar otra foto, van $n"
                    background = act.forma(0xFFFFFFFF.toInt(), 26)
                    minWidth = act.dp(52)
                    margen(14, 8)
                })
                poner(act.boton("Terminar") { terminarPaseo(act) }, antes = 8)
            })
        }
    } else {
        poner(act.fila {
            poner(act.boton(act.conIcono(Icono.HUELLA, "Salir a pasear")) { p.empezarPaseo() }.apply {
                isEnabled = p.ajustes.paseo == null
            }, 0, peso = 1f)
            poner(act.secundario("Anotar") { anotarExtra(act) }, antes = 10)
        }, arriba = 12)
    }

    poner(act.fila {
        poner(act.titulo(when (act.atras) { 0 -> "Hoy"; 1 -> "Ayer"; else -> fechaLarga(dia) }), 0, peso = 1f)
        poner(act.botonIcono(Icono.ATRAS, "Día anterior") { act.atras++; act.pintar() })
        poner(act.botonIcono(Icono.ADELANTE, "Día siguiente") { act.atras--; act.pintar() }.apply {
            isEnabled = act.atras > 0
            alpha = if (isEnabled) 1f else 0.3f
        })
    }, arriba = 20)

    val tareas = h.tareas(dia, ahora)
    if (h.rutinas.isEmpty()) {
        vacio(
            "Todavía no hay horarios. Agrega sus comidas y paseos para que Pulga te avise.",
            "Agregar un horario".takeIf { p.puedo(Tipo.RUTINA) }) { editarRutina(act, null) }
    } else if (tareas.isEmpty()) {
        vacio("Este día no hay nada en la rutina.")
    }
    for (t in tareas) tarea(act, h, t)
    for (e in h.extras(dia)) {
        renglon(e.titulo, h.detalle(e), act.icono(e.clase.icono), tocar = { verHecho(act, e) }) {
            poner(act.icono(Icono.ADELANTE, 24f, GRIS), 48)
        }
        linea()
    }
}

private fun LinearLayout.cabecera(act: MainActivity, h: Hogar, ahora: Long) {
    val t = h.proxima(ahora)
    poner(act.fila {
        gravity = Gravity.BOTTOM
        poner(act.columna {
            poner(act.titulo(h.mascota!!.nombre, 38f).apply {
                maxLines = 1
                setAutoSizeTextTypeUniformWithConfiguration(20, 38, 1, 2)
            }, alto = 52)
            edad(h.mascota?.nacimiento, ahora)?.let { poner(act.texto(it, color = GRIS)) }
            if (t != null) {
                val tarde = t.estado == EstadoTarea.ATRASADO
                poner(act.texto(
                    when {
                        tarde -> "Falta marcar"
                        t.cuando <= ahora -> "Ahora toca"
                        t.cuando.dia() == ahora.dia() -> "Lo próximo"
                        else -> "Mañana"
                    }, color = if (tarde) ROJO else GRIS), arriba = 28)
            }
            poner(act.titulo(t?.let { "${it.rutina.titulo}, ${it.rutina.hora}" } ?: "Todo al día", 20f),
                arriba = if (t == null) 28 else 0)
        }, 0, peso = 1f)
        if (!act.letraGrande) poner(act.dibujo(), 165, antes = 8)
    }, arriba = 4)
}

private fun LinearLayout.tarea(act: MainActivity, h: Hogar, t: Tarea) {
    val p = act.pulga
    val hecha = t.estado == EstadoTarea.HECHO
    val toca = t.responsable?.let { if (it.id == p.yo?.id) "te toca a ti" else "le toca a ${it.nombre}" }
    val detalle =
        if (hecha) t.hechos.joinToString("\n") { h.detalle(it) }
        else listOfNotNull(t.rutina.hora, "hoy ya pasó".takeIf { t.yaPaso }, toca, t.rutina.detalle).joinToString(" · ")
    renglon(t.rutina.titulo, detalle, act.icono(
        t.rutina.clase.icono, color = if (t.estado == EstadoTarea.ATRASADO) ROJO else TINTA),
        alerta = t.estado == EstadoTarea.ATRASADO
    ) {
        if (t.rutina.clase == Clase.PASEO && !hecha && act.atras == 0 && p.ajustes.paseo == null) {
            poner(act.botonIcono(Icono.EMPEZAR, "Empezar ${t.rutina.titulo}") { p.empezarPaseo(t.rutina) })
        }
        poner(act.fila {
            gravity = Gravity.CENTER
            contentDescription = if (hecha) "${t.rutina.titulo}, listo" else "Marcar ${t.rutina.titulo}"
            accessibilityDelegate = object : View.AccessibilityDelegate() {
                override fun onInitializeAccessibilityNodeInfo(
                    v: View, i: android.view.accessibility.AccessibilityNodeInfo,
                ) {
                    super.onInitializeAccessibilityNodeInfo(v, i)
                    i.className = Button::class.java.name
                }
            }
            poner((if (hecha) act.icono(Icono.LISTO, 20f) else View(act)).apply {
                background =
                    if (hecha) act.forma(NARANJO, 17) else act.forma(0xFFFFFFFF.toInt(), 17, GRIS)
            }, 34, 34)
            setOnClickListener {
                val ultimo = t.hechos.lastOrNull()
                if (ultimo != null) return@setOnClickListener verHecho(act, ultimo)
                it.performHapticFeedback(
                    if (android.os.Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM
                    else HapticFeedbackConstants.VIRTUAL_KEY)
                p.marcar(t)
            }
        }, 48, 48)
    }
    if (t.repetida) {
        val n = t.hechos.size
        poner(act.texto(act.conIcono(
            Icono.ALERTA,
            if (t.rutina.clase == Clase.MEDICAMENTO) "Se marcó $n veces: revisen que no haya sido doble dosis."
            else "Se marcó $n veces: puede que haya comido doble."), 15f, ROJO)).setPadding(0, 0, 0, act.dp(10))
    }
    linea()
}

private fun verHecho(act: MainActivity, e: Hecho) {
    val p = act.pulga
    if (e.clase == Clase.PASEO) return verPaseo(act, e)
    val puede = p.puedeDeshacer(e)
    val b = android.app.AlertDialog.Builder(act).setTitle(e.titulo).setMessage(
        (p.hogar?.detalle(e) ?: "") +
            if (puede) "" else "\n\nSolo un dueño puede desmarcar lo que anotó otra persona.")
        .setPositiveButton("Listo", null)
    if (puede) b.setNegativeButton("Desmarcar") { _, _ -> p.borrar(e.id) }
    b.show()
}

private fun verPaseo(act: MainActivity, e: Hecho) {
    val p = act.pulga
    Hoja(act, e.titulo, "Listo").apply {
        pintar = {
            cuerpo.removeAllViews()
            val h = p.hogar
            // Lo desmarcó otra persona mientras se miraba.
            if (h?.get(e.id) == null) dismiss()
            else {
                val fotos = h.fotosDe(e.id)
                // Quien ve el paseo puede sumar las suyas, aunque lo haya anotado otra persona.
                val agrega = p.yo?.rol != Rol.VETERINARIA
                cuerpo.poner(act.texto(h.detalle(e)), arriba = 12)
                if (agrega || fotos.isNotEmpty()) cuerpo.tiraFotos(
                    act, fotos.map { it.id }, if (agrega) { jpgs -> p.agregarFotos(jpgs, e) } else null,
                    { id -> fotos.any { it.id == id && p.puedeBorrar(it) } }, p::borrar)
                if (p.puedeDeshacer(e)) cuerpo.poner(act.secundario("Desmarcar") {
                    dismiss()
                    p.borrar(e.id)
                }, arriba = 24)
                else cuerpo.poner(act.texto(
                    "Solo un dueño puede desmarcar lo que anotó otra persona.", color = GRIS), arriba = 24)
            }
        }
        abrir()
    }
}

private fun anotarExtra(act: MainActivity) {
    var clase = Clase.COMIDA
    var nota = ""
    Editor(act, "Anotar algo", "Anotar", { true }, {
        val p = act.pulga
        val ahora = p.ahora()
        p.guardar(
            Tipo.HECHO,
            datos(
                "clase" to clase.clave, "titulo" to if (clase == Clase.OTRA) "Nota" else "${clase.nombre} extra",
                "fecha" to ahora.dia().toString(), "inicio" to ahora, "persona" to p.yo?.id,
                "nota" to nota.oNada()))
    }).apply {
        elegir("Qué fue", Clase.entries.map { it.nombre to it }, clase) { clase = it }
        campo("Nota", "", varias = true) { nota = it }
        pie("Por ejemplo: un premio, vomitó, jugó en la plaza.")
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
        grupo("Fotos")
        val fotos = cuerpo.poner(act.columna {})
        val p = act.pulga
        // Solo la tira se redibuja: lo escrito arriba queda igual.
        pintar = {
            fotos.removeAllViews()
            fotos.tiraFotos(act, p.paseo?.fotos.orEmpty(), { p.agregarFotos(it) }, { true }, p::quitarFotoDelPaseo)
        }
        borrado("Descartar, no salimos", "¿Descartar el paseo?", "No quedará anotado. Si sacaste fotos, se borran.") {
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
                    poner(act.texto(LETRAS[d - 1].toString(), 16f, letra = NEGRITA).apply {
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
