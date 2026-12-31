package cl.urcalab.pulga

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.view.GestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import java.io.ByteArrayOutputStream

/** Dónde se va a ver la foto. */
enum class Marco {
    /** En un círculo: la mascota y las personas. */
    REDONDO,
    MANADA,
    /** En una lista o sola: la forma la elige quien la sube. */
    LIBRE,
}

/** [proporcion]: ancho dividido en alto. Nula si es la de la foto. */
enum class Forma(val nombre: String, val proporcion: Float?) {
    COMPLETA("Completa", null), CUADRADA("Cuadrada", 1f), HORIZONTAL("Horizontal", 1.25f), VERTICAL("Vertical", 0.8f)
}

const val PROPORCION_MANADA = 1.6f

/** Alcanza para acercarla sin que se note, y no llena la memoria al elegir varias. */
const val LADO_DE_TRABAJO = 2048

/** Lo que se ve de una foto, de 0 a 1. */
data class Zona(val x: Float, val y: Float, val ancho: Float, val alto: Float) {
    /** [dx] y [dy] son lo que se movió la foto, en marcos. */
    fun mover(dx: Float, dy: Float) = Zona(cabe(x - dx * ancho, ancho), cabe(y - dy * alto, alto), ancho, alto)

    /** Sin mover lo que está en ([fx], [fy]) del marco. [total] es lo más lejos que se puede. */
    fun acercar(por: Float, fx: Float, fy: Float, total: Zona): Zona {
        val w = (ancho / por).coerceIn(total.ancho / 5, total.ancho)
        val h = w * total.alto / total.ancho
        return Zona(cabe(x + (ancho - w) * fx, w), cabe(y + (alto - h) * fy, h), w, h)
    }

    private fun cabe(v: Float, cuanto: Float) = v.coerceIn(0f, maxOf(0f, 1 - cuanto))

    companion object {
        /** Lo más grande que cabe de una foto con la proporción del [marco], al medio. */
        fun centrada(foto: Float, marco: Float): Zona {
            val w = minOf(1f, marco / foto)
            val h = minOf(1f, foto / marco)
            return Zona((1 - w) / 2, (1 - h) / 2, w, h)
        }
    }
}

private fun Bitmap.girada(cuartos: Int): Bitmap =
    if (cuartos % 4 == 0) this
    else Bitmap.createBitmap(this, 0, 0, width, height, Matrix().apply { postRotate(90f * cuartos) }, true)

/**
 * Solo lo que quedó dentro del marco. Sin [r], vale el encuadre que trae la imagen. Con [muestra],
 * tantas veces más chica.
 */
fun abrirEncuadrada(jpg: ByteArray, r: Recorte? = null, muestra: Int = 1): Bitmap? {
    val o = BitmapFactory.Options().apply { inSampleSize = muestra }
    val entera = BitmapFactory.decodeByteArray(jpg, 0, jpg.size, o) ?: return null
    val suyo = (r ?: recorteDe(jpg))?.takeIf { !it.esEntera } ?: return entera
    val foto = entera.girada(suyo.giro)
    val z = suyo.zona
    val (x, y) = (z.x * foto.width).toInt() to (z.y * foto.height).toInt()
    return Bitmap.createBitmap(
        foto, x, y, Math.round(z.ancho * foto.width).coerceIn(1, foto.width - x),
        Math.round(z.alto * foto.height).coerceIn(1, foto.height - y))
}

/** Con [r], parte como quedó la última vez. */
private class PorEncuadrar(foto: Bitmap, val marco: Marco, r: Recorte? = null) {
    /** Los cuartos de vuelta que lleva [foto]. */
    private var giro = r?.giro ?: 0
    var foto = foto.girada(giro)
        private set
    var forma = Forma.COMPLETA
    lateinit var total: Zona
    lateinit var zona: Zona

    init {
        val tenia = r?.let { suya * it.zona.ancho / it.zona.alto }
        if (tenia != null) forma = Forma.entries.firstOrNull { calza(it.proporcion ?: suya, tenia) } ?: Forma.COMPLETA
        centrar()
        // La de otro marco no calza: se parte de nuevo.
        if (r != null && tenia != null && calza(proporcion, tenia)) zona = r.zona
    }

    private fun calza(a: Float, b: Float) = Math.abs(a - b) < 0.02f

    val recorte get() = Recorte(giro, zona)

    private val suya get() = foto.width.toFloat() / foto.height
    val proporcion get() = when (marco) {
        Marco.REDONDO -> 1f
        Marco.MANADA -> PROPORCION_MANADA
        Marco.LIBRE -> forma.proporcion ?: suya
    }

    fun centrar() {
        total = Zona.centrada(suya, proporcion)
        zona = total
    }

