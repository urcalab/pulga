package cl.urcalab.pulga

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.net.Uri
import android.text.InputType
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import java.time.temporal.ChronoUnit
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.pow

fun LinearLayout.salud(act: MainActivity, h: Hogar) {
    val p = act.pulga
    val m = h.mascota!!
    val ahora = p.ahora()
    val edita = p.puedo(Tipo.SALUD)
    poner(act.fila {
        poner(act.titulo("Salud", 32f), 0, peso = 1f)
        if (edita) poner(act.botonIcono(Icono.AGREGAR, "Agregar") { editarSalud(act) })
        poner(act.botonEmergencia(), antes = 4)
    })
    ficha(act, m, ahora, edita)

    seccion("Lo que viene")
    val pendientes = h.saludPendiente()
    if (pendientes.isEmpty()) {
        vacio("Anota la próxima vacuna o control y Pulga te avisará una semana antes, el día anterior y el mismo día.")
    }
    for (s in pendientes) {
        val vencida = s.proxima!! < ahora.dia().toString()
        renglon(
            s.loQueToca, "${cuantoFalta(s.proxima!!, ahora)} · ${fechaCorta(s.proxima)}",
            act.icono(s.clase.icono, color = if (vencida) ROJO else TINTA), vencida,
            if (edita) ({ editarSalud(act, s) }) else null
        ) { if (edita) poner(act.enlace("Ya se hizo") { editarSalud(act, cumple = s) }) }
        linea()
    }

    carnet(act, h, "Vacunas", ClaseSalud.VACUNA, edita,
        "Copia aquí las de su carnet, con la marca y la serie de cada etiqueta.") { it == ClaseSalud.VACUNA }
    carnet(act, h, "Desparasitación", ClaseSalud.ANTIPARASITARIO, edita,
        "Anota la fecha, el producto y cuánto pesaba ese día.") { it == ClaseSalud.ANTIPARASITARIO }

    seccion("Peso", "Anotar peso".takeIf { edita }) { anotarPeso(act) }
    val pesos = h.pesos
    if (pesos.isEmpty()) {
        vacio("Anota su peso cada cierto tiempo para ver cómo crece.")
    } else {
        poner(act.titulo(kilos(pesos.last().kg), 34f))
        val previo = pesos.getOrNull(pesos.size - 2)
        val d = pesos.last().kg - (previo?.kg ?: 0.0)
        poner(act.texto(
            when {
                previo == null -> fechaCorta(pesos.last().fecha)
                abs(d) < 0.05 -> "Igual que el ${fechaCorta(previo.fecha)}"
                else -> "${kilos(abs(d))} ${if (d > 0) "más" else "menos"} que el ${fechaCorta(previo.fecha)}"
            }, color = GRIS))
        if (previo != null) poner(GraficoPeso(act, pesos), alto = 210, arriba = 8)
        poner(act.enlace("Ver todos") { todosLosPesos(act) }, JUSTO)
    }

    carnet(act, h, "Controles y tratamientos", ClaseSalud.CONTROL, edita,
        "Aquí quedan los controles, exámenes, cirugías y tratamientos.") {
        it != ClaseSalud.VACUNA && it != ClaseSalud.ANTIPARASITARIO
    }
}

/** Como en el carnet de papel: la fecha a la izquierda y lo que se le dio al lado. */
private fun LinearLayout.carnet(
    act: MainActivity, h: Hogar, titulo: String, nueva: ClaseSalud, edita: Boolean, vacio: String,
    cuales: (ClaseSalud) -> Boolean,
) {
    seccion(titulo, "Anotar".takeIf { edita }) { editarSalud(act, nueva = nueva) }
    val filas = h.hechas(cuales)
    if (filas.isEmpty()) vacio(vacio)
    for (s in filas) {
        val fecha = act.columna {
            val d = leerDia(s.fecha)
            poner(act.texto(d?.let(::mesCorto) ?: "", 15f, letra = NEGRITA))
            poner(act.texto("${d?.year ?: ""}", 14f, GRIS))
            // Crece con la letra, para que «28 dic» quepa siempre en una línea.
            layoutParams = LinearLayout.LayoutParams(act.dp((56 * resources.configuration.fontScale).toInt()), JUSTO)
        }
        renglon(
            s.conDosis, h.renglones(s).joinToString("\n"), fecha,
            tocar = if (edita) ({ editarSalud(act, s) }) else null
        ) {
            if (h[s.idFoto] != null) poner(act.botonIcono(Icono.IMAGEN, "Ver foto") { verFoto(act, s.idFoto) })
        }
        linea()
    }
}