    fun girar() {
        foto = foto.girada(1)
        giro = (giro + 1) % 4
        centrar()
    }

    /** Ya girada y entera, con lo que se ve anotado. */
    fun jpg(maximo: Int): ByteArray {
        // Las del día van aparte y pueden pesar más: recortada, se guarda más grande para que no se vea borrosa.
        val aparte = maximo >= FotoHecho.LADO
        var lado = if (aparte) minOf(LADO_DE_TRABAJO.toFloat(), maximo / maxOf(zona.ancho, zona.alto)) else maximo.toFloat()
        var jpg = achicada(lado)
        // Dentro de un registro crece 16/9 al cifrarse, y uno de más de 1,5 MB no les llega a los demás.
        while (!aparte && jpg.size > 800_000) {
            lado *= 0.8f
            jpg = achicada(lado)
        }
        return conRecorte(jpg, Recorte(0, zona))
    }

    private fun achicada(lado: Float): ByteArray {
        val escala = minOf(1f, lado / maxOf(foto.width, foto.height))
        val (ancho, alto) = maxOf(1, Math.round(foto.width * escala)) to maxOf(1, Math.round(foto.height * escala))
        var trozo = foto
        // De a mitades: de una sola vez los bordes quedan dentados.
        while (trozo.width >= ancho * 2) trozo = Bitmap.createScaledBitmap(trozo, trozo.width / 2, maxOf(1, trozo.height / 2), true)
        val lista = Bitmap.createBitmap(ancho, alto, Bitmap.Config.ARGB_8888)
        Canvas(lista).apply {
            // Una con transparencia no queda con el fondo negro.
            drawColor(Color.WHITE)
            drawBitmap(trozo, null, Rect(0, 0, ancho, alto), Paint(Paint.FILTER_BITMAP_FLAG))
        }
        return ByteArrayOutputStream().also { lista.compress(Bitmap.CompressFormat.JPEG, 72, it) }.toByteArray()
    }
}

/** Se mueve con un dedo y se acerca con dos. Lo que queda dentro del marco es lo que se ve. */
@SuppressLint("ViewConstructor")
private class Mesa(c: Context) : View(c) {
    var suya: PorEncuadrar? = null
        set(v) {
            field = v
            acomodar()
        }
    private val marco = RectF()
    private val forma = Path()
    private val velo = Path().apply { fillType = Path.FillType.EVEN_ODD }
    private val matriz = Matrix()
    private val filtro = Paint(Paint.FILTER_BITMAP_FLAG)
    private val blanco = pincel(0xBFFFFFFF.toInt())
    private val borde = pincel(TINTA) { style = Paint.Style.STROKE; strokeWidth = c.dp(3) / 2f }
    private val tercio = pincel(0xCCFFFFFF.toInt()) { strokeWidth = c.dp(1).toFloat() }
    private var tocando = false
    private var x0 = 0f
    private var y0 = 0f
    private var dedos = 0

    private val pellizco = ScaleGestureDetector(c, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScale(d: ScaleGestureDetector): Boolean {
            acercar(d.scaleFactor, d.focusX, d.focusY)
            return true
        }
    }).apply { isQuickScaleEnabled = false }
    private val doble = GestureDetector(c, object : GestureDetector.SimpleOnGestureListener() {
        override fun onDoubleTap(e: MotionEvent): Boolean {
            val f = suya ?: return true
            if (f.zona.ancho < f.total.ancho * 0.99f) { f.zona = f.total; invalidate() } else acercar(2f, e.x, e.y)
            return true
        }
    })

    init { contentDescription = "Foto" }

    private fun acercar(por: Float, x: Float, y: Float) {
        val f = suya ?: return
        f.zona = f.zona.acercar(por, (x - marco.left) / marco.width(), (y - marco.top) / marco.height(), f.total)
        invalidate()
    }

    /** Después de girarla o de cambiar la forma. */
    fun acomodar() {
        val f = suya ?: return
        if (width == 0) return
        val (cajaX, cajaY) = width - 2f * context.dp(20) to height - 2f * context.dp(12)
        val ancho = minOf(cajaX, cajaY * f.proporcion)
        val alto = ancho / f.proporcion
        marco.set((width - ancho) / 2, (height - alto) / 2, (width + ancho) / 2, (height + alto) / 2)
        forma.reset()
        if (f.marco == Marco.REDONDO) forma.addOval(marco, Path.Direction.CW) else forma.addRect(marco, Path.Direction.CW)
        velo.reset()
        velo.fillType = Path.FillType.EVEN_ODD
        velo.addRect(0f, 0f, width.toFloat(), height.toFloat(), Path.Direction.CW)
        velo.addPath(forma)
        invalidate()
    }

    override fun onSizeChanged(w: Int, h: Int, aw: Int, ah: Int) = acomodar()

    override fun onDraw(c: Canvas) {
        val f = suya ?: return
        val s = marco.width() / (f.zona.ancho * f.foto.width)
        matriz.setScale(s, s)
        matriz.postTranslate(marco.left - f.zona.x * f.foto.width * s, marco.top - f.zona.y * f.foto.height * s)
        c.drawBitmap(f.foto, matriz, filtro)
        c.drawPath(velo, blanco)
        if (tocando && f.marco != Marco.REDONDO) for (t in listOf(1 / 3f, 2 / 3f)) {
            val x = marco.left + marco.width() * t
            val y = marco.top + marco.height() * t
            c.drawLine(x, marco.top, x, marco.bottom, tercio)
            c.drawLine(marco.left, y, marco.right, y, tercio)
        }
        c.drawPath(forma, borde)
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        parent.requestDisallowInterceptTouchEvent(true)
        pellizco.onTouchEvent(e)
        doble.onTouchEvent(e)
        // El punto medio de los dedos que siguen puestos.
        val fuera = if (e.actionMasked == MotionEvent.ACTION_POINTER_UP) e.actionIndex else -1
        val quedan = (0 until e.pointerCount).filter { it != fuera }
        val x = quedan.map { e.getX(it) }.average().toFloat()
        val y = quedan.map { e.getY(it) }.average().toFloat()
        val f = suya
        if (f != null && e.actionMasked == MotionEvent.ACTION_MOVE && quedan.size == dedos) {
            f.zona = f.zona.mover((x - x0) / marco.width(), (y - y0) / marco.height())
        }
        dedos = quedan.size
        x0 = x
        y0 = y
        tocando = e.actionMasked != MotionEvent.ACTION_UP && e.actionMasked != MotionEvent.ACTION_CANCEL
        invalidate()
        return true
    }
}

/** La flecha de girar, que no viene en los íconos. */
private class Giro(c: Context) : View(c) {
    private val linea = pincel(TINTA) { style = Paint.Style.STROKE; strokeWidth = c.dp(2).toFloat() }
    private val punta = pincel(TINTA)

    override fun onDraw(c: Canvas) {
        val r = context.dp(8).toFloat()
        val (x, y) = width / 2f to height / 2f
        c.drawArc(x - r, y - r, x + r, y + r, 0f, 270f, false, linea)
        val p = context.dp(5).toFloat()
        c.drawPath(Path().apply {
            moveTo(x + p * 1.3f, y - r)
            lineTo(x - p * 0.1f, y - r - p)
            lineTo(x - p * 0.1f, y - r + p)
            close()
        }, punta)
    }
}

/** Dos escuadras cruzadas, que tampoco viene. */
@SuppressLint("ViewConstructor")
class Escuadras(c: Context, tocar: () -> Unit) : View(c) {
    private val linea = pincel(ACENTO) { style = Paint.Style.STROKE; strokeWidth = c.dp(2).toFloat() }

    init {
        contentDescription = "Encuadrar"
        layoutParams = LinearLayout.LayoutParams(c.dp(48), c.dp(48))
        comoBoton(null)
        setOnClickListener { tocar() }
    }

    override fun onDraw(c: Canvas) {
        val (x, y) = width / 2f to height / 2f
        val (dentro, fuera) = context.dp(6).toFloat() to context.dp(10).toFloat()
        c.drawPath(Path().apply {
            moveTo(x - dentro, y - fuera); lineTo(x - dentro, y + dentro); lineTo(x + fuera, y + dentro)
            moveTo(x - fuera, y - dentro); lineTo(x + dentro, y - dentro); lineTo(x + dentro, y + fuera)
        }, linea)
    }
}

/** Encuadra las fotos elegidas y las entrega listas para guardar. */
fun encuadrar(
    act: MainActivity, elegidas: List<Bitmap>, marco: Marco, maximo: Int, deCamara: Boolean,
    listo: (List<ByteArray>) -> Unit,
) {
    val fotos = elegidas.map { PorEncuadrar(it, marco) }
    encuadrar(act, fotos, marco, deCamara, { fotos.map { it.jpg(maximo) } }, listo)
}

/** Una ya guardada. No se vuelve a comprimir: solo cambia lo que se ve. */
fun encuadrarDeNuevo(act: MainActivity, jpg: ByteArray, marco: Marco, listo: (ByteArray) -> Unit) {
    act.telefono.pedir({
        BitmapFactory.decodeByteArray(jpg, 0, jpg.size)?.let { PorEncuadrar(it, marco, recorteDe(jpg)) }
    }) { foto, _ ->
        when {
            act.isDestroyed -> {}
            foto == null -> act.avisar("No se pudo abrir la foto", "Prueba con otra o sácala de nuevo.")
            else -> encuadrar(act, listOf(foto), marco, false, { listOf(conRecorte(jpg, foto.recorte)) }) { listo(it[0]) }
        }
    }
}