private fun LinearLayout.ficha(act: MainActivity, m: Mascota, ahora: Long, edita: Boolean) = poner(act.columna {
    val linea = listOfNotNull(
        m.raza ?: m.especie, m.sexo, edad(m.nacimiento, ahora),
        if (!m.esterilizada) null else if (m.sexo == "Macho") "castrado" else "esterilizada")
    renglon(m.nombre, linea.joinToString(" · "), act.foto(m.foto, 64)) {
        if (edita) poner(act.icono(Icono.EDITAR, 22f, ACENTO), 40)
    }
    val datos = listOf(
        "Alergias" to m.alergias, "Condiciones" to m.condiciones, "Chip" to m.chip, "Notas" to m.notas)
    for ((nombre, valor) in datos) {
        if (valor == null) continue
        poner(act.texto(nombre, 14f, GRIS), arriba = 8)
        poner(act.texto(valor))
    }
    if (edita && datos.all { it.second == null }) {
        poner(act.texto(
            "Completa alergias, chip y condiciones: es lo que verá quien la cuide en una emergencia.",
            color = GRIS), arriba = 4)
    }
    if (edita) tocable { editarMascota(act, m) }
}, arriba = 8)

private val PLAZOS = linkedMapOf<String, (java.time.LocalDate) -> java.time.LocalDate>(
    "En 3 semanas" to { it.plusDays(21) }, "En un mes" to { it.plusMonths(1) },
    "En 3 meses" to { it.plusMonths(3) }, "En un año" to { it.plusYears(1) })