private fun encuadrar(
    act: MainActivity, fotos: List<PorEncuadrar>, marco: Marco, deCamara: Boolean, entregar: () -> List<ByteArray>,
    listo: (List<ByteArray>) -> Unit,
) {
    var actual = 0
    val varias = fotos.size > 1
    lateinit var hoja: Hoja
    val aceptar = act.enlace(if (varias) "Agregar ${fotos.size}" else "Listo") {
        hoja.dismiss()
        act.telefono.pedir(entregar) { jpgs, _ ->
            if (jpgs != null) listo(jpgs)
            else act.avisar("No se pudo guardar la foto", "Prueba con otra o sácala de nuevo.")
        }
    }
    hoja = object : Hoja(act, "Encuadrar", "Cancelar", aceptar) {
        override fun salir() =
            if (!deCamara) dismiss()
            // La de la galería sigue ahí; esta no está en ninguna otra parte.
            else act.preguntar("¿Descartar la foto?", "No quedará guardada en el teléfono.", "Descartar") { dismiss() }
    }
    val mesa = Mesa(act)
    val opciones = act.fila { gravity = Gravity.BOTTOM }
    val tira = act.fila { }
    lateinit var dibujar: () -> Unit

    fun opcion(nombre: String, dibujo: View, elegida: Boolean, tocar: () -> Unit) = opciones.poner(act.columna {
        gravity = Gravity.CENTER_HORIZONTAL
        poner(act.fila { gravity = Gravity.CENTER; addView(dibujo) }, alto = 30)
        poner(act.texto(nombre, 13f, if (elegida) ACENTO else TINTA, if (elegida) NEGRITA else null).apply {
            gravity = Gravity.CENTER
            maxLines = 1
            setAutoSizeTextTypeUniformWithConfiguration(8, 13, 1, 2)
        }, alto = 22)
        minimumHeight = act.dp(56)
        contentDescription = nombre
        isSelected = elegida
        comoBoton(null)
        tocable(tocar)
    }, 0, peso = 1f)

    dibujar = {
        val f = fotos[actual]
        mesa.suya = f
        if (varias) hoja.titulo.text = "${actual + 1} de ${fotos.size}"
        opciones.removeAllViews()
        opcion("Girar", Giro(act).apply { layoutParams = LinearLayout.LayoutParams(act.dp(28), act.dp(28)) }, false) {
            f.girar()
            dibujar()
        }
        if (marco == Marco.LIBRE) for (forma in Forma.entries) {
            val elegida = f.forma == forma
            val color = if (elegida) ACENTO else TINTA
            val dibujo = forma.proporcion?.let { p ->
                View(act).apply {
                    background = act.forma(Color.TRANSPARENT, 3, color)
                    val lado = if (p == 1f) 20 else 24
                    layoutParams = LinearLayout.LayoutParams(
                        act.dp(if (p < 1) lado * 4 / 5 else lado), act.dp(if (p > 1) lado * 4 / 5 else lado))
                }
            } ?: act.icono(Icono.IMAGEN, 24f, color)
            opcion(forma.nombre, dibujo, elegida) {
                f.forma = forma
                f.centrar()
                dibujar()
            }
        }
        tira.removeAllViews()
        if (varias) fotos.forEachIndexed { i, otra ->
            tira.poner(ImageView(act).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                background = act.forma(SUAVE, 10)
                outlineProvider = ViewOutlineProvider.BACKGROUND
                clipToOutline = true
                setImageBitmap(otra.foto)
                if (i == actual) foreground = act.forma(Color.TRANSPARENT, 10, NARANJO)
                contentDescription = "Foto ${i + 1} de ${fotos.size}"
                isSelected = i == actual
                setOnClickListener { actual = i; dibujar() }
            }, 56, 56, antes = if (i == 0) 0 else 8)
        }
    }
    hoja.cuerpo.apply {
        setPadding(0, 0, 0, act.dp(12))
        val m = act.resources.configuration
        // Lo que queda después de la barra de arriba y de los controles, para no tener que bajar.
        poner(mesa, alto = maxOf(240, m.screenHeightDp - if (varias) 300 else 230))
        poner(act.texto("Muévela con un dedo y acércala con dos.", 14f, GRIS).apply { gravity = Gravity.CENTER })
        poner(opciones, arriba = 12).setPadding(act.dp(8), 0, act.dp(8), 0)
        if (varias) poner(HorizontalScrollView(act).apply {
            isHorizontalScrollBarEnabled = false
            clipToPadding = false
            setPadding(act.dp(20), 0, act.dp(20), 0)
            addView(tira)
        }, arriba = 12)
    }
    dibujar()
    hoja.abrir()
}