private fun editarSalud(
    act: MainActivity, salud: Salud? = null, cumple: Salud? = null, nueva: ClaseSalud = ClaseSalud.VACUNA,
) {
    val p = act.pulga
    val base = salud ?: cumple
    val fotoInicial = salud?.let { p.hogar?.get(it.idFoto)?.texto("jpg") }
    var clase = base?.clase ?: nueva
    var titulo = base?.r?.texto("titulo") ?: ""
    var lugar = base?.lugar ?: ""
    var nota = salud?.nota ?: ""
    var fecha = salud?.fecha ?: if (cumple == null) null else p.ahora().dia().toString()
    var proxima = salud?.proxima
    var foto = fotoInicial
    // Un antiparasitario se repite igual; en una vacuna cambian la dosis y el frasco.
    val repite = cumple?.takeIf { it.clase == ClaseSalud.ANTIPARASITARIO || it.fecha == null }
    var dosis = (salud ?: repite)?.dosis ?: ""
    var producto = base?.producto ?: ""
    var serie = salud?.serie ?: ""
    var vence = salud?.vence
    val kgInicial = salud?.let { s -> p.hogar?.get(s.idPeso)?.let { Peso(it).kg } }
    var kg = kgInicial?.let(::numero) ?: ""
    fun pesa() = clase == ClaseSalud.ANTIPARASITARIO && fecha != null
    Editor(
        act, if (cumple != null) "Ya se hizo" else if (salud == null) "Nuevo registro" else "Editar registro",
        listo = { (fecha != null || proxima != null) && (!pesa() || kg.isBlank() || leerKilos(kg) != null) },
        guardar = {
            val d = datos(
                "clase" to clase.clave, "titulo" to (titulo.oNada() ?: clase.nombre), "fecha" to fecha,
                "proxima" to proxima, "lugar" to lugar.oNada(), "nota" to nota.oNada(),
                "dosis" to dosis.oNada().takeIf { clase.seDa },
                "producto" to producto.oNada().takeIf { clase.seDa },
                "serie" to serie.oNada().takeIf { clase == ClaseSalud.VACUNA },
                "vence" to vence.takeIf { clase == ClaseSalud.VACUNA })
            if (cumple != null) d.put("cumple", cumple.id)
            val r = p.guardar(Tipo.SALUD, d, salud?.id)
            val kilos = leerKilos(kg).takeIf { pesa() }
            if (r != null && kilos != null) {
                if (kilos != kgInicial || fecha != salud?.fecha)
                    p.guardar(Tipo.PESO, datos("kg" to kilos, "fecha" to fecha), Salud(r).idPeso)
            } else if (r != null && kgInicial != null) p.borrar(Salud(r).idPeso)
            if (r != null && foto != fotoInicial) {
                val id = Salud(r).idFoto
                if (foto != null) p.guardar(Tipo.FOTO, datos("jpg" to foto), id) else p.borrar(id)
            }
        }
    ).apply {
        lateinit var nombre: android.widget.EditText
        var pintarIdeas = {}
        var acomodar = {}
        elegir("Tipo", ClaseSalud.entries.map { it.nombre to it }, clase) {
            clase = it
            pintarIdeas()
            acomodar()
        }
        nombre = campo("Nombre", titulo) {
            titulo = it
            pintarIdeas()
        }
        pintarIdeas = ideas({ if (titulo.isBlank()) Catalogo.salud(clase) else emptyList() }) { nombre.setText(it) }
        lateinit var campoDosis: android.widget.EditText
        var pintarDosis = {}
        val verDosis = juntos {
            campoDosis = campo("Dosis", dosis) {
                dosis = it
                pintarDosis()
            }
        }
        pintarDosis = ideas({
            if (clase == ClaseSalud.VACUNA && dosis.isBlank()) listOf("1ª dosis", "2ª dosis", "3ª dosis", "Anual") else emptyList()
        }) { campoDosis.setText(it) }
        fecha("Cuándo se hizo", fecha, hastaHoy = true) {
            fecha = it
            acomodar()
        }
        var pintarPlazos = {}
        val ponerProxima = fecha("Próxima vez", proxima) {
            proxima = it
            pintarPlazos()
        }
        pintarPlazos = ideas({ if (proxima == null) PLAZOS.keys.toList() else emptyList() }) {
            ponerProxima(PLAZOS.getValue(it)(leerDia(fecha) ?: p.ahora().dia()).toString())
        }
        pie("Pon al menos una de las dos fechas. Usa la que te dio el veterinario.")
        val verMarca = juntos {
            campo("Marca", producto, InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_WORDS) { producto = it }
        }
        val verFrasco = juntos {
            campo("Serie", serie, InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS) { serie = it }
            fecha("Vencimiento", vence) { vence = it }
            pie("Salen en la etiqueta del frasco, la que se pega en el carnet.")
        }
        val verKilos = juntos {
            campoKilos("Kilos ese día", kg) { kg = it }
            pie("Se suma a su curva de peso.")
        }
        acomodar = {
            verDosis(clase.seDa)
            pintarDosis()
            verMarca(clase.seDa)
            verFrasco(clase == ClaseSalud.VACUNA)
            verKilos(pesa())
        }
        acomodar()
        campo("Veterinario o clínica", lugar, InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_WORDS) { lugar = it }
        campo("Nota", nota, varias = true) { nota = it }
        pie("Indicaciones o resultados.")
        foto(1280, foto, redonda = false, "Foto del carnet o receta") { foto = it }
        if (salud != null) borrado(
            "Eliminar", "¿Eliminar ${salud.titulo}?", if (kgInicial == null) "También se elimina en los otros teléfonos."
            else "También se elimina el peso de ese día, en todos los teléfonos.") {
            p.borrar(salud.id)
            p.borrar(salud.idFoto)
            p.borrar(salud.idPeso)
        }
        mostrar()
    }
}

private fun editarMascota(act: MainActivity, m: Mascota) {
    val d = datos()
    var nombre = m.nombre
    Editor(act, "Su ficha", listo = { nombre.isNotBlank() }, guardar = {
        act.pulga.guardar(Tipo.MASCOTA, d, m.id)
    }).apply {
        fun anotar(campo: String, valor: Any?) { d.put(campo, valor ?: org.json.JSONObject.NULL) }
        fun libre(etiqueta: String, clave: String, varias: Boolean = false, tipo: Int? = null) = campo(
            etiqueta, m.r.texto(clave),
            tipo ?: (InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES), varias
        ) {
            if (clave == "nombre") nombre = it
            anotar(clave, it.oNada())
        }
        foto(512, m.foto, redonda = true, "Agregar foto") { anotar("foto", it) }
        libre("Nombre", "nombre", tipo = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_WORDS)
        libre("Especie", "especie")
        lateinit var raza: android.widget.EditText
        var pintarRazas = {}
        raza = campo("Raza", m.raza) {
            anotar("raza", it.oNada())
            pintarRazas()
        }
        // Las que calzan con lo que se va escribiendo.
        pintarRazas = ideas({
            val escrito = Catalogo.codigo(raza.text.toString())
            val todas = Catalogo.razas(if (d.has("especie")) d.opt("especie") as? String else m.especie)
            if (escrito.isEmpty() || todas.any { Catalogo.codigo(it) == escrito }) emptyList()
            else todas.filter { "-$escrito" in "-${Catalogo.codigo(it)}" }.take(6)
        }) { raza.setText(it) }
        elegir("Sexo", listOf("Sin anotar" to null, "Hembra" to "Hembra", "Macho" to "Macho"), m.sexo) {
            anotar("sexo", it)
        }
        fecha("Nacimiento", m.nacimiento, hastaHoy = true) { anotar("nacimiento", it) }
        interruptor("Esterilización hecha", m.esterilizada) { anotar("esterilizada", true.takeIf { _ -> it }) }
        libre("Chip", "chip", tipo = InputType.TYPE_CLASS_NUMBER)
        grupo("Salud")
        libre("Alergias", "alergias", varias = true)
        lateinit var condiciones: android.widget.EditText
        var pintarCondiciones = {}
        condiciones = campo("Condiciones médicas", m.condiciones, varias = true) {
            anotar("condiciones", it.oNada())
            pintarCondiciones()
        }
        pintarCondiciones = ideas({
            val ya = Catalogo.codigo(condiciones.text.toString())
            Catalogo.condiciones.filter { Catalogo.codigo(it) !in ya }
        }) { condiciones.setText(listOfNotNull(condiciones.text.toString().oNada(), it).joinToString(", ")) }
        libre("Lo que hay que saber de su carácter", "notas", varias = true)
        pie("Miedos, mañas, trucos para darle remedios.")
        mostrar()
    }
}

private fun verFoto(act: MainActivity, id: String) {
    val b = imagen(act.pulga.hogar?.get(id)?.texto("jpg")) ?: return
    Hoja(act, "Foto", "Listo").apply {
        cuerpo.setPadding(0, 0, 0, 0)
        cuerpo.poner(FotoAmpliable(act, b), alto = (act.resources.displayMetrics.heightPixels / act.resources.displayMetrics.density * 0.8f).toInt())
        abrir()
    }
}

/** Se agranda con dos dedos y se mueve con uno, para leer un carnet. */
@SuppressLint("ViewConstructor")
private class FotoAmpliable(c: Context, private val b: Bitmap) : ImageView(c) {
    private var escala = 1f
    private var dx = 0f
    private var dy = 0f
    private var x0 = 0f
    private var y0 = 0f
    private val pellizco = ScaleGestureDetector(c, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScale(d: ScaleGestureDetector): Boolean {
            escala = (escala * d.scaleFactor).coerceIn(1f, 6f)
            acomodar()
            return true
        }
    })

    init {
        setImageBitmap(b)
        scaleType = ScaleType.MATRIX
        contentDescription = "Foto guardada"
    }

    override fun onSizeChanged(w: Int, h: Int, aw: Int, ah: Int) = acomodar()

    private fun acomodar() {
        if (width == 0) return
        val s = minOf(width.toFloat() / b.width, height.toFloat() / b.height) * escala
        val (sobraX, sobraY) = maxOf(0f, b.width * s - width) / 2 to maxOf(0f, b.height * s - height) / 2
        dx = dx.coerceIn(-sobraX, sobraX)
        dy = dy.coerceIn(-sobraY, sobraY)
        imageMatrix = Matrix().apply {
            postScale(s, s)
            postTranslate((width - b.width * s) / 2 + dx, (height - b.height * s) / 2 + dy)
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        parent.requestDisallowInterceptTouchEvent(true)
        pellizco.onTouchEvent(e)
        if (e.actionMasked == MotionEvent.ACTION_MOVE && e.pointerCount == 1 && !pellizco.isInProgress) {
            dx += e.x - x0
            dy += e.y - y0
            acomodar()
        }
        x0 = e.x
        y0 = e.y
        return true
    }
}

// Peso

private fun Editor.campoKilos(nombre: String, valor: String, alEscribir: (String) -> Unit) =
    campo(nombre, valor, InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL, alEscribir = alEscribir).apply {
        // El teclado numérico de Android solo deja punto si no se dice lo contrario.
        keyListener = android.text.method.DigitsKeyListener.getInstance("0123456789.,")
        setRawInputType(InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL)
    }

private fun anotarPeso(act: MainActivity) {
    var kg = ""
    var fecha: String? = act.pulga.ahora().dia().toString()
    Editor(act, "Anotar peso", listo = { leerKilos(kg) != null }, guardar = {
        act.pulga.guardar(Tipo.PESO, datos("kg" to leerKilos(kg), "fecha" to fecha))
    }).apply {
        val campo = campoKilos("Kilos", "") { kg = it }
        fecha("Fecha", fecha, hastaHoy = true, sePuedeQuitar = false) { fecha = it }
        mostrar()
        campo.requestFocus()
        window!!.setSoftInputMode(
            android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE or
                @Suppress("DEPRECATION") android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
    }
}

private fun todosLosPesos(act: MainActivity) {
    val p = act.pulga
    Hoja(act, "Peso", "Listo").apply {
        pintar = {
            cuerpo.removeAllViews()
            for (x in p.hogar?.pesos.orEmpty().reversed()) {
                cuerpo.renglon(kilos(x.kg), fechaCorta(x.fecha)) {
                    if (p.puedo(Tipo.PESO)) poner(act.botonIcono(Icono.BORRAR, "Eliminar ${kilos(x.kg)}", GRIS) {
                        act.preguntar("¿Eliminar ${kilos(x.kg)}?", "Del ${fechaCorta(x.fecha)}.", "Eliminar") { p.borrar(x.id) }
                    })
                }
                cuerpo.linea()
            }
        }
        abrir()
    }
}

/** Al tocar o arrastrar muestra el punto más cercano. */
@SuppressLint("ViewConstructor")
class GraficoPeso(c: Context, pesos: List<Peso>) : View(c) {
    private class Punto(val dia: java.time.LocalDate, val kg: Double) { var x = 0f; var y = 0f }

    private val puntos = pesos.mapNotNull { p -> leerDia(p.fecha)?.let { Punto(it, p.kg) } }
    private var elegido: Punto? = null
    private val paso: Double
    private val minimo: Double
    private val maximo: Double
    private val densidad = resources.displayMetrics.density
    private val linea = pincel(ACENTO) {
        style = Paint.Style.STROKE
        strokeWidth = 2 * densidad
        strokeJoin = Paint.Join.ROUND
        strokeCap = Paint.Cap.ROUND
    }
    private val punto = pincel(ACENTO)
    private val borde = pincel(0xFFFFFFFF.toInt())
    private val guia = pincel(LINEA) { strokeWidth = densidad }
    private val marca = pincel(GRIS) { strokeWidth = densidad }
    private val letraSp = android.util.TypedValue.applyDimension(2, 13f, resources.displayMetrics)
    private val letra = pincel(GRIS) { textSize = letraSp }
    private val fuerte = pincel(TINTA) { textSize = letraSp; typeface = NEGRITA }

    init {
        val lo = puntos.minOfOrNull { it.kg } ?: 0.0
        val hi = puntos.maxOfOrNull { it.kg } ?: 1.0
        val bruto = maxOf(hi - lo, 0.4) / 3
        val base = 10.0.pow(floor(log10(bruto)))
        paso = maxOf(0.1, listOf(1.0, 2.0, 5.0, 10.0).first { it * base >= bruto * 0.999 } * base)
        minimo = floor(lo / paso) * paso
        maximo = maxOf(ceil(hi / paso) * paso, minimo + paso)
        contentDescription = "Peso desde ${puntos.firstOrNull()?.let { "${kilos(it.kg)} el ${mesCorto(it.dia)}" }} " +
            "hasta ${puntos.lastOrNull()?.let { "${kilos(it.kg)} el ${mesCorto(it.dia)}" }}"
    }

    override fun onDraw(c: Canvas) {
        if (puntos.isEmpty()) return
        val arriba = letraSp * 2.2f
        val abajo = height - letraSp * 2
        val marcas = generateSequence(minimo) { it + paso }.takeWhile { it <= maximo + paso / 2 }.toList()
        val izquierda = marcas.maxOf { letra.measureText(numero(it)) } + 10 * densidad
        val derecha = width - 8 * densidad
        fun y(kg: Double) = (abajo - (kg - minimo) / (maximo - minimo) * (abajo - arriba)).toFloat()
        for (m in marcas) {
            c.drawLine(izquierda, y(m), derecha, y(m), guia)
            c.drawText(numero(m), 0f, y(m) + letraSp * 0.35f, letra)
        }
        val desde = puntos.first().dia
        val largo = maxOf(1L, ChronoUnit.DAYS.between(desde, puntos.last().dia))
        val camino = Path()
        puntos.forEachIndexed { i, p ->
            p.x = izquierda + 8 * densidad +
                (derecha - izquierda - 16 * densidad) * ChronoUnit.DAYS.between(desde, p.dia) / largo
            p.y = y(p.kg)
            if (i == 0) camino.moveTo(p.x, p.y) else camino.lineTo(p.x, p.y)
        }
        for (p in listOf(puntos.first(), puntos.last()).distinctBy { it.dia }) {
            val t = mesCorto(p.dia)
            val ancho = letra.measureText(t)
            c.drawText(t, (p.x - ancho / 2).coerceIn(izquierda, width - ancho), height - letraSp * 0.4f, letra)
        }
        elegido?.let { e ->
            c.drawLine(e.x, arriba, e.x, abajo, marca)
            val t = "${kilos(e.kg)} · ${mesCorto(e.dia)}"
            val ancho = fuerte.measureText(t)
            c.drawText(t, (e.x - ancho / 2).coerceIn(0f, width - ancho), letraSp * 1.2f, fuerte)
        }
        c.drawPath(camino, linea)
        val p = elegido ?: puntos.last()
        c.drawCircle(p.x, p.y, 7 * densidad, borde)
        c.drawCircle(p.x, p.y, 5 * densidad, punto)
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        elegido = when (e.actionMasked) {
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> null
            else -> puntos.minByOrNull { abs(it.x - e.x) }
        }
        invalidate()
        return true
    }
}

// Emergencia

/**
 * Pensada para alguien nervioso y que quizás no conoce a la mascota: primero a quién llamar y después
 * lo que va a preguntar el veterinario.
 */
fun emergencia(act: MainActivity) {
    Hoja(act, "Emergencia", "Cerrar").apply {
        pintar = {
            cuerpo.removeAllViews()
            act.pulga.hogar?.let { cuerpo.emergencia(act, it) }
        }
        abrir()
    }
}

private fun LinearLayout.emergencia(act: MainActivity, h: Hogar) {
    val m = h.mascota ?: return
    val edita = act.pulga.puedo(Tipo.VETERINARIO)
    val vets = h.veterinarios
    if (vets.isEmpty()) {
        vacio(
            if (edita) "Deja anotados el veterinario y una clínica de urgencia 24 horas, para llamar desde aquí con un toque."
            else "Todavía no hay un veterinario anotado.",
            "Agregar veterinario".takeIf { edita }) { editarVeterinario(act, null) }
    }
    for (v in vets) {
        contacto(
            act, v.nombre, listOfNotNull("Atiende urgencias".takeIf { v.urgencia }, v.direccion).joinToString(" · "),
            v.telefono, v.direccion, v.urgencia, if (edita) ({ editarVeterinario(act, v) }) else null)
    }
    for (p in h.personas) {
        if (p.rol == Rol.DUENO && p.id != act.pulga.yo?.id && p.telefono != null) {
            contacto(act, p.nombre, p.rol.nombre, p.telefono, null, false, null)
        }
    }
    if (edita && vets.isNotEmpty()) {
        poner(act.enlace(act.conIcono(Icono.AGREGAR, "Agregar veterinario")) { editarVeterinario(act, null) }, JUSTO, arriba = 8)
    }
    seccion("Para decirle al veterinario")
    val remedios = h.rutinas.filter { it.clase == Clase.MEDICAMENTO }
        .joinToString("\n") { listOfNotNull(it.titulo, it.detalle, it.hora).joinToString(", ") }
    val quien = listOfNotNull(
        m.especie, m.raza, m.sexo, edad(m.nacimiento, act.pulga.ahora()), h.pesos.lastOrNull()?.let { kilos(it.kg) })
    for ((nombre, valor) in listOf(
        "Alergias" to (m.alergias ?: "No hay ninguna anotada"), "Condiciones" to m.condiciones,
        "Remedios que toma" to remedios.oNada(), "Mascota" to quien.joinToString(" · ").oNada(), "Chip" to m.chip)) {
        if (valor == null) continue
        poner(act.texto(nombre, 14f, GRIS), arriba = 12)
        poner(act.texto(valor, 18f, letra = NEGRITA).apply { setTextIsSelectable(true) })
    }
}

private fun LinearLayout.contacto(
    act: MainActivity, titulo: String, detalle: String, telefono: String?, direccion: String?,
    urgencia: Boolean, editar: (() -> Unit)?,
) {
    renglon(titulo, detalle, act.icono(if (urgencia) Icono.EMERGENCIA else Icono.LLAMAR)) {
        if (editar != null) poner(act.botonIcono(Icono.EDITAR, "Editar $titulo", tocar = editar))
    }
    if (telefono != null) {
        val fondo = if (urgencia) ROJO else TINTA
        poner(act.boton(act.conIcono(Icono.LLAMAR, "Llamar al $telefono"), fondo, 0xFFFFFFFF.toInt()) {
            act.abrir(
                Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", telefono, null)),
                "Este teléfono no puede llamar. Marca al $telefono.")
        })
    }
    if (direccion != null) {
        poner(act.secundario(act.conIcono(Icono.MAPA, "Ver en el mapa")) {
            act.abrir(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=${Uri.encode(direccion)}")), direccion)
        }, arriba = 8)
    }
    poner(View(act), alto = 12)
    linea()
}

private fun editarVeterinario(act: MainActivity, v: Veterinario?) {
    var nombre = v?.nombre ?: ""
    var telefono = v?.telefono ?: ""
    var direccion = v?.direccion ?: ""
    var urgencia = v?.urgencia ?: false
    Editor(act, if (v == null) "Nuevo veterinario" else "Editar veterinario", listo = { nombre.isNotBlank() }, guardar = {
        act.pulga.guardar(
            Tipo.VETERINARIO,
            datos(
                "nombre" to nombre.trim(), "telefono" to telefono.oNada(), "direccion" to direccion.oNada(),
                "urgencia" to true.takeIf { urgencia }), v?.id)
    }).apply {
        campo("Nombre o clínica", nombre, InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_WORDS) { nombre = it }
        campo("Teléfono", telefono, InputType.TYPE_CLASS_PHONE) { telefono = it }
        campo("Dirección", direccion, InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_WORDS) { direccion = it }
        interruptor("Atiende urgencias", urgencia) { urgencia = it }
        pie("Aparece primero en la pantalla de emergencia.")
        if (v != null) borrado(
            "Eliminar", "¿Eliminar a ${v.nombre}?", "Ya no aparecerá en la pantalla de emergencia.") {
            act.pulga.borrar(v.id)
        }
        mostrar()
    }
}
