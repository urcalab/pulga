package cl.urcalab.pulga

import android.app.Activity
import android.app.AlertDialog
import android.app.Dialog
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.WindowInsets
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Button
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlin.math.abs

const val TINTA = 0xFF12131A.toInt()
/** El del logo, oscurecido lo justo para que lo blanco se lea encima. */
const val NARANJO = 0xFFD67618.toInt()
/** Todavía más oscuro, para que se lea como texto sobre blanco. */
const val ACENTO = 0xFFB8620E.toInt()
const val ROJO = 0xFFB93232.toInt()
const val GRIS = 0xFF5B5A63.toInt()
const val SUAVE = 0xFFF6F5F3.toInt()
const val LINEA = 0xFFE6E4E0.toInt()

const val LLENO = ViewGroup.LayoutParams.MATCH_PARENT
const val JUSTO = ViewGroup.LayoutParams.WRAP_CONTENT

val NEGRITA: Typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
val GRUESA: Typeface = Typeface.create("sans-serif-black", Typeface.NORMAL)

fun Context.dp(n: Int) = (n * resources.displayMetrics.density + 0.5f).toInt()

/** Con letra muy grande las filas se apilan para no apretar el texto. */
val Context.letraGrande get() = resources.configuration.fontScale > 1.4f

fun Context.fila(armar: LinearLayout.() -> Unit) = LinearLayout(this).apply {
    gravity = Gravity.CENTER_VERTICAL
    armar()
}

fun Context.columna(armar: LinearLayout.() -> Unit) = LinearLayout(this).apply {
    orientation = LinearLayout.VERTICAL
    armar()
}

/** Medidas en dp; un [peso] reparte el espacio que sobra. */
fun <V : View> LinearLayout.poner(
    v: V, ancho: Int = if (orientation == LinearLayout.VERTICAL) LLENO else JUSTO, alto: Int = JUSTO,
    peso: Float = 0f, arriba: Int = 0, antes: Int = 0,
): V {
    fun d(n: Int) = if (n > 0) context.dp(n) else n
    addView(v, LinearLayout.LayoutParams(d(ancho), d(alto), peso).apply {
        topMargin = context.dp(arriba)
        leftMargin = context.dp(antes)
    })
    return v
}

fun LinearLayout.espacio() = poner(View(context), 0, 0, 1f)

fun View.margen(h: Int, v: Int = h) = setPadding(context.dp(h), context.dp(v), context.dp(h), context.dp(v))

fun Context.texto(t: CharSequence, sp: Float = 16f, color: Int = TINTA, letra: Typeface? = null) =
    TextView(this).apply {
        text = t
        textSize = sp
        setTextColor(color)
        letra?.let { typeface = it }
    }

fun Context.titulo(t: String, sp: Float = 22f) = texto(t, sp, letra = GRUESA).apply {
    if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
}

// Íconos

private var fuente: Typeface? = null
private fun Context.fuenteIconos() =
    fuente ?: Typeface.createFromAsset(assets, "iconos.otf").also { fuente = it }

fun Context.icono(i: Icono, sp: Float = 24f, color: Int = TINTA) =
    texto(i.letra, sp, color, fuenteIconos()).apply {
        gravity = Gravity.CENTER
        includeFontPadding = false
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }

private class LetraIcono(private val fuente: Typeface) : MetricAffectingSpan() {
    override fun updateDrawState(p: TextPaint) = updateMeasureState(p)
    override fun updateMeasureState(p: TextPaint) {
        p.typeface = fuente
        p.baselineShift += (p.textSize * 0.18f).toInt()
        p.textSize *= 1.25f
    }
}

fun Context.conIcono(i: Icono, t: String): CharSequence = SpannableStringBuilder(i.letra).apply {
    setSpan(LetraIcono(fuenteIconos()), 0, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
    append("  $t")
}

// Botones

fun Context.forma(color: Int, radio: Int, borde: Int? = null) = GradientDrawable().apply {
    setColor(color)
    cornerRadius = dp(radio).toFloat()
    borde?.let { setStroke(dp(2), it) }
}

private fun toque(fondo: Drawable?, mascara: Drawable? = null) =
    RippleDrawable(ColorStateList.valueOf(0x22000000), fondo, mascara)

fun Context.boton(t: CharSequence, fondo: Int = NARANJO, tinta: Int = Color.WHITE, tocar: () -> Unit) =
    Button(this, null, 0).apply {
        text = t
        textSize = 17f
        typeface = NEGRITA
        setTextColor(tinta)
        gravity = Gravity.CENTER
        minHeight = dp(52)
        margen(20, 8)
        background = toque(forma(fondo, 26))
        setOnClickListener { tocar() }
    }

fun Context.secundario(t: CharSequence, tocar: () -> Unit) = boton(t, SUAVE, TINTA, tocar)

/** Solo texto, para acciones dentro de una fila. */
fun Context.enlace(t: CharSequence, color: Int = ACENTO, tocar: () -> Unit) =
    Button(this, null, 0).apply {
        text = t
        textSize = 16f
        typeface = NEGRITA
        setTextColor(color)
        gravity = Gravity.CENTER
        minHeight = dp(48)
        margen(8, 4)
        background = toque(null, forma(Color.WHITE, 12))
        setOnClickListener { tocar() }
    }

fun Context.botonIcono(i: Icono, nombre: String, color: Int = ACENTO, tocar: () -> Unit) =
    Button(this, null, 0).apply {
        text = i.letra
        textSize = 24f
        typeface = fuenteIconos()
        includeFontPadding = false
        setTextColor(color)
        gravity = Gravity.CENTER
        minWidth = dp(48)
        minHeight = dp(48)
        contentDescription = nombre
        background = toque(null, forma(Color.WHITE, 24))
        setOnClickListener { tocar() }
    }

/** Algo que se mueve de lado con el dedo. Si el gesto va hacia abajo, es de la lista. */
abstract class DeLado(c: Context) : FrameLayout(c) {
    private val minimo = ViewConfiguration.get(c).scaledTouchSlop
    private var x = 0f
    private var y = 0f
    private var arrastra = false

    protected abstract fun puede(dx: Float): Boolean
    protected abstract fun mover(dx: Float)
    /** Con cero si el sistema cortó el gesto. */
    protected abstract fun soltar(dx: Float)

    private fun seguir(e: MotionEvent): Boolean {
        val dx = e.x - x
        if (!arrastra && e.pointerCount == 1 && puede(dx) &&
            abs(dx) > minimo && abs(dx) > 2 * abs(e.y - y)
        ) {
            arrastra = true
            x += if (dx < 0) -minimo else minimo
            parent.requestDisallowInterceptTouchEvent(true)
        }
        if (arrastra) mover(e.x - x)
        return arrastra
    }

    override fun onInterceptTouchEvent(e: MotionEvent): Boolean {
        if (e.actionMasked == MotionEvent.ACTION_DOWN) { x = e.x; y = e.y; arrastra = false }
        return e.actionMasked == MotionEvent.ACTION_MOVE && seguir(e)
    }

    @android.annotation.SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val termina = e.actionMasked == MotionEvent.ACTION_UP || e.actionMasked == MotionEvent.ACTION_CANCEL
        if (e.actionMasked == MotionEvent.ACTION_MOVE) seguir(e)
        if (termina && arrastra) {
            arrastra = false
            soltar(if (e.actionMasked == MotionEvent.ACTION_UP) e.x - x else 0f)
        }
        return true
    }
}

/**
 * Una fila que se desliza a la izquierda. Si la acción pregunta antes, la fila [vuelve] a su lugar.
 * TalkBack ofrece lo mismo como acción del botón de la fila, ver [comoBoton].
 */
class Deslizable(
    c: Context, private val fila: View, nombre: String, private val vuelve: Boolean, private val accion: () -> Unit,
) : DeLado(c) {
    private val fondo = c.texto(c.conIcono(Icono.BORRAR, nombre), 16f, Color.WHITE, NEGRITA).apply {
        setBackgroundColor(ROJO)
        gravity = Gravity.CENTER_VERTICAL or Gravity.END
        margen(20, 0)
        visibility = INVISIBLE
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    init {
        fila.setBackgroundColor(Color.WHITE)
        addView(fondo, LayoutParams(LLENO, LLENO))
        addView(fila, LayoutParams(LLENO, JUSTO))
    }

    override fun puede(dx: Float) = dx < 0

    override fun mover(dx: Float) {
        fondo.visibility = VISIBLE
        fila.translationX = minOf(0f, dx)
    }

    override fun soltar(dx: Float) {
        val hacer = -dx > width * 0.3f
        fila.animate().translationX(if (hacer && !vuelve) -width.toFloat() else 0f).setDuration(160).withEndAction {
            if (fila.translationX == 0f) fondo.visibility = INVISIBLE
            if (hacer) accion()
        }
    }
}

/** Muestra una foto en [cuadro]; hacia los lados están las demás, si [hay]. */
class PasaFotos(c: Context, private val hay: (Int) -> Boolean, private val pasar: (Int) -> Unit) : DeLado(c) {
    val cuadro = FrameLayout(c)

    init {
        addView(cuadro, LayoutParams(LLENO, LLENO))
    }

    private fun hacia(dx: Float) = if (dx < 0) 1 else -1
    override fun puede(dx: Float) = true

    /** En la última apenas se mueve, para que se note que no hay más. */
    override fun mover(dx: Float) { cuadro.translationX = if (hay(hacia(dx))) dx else dx / 4 }

    override fun soltar(dx: Float) {
        val lado = hacia(dx)
        if (abs(dx) < context.dp(60) || !hay(lado)) {
            cuadro.animate().translationX(0f).setDuration(160)
            return
        }
        cuadro.animate().translationX(-lado * width.toFloat()).setDuration(130).withEndAction {
            pasar(lado)
            cuadro.translationX = lado * width.toFloat()
            cuadro.animate().translationX(0f).setDuration(160).withEndAction(null)
        }
    }
}

/** TalkBack la lee como botón y, además de tocarla, ofrece [otra]: el nombre y qué hace. */
fun View.comoBoton(otra: Pair<String, () -> Unit>?) {
    accessibilityDelegate = object : View.AccessibilityDelegate() {
        override fun onInitializeAccessibilityNodeInfo(v: View, i: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(v, i)
            i.className = Button::class.java.name
            if (otra != null) i.addAction(AccessibilityNodeInfo.AccessibilityAction(R.id.deslizar, otra.first))
        }

        override fun performAccessibilityAction(v: View, accion: Int, datos: android.os.Bundle?): Boolean {
            if (accion != R.id.deslizar || otra == null) return super.performAccessibilityAction(v, accion, datos)
            otra.second()
            return true
        }
    }
}

fun View.tocable(tocar: () -> Unit) {
    background = toque(null, context.forma(Color.WHITE, 0))
    setOnClickListener { tocar() }
}

// Piezas de las pantallas

fun Context.avatar(p: Persona?, lado: Int = 40): View =
    if (p != null) cara(app.pulga.hogar?.cara(p), p.nombre, p.color, lado)
    else enCirculo(icono(Icono.MANADA, 0f, GRIS), SUAVE, lado)

/** La foto de una persona o, si no tiene, su inicial. */
fun Context.cara(jpg: String?, nombre: String, color: Int, lado: Int): View {
    if (retrato(jpg) != null) return foto(jpg, lado).apply {
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    val colores = intArrayOf(0xF3B26B, 0xF5A8A6, 0xBCD0EA, 0xBFD8C4, 0xE3C9EE, 0xE9DDA8)
    return enCirculo(
        texto(nombre.take(1).uppercase(), 0f, letra = GRUESA),
        Color.BLACK or colores[Math.floorMod(color, colores.size)], lado)
}

private fun Context.enCirculo(v: TextView, fondo: Int, lado: Int): View {
    v.background = forma(fondo, lado)
    v.setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP, lado * 0.42f)
    v.gravity = Gravity.CENTER
    v.layoutParams = LinearLayout.LayoutParams(dp(lado), dp(lado))
    v.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    return v
}

/** Con un ícono chico abajo a la derecha: qué fue, o que tocando se pone una foto. */
fun Context.conInsignia(v: View, lado: Int, i: Icono?) = FrameLayout(this).apply {
    addView(v, FrameLayout.LayoutParams(dp(lado), dp(lado)))
    if (i != null) addView(icono(i, 0f, Color.WHITE).apply {
        setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP, 13f)
        background = forma(NARANJO, 12, Color.WHITE)
    }, FrameLayout.LayoutParams(dp(23), dp(23), Gravity.BOTTOM or Gravity.END))
    layoutParams = LinearLayout.LayoutParams(dp(lado + 5), dp(lado + 3))
}

fun Context.foto(jpg: String?, lado: Int): View {
    val b = retrato(jpg)
    val v = if (b == null) icono(Icono.HUELLA, lado * 0.4f, GRIS)
    else ImageView(this).apply {
        setImageBitmap(b)
        scaleType = ImageView.ScaleType.CENTER_CROP
    }
    v.background = forma(SUAVE, lado)
    v.outlineProvider = ViewOutlineProvider.BACKGROUND
    v.clipToOutline = true
    v.layoutParams = LinearLayout.LayoutParams(dp(lado), dp(lado))
    return v
}

/** Fila de ícono, título, detalle y algo al final, con su línea abajo. */
fun LinearLayout.renglon(
    titulo: String, detalle: String? = null, inicio: View? = null, alerta: Boolean = false,
    tocar: (() -> Unit)? = null, final: LinearLayout.() -> Unit = {},
): LinearLayout {
    val c = context
    val grande = c.letraGrande
    val caja = LinearLayout(c).apply {
        orientation = if (grande) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL
        gravity = if (grande) Gravity.START else Gravity.CENTER_VERTICAL
        minimumHeight = c.dp(64)
        setPadding(0, c.dp(10), 0, c.dp(10))
    }
    val centro = c.fila {
        if (inicio != null) {
            val lado = inicio.layoutParams
            addView(inicio, lado ?: LinearLayout.LayoutParams(c.dp(32), JUSTO))
        }
        poner(c.columna {
            poner(c.texto(titulo, 17f, letra = NEGRITA))
            if (!detalle.isNullOrEmpty()) {
                poner(c.texto(detalle, 15f, if (alerta) ROJO else GRIS), arriba = 1)
            }
        }, 0, peso = 1f, antes = if (inicio != null) 14 else 0)
    }
    if (tocar != null) centro.tocable(tocar)
    caja.addView(
        centro, if (grande) LinearLayout.LayoutParams(LLENO, JUSTO) else LinearLayout.LayoutParams(0, JUSTO, 1f))
    caja.addView(c.fila(final))
    poner(caja)
    return caja
}

fun LinearLayout.linea() = poner(View(context).apply { setBackgroundColor(LINEA) }).also {
    it.layoutParams.height = maxOf(1, context.dp(1) / 2)
}

fun LinearLayout.seccion(t: String, accion: String? = null, tocar: () -> Unit = {}) =
    poner(context.fila {
        poner(context.titulo(t), 0, peso = 1f)
        if (accion != null) poner(context.enlace(accion, tocar = tocar))
        minimumHeight = context.dp(48)
    }, arriba = 24)

fun LinearLayout.vacio(t: String, boton: String? = null, tocar: () -> Unit = {}) {
    poner(context.texto(t, color = GRIS), arriba = 8)
    if (boton != null) poner(context.secundario(boton, tocar), JUSTO, arriba = 12)
}

fun LinearLayout.panel(armar: LinearLayout.() -> Unit) = poner(context.columna {
    background = context.forma(SUAVE, 20)
    margen(16)
    armar()
}, arriba = 12)

/** Deja libre lo que tapan las barras del sistema y el teclado. */
fun View.respetarBarras() = setOnApplyWindowInsetsListener { v, i ->
    if (Build.VERSION.SDK_INT >= 30) {
        val b = i.getInsets(
            WindowInsets.Type.systemBars() or WindowInsets.Type.ime() or WindowInsets.Type.displayCutout())
        v.setPadding(b.left, b.top, b.right, b.bottom)
    } else {
        @Suppress("DEPRECATION")
        v.setPadding(
            i.systemWindowInsetLeft, i.systemWindowInsetTop, i.systemWindowInsetRight,
            i.systemWindowInsetBottom)
    }
    i
}

fun Activity.preguntar(titulo: String, texto: String, boton: String, accion: () -> Unit) {
    AlertDialog.Builder(this).setTitle(titulo).setMessage(texto)
        .setNegativeButton("Cancelar", null).setPositiveButton(boton) { _, _ -> accion() }
        .show().getButton(AlertDialog.BUTTON_POSITIVE).setTextColor(ROJO)
}

fun Activity.avisar(titulo: String, texto: String, boton: String = "Entendido", accion: () -> Unit = {}) {
    if (isFinishing) return
    AlertDialog.Builder(this).setTitle(titulo).setMessage(texto)
        .setPositiveButton(boton) { _, _ -> accion() }.show()
}

/** Página completa que se abre encima, con su barra de arriba. */
open class Hoja(val act: MainActivity, titulo: String, cerrar: String, final: View? = null) :
    Dialog(act, R.style.Pulga_Hoja) {
    val titulo = act.titulo(titulo, 18f).apply { gravity = Gravity.CENTER }
    val cuerpo = act.columna { setPadding(act.dp(20), act.dp(4), act.dp(20), act.dp(32)) }
    /** Se llama cada vez que cambian los datos. */
    var pintar: (() -> Unit)? = null

    init {
        setContentView(act.columna {
            setBackgroundColor(Color.WHITE)
            respetarBarras()
            poner(act.fila {
                margen(8, 4)
                poner(act.enlace(cerrar) { salir() })
                poner(this@Hoja.titulo, 0, peso = 1f)
                poner(final ?: act.enlace(cerrar) {}.apply { visibility = View.INVISIBLE })
            })
            linea()
            poner(ScrollView(act).apply { addView(cuerpo) }, alto = 0, peso = 1f)
        })
        window!!.setLayout(LLENO, LLENO)
        @Suppress("DEPRECATION")
        window!!.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        setOnDismissListener { act.hojas -= this }
    }

    open fun salir() = dismiss()

    @Deprecated("Lo llama el sistema al volver atrás")
    override fun onBackPressed() = salir()

    fun abrir() {
        act.hojas += this
        pintar?.invoke()
        show()
    }
}

// Fotos

fun imagen(base64: String?): Bitmap? = base64?.let {
    runCatching {
        abrirEncuadrada(java.util.Base64.getDecoder().decode(it))
    }.getOrNull()
}

private val retratos = android.util.LruCache<String, Bitmap>(20)

/** Las que se repiten en la lista, la de la mascota y las de las personas, se leen una sola vez. */
fun retrato(base64: String?): Bitmap? =
    base64?.let { retratos[it] ?: imagen(it)?.also { b -> retratos.put(it, b) } }

/** De una sola, para guardarla dentro de un registro. Entrega nulo si se elige quitar la [actual]. */
fun MainActivity.elegirFoto(maximo: Int, marco: Marco, actual: String?, listo: (String?) -> Unit) {
    fun entregar(jpg: ByteArray) = listo(java.util.Base64.getEncoder().encodeToString(jpg))
    fun traer(origen: Origen) = pedirFotos(origen, maximo, hecho = SOLO_AQUI, marco = marco) { entregar(it[0].jpg) }
    val opciones = ArrayList<Pair<String, () -> Unit>>()
    if (actual != null) opciones += "Encuadrar" to {
        encuadrarDeNuevo(this, java.util.Base64.getDecoder().decode(actual), marco, ::entregar)
    }
    opciones += "Sacar foto" to { traer(Origen.FOTO) }
    opciones += "Elegir de la galería" to { traer(Origen.GALERIA) }
    if (actual != null) opciones += "Quitar foto" to { listo(null) }
    AlertDialog.Builder(this).setItems(opciones.map { it.first }.toTypedArray()) { _, i -> opciones[i].second() }.show()
}

/** A todo el ancho de la pantalla. */
fun MainActivity.fotoAncha(b: Bitmap) = ImageView(this).apply {
    scaleType = ImageView.ScaleType.CENTER_CROP
    background = forma(SUAVE, 20)
    outlineProvider = ViewOutlineProvider.BACKGROUND
    clipToOutline = true
    setImageBitmap(b)
}

/** Lo que mide de ancho el contenido de una pantalla. En una ancha, las fotos no la llenan. */
val Context.anchoUtil get() = minOf(resources.configuration.screenWidthDp - 40, 560)

/** Recortada a ese tamaño. Si no está en el teléfono, la baja. */
private fun MainActivity.fotoDeHecho(id: String, ancho: Int, alto: Int): ImageView =
    ImageView(this).apply {
        scaleType = ImageView.ScaleType.CENTER_CROP
        background = forma(SUAVE, 14)
        outlineProvider = ViewOutlineProvider.BACKGROUND
        clipToOutline = true
        val (w, h) = dp(ancho) to dp(alto)
        val vista = telefono.miniatura(id, w, h)
        if (vista != null) setImageBitmap(vista) else telefono.miniatura(id, w, h) { it?.let(::setImageBitmap) }
    }

/** Pregunta de dónde sacarlas. Con [hecho], sobreviven a que el teléfono cierre Pulga por la cámara. */
fun MainActivity.sumarFotos(quedan: Int, hecho: String? = null, agregar: (List<Captura>) -> Unit) {
    AlertDialog.Builder(this).setItems(arrayOf("Sacar foto", "Grabar video", "Elegir de la galería")) { _, i ->
        pedirFotos(Origen.entries[i], FotoHecho.LADO, quedan, hecho, conVideo = true, listo = agregar)
    }.show()
}

/** «Video 2 de 3». */
private fun Pulga.nombreDeFoto(i: Int, ids: List<String>) =
    "${if (esVideo(ids[i])) "Video" else "Foto"} ${i + 1} de ${ids.size}"

private const val LADO_TIRA = 104

/** Una fila que se desplaza, con el recuadro para sumar fotos y videos al final. */
private fun LinearLayout.tira(
    act: MainActivity, hay: Int, hecho: String?, agregar: ((List<Captura>) -> Unit)?, fotos: LinearLayout.() -> Unit,
) {
    poner(HorizontalScrollView(act).apply {
        isHorizontalScrollBarEnabled = false
        addView(act.fila {
            fotos()
            if (agregar != null && hay < FotoHecho.MAXIMAS) poner(act.columna {
                gravity = Gravity.CENTER
                background = act.forma(SUAVE, 14)
                poner(act.icono(Icono.CAMARA, 26f, ACENTO))
                poner(act.texto(if (hay == 0) "Fotos o videos" else "Agregar", 14f, ACENTO, NEGRITA).apply {
                    gravity = Gravity.CENTER
                }, arriba = 4)
                setOnClickListener { act.sumarFotos(FotoHecho.MAXIMAS - hay, hecho, agregar) }
            }, LADO_TIRA, LADO_TIRA, antes = if (hay == 0) 0 else 10)
        })
    }, arriba = 12)
}

/** Fotos de algo que todavía no se guarda. Tocar una la quita. */
fun LinearLayout.fotosNuevas(act: MainActivity, nuevas: MutableList<Captura>, cambio: () -> Unit) =
    tira(act, nuevas.size, null, { otras -> nuevas += otras; cambio() }) {
        nuevas.forEachIndexed { i, nueva ->
            val quitar = if (nueva.video != null) "Quitar video" else "Quitar foto"
            poner(ImageView(act).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                background = act.forma(SUAVE, 14)
                outlineProvider = ViewOutlineProvider.BACKGROUND
                clipToOutline = true
                setImageBitmap(abrirEncuadrada(nueva.jpg, muestra = 4))
                if (nueva.video != null) foreground = SenalVideo(act, 38)
                contentDescription = "$quitar ${i + 1} de ${nuevas.size}"
                setOnClickListener {
                    AlertDialog.Builder(act).setItems(arrayOf(quitar)) { _, _ -> nuevas -= nueva; cambio() }.show()
                }
            }, LADO_TIRA, LADO_TIRA, antes = if (i == 0) 0 else 10)
        }
    }

/**
 * Las primeras fotos, a todo el ancho de la lista: una sola con su forma, dos lado a lado, o una y
 * dos más al costado. No se desplaza: ahí el gesto es de la fila.
 */
fun LinearLayout.muestraFotos(act: MainActivity, ids: List<String>) {
    val ancho = act.anchoUtil
    val medio = (ancho - 6) / 2
    // Una muy larga ocuparía toda la pantalla, o casi nada.
    val suya = act.pulga.hogar?.get(ids[0])?.let(::FotoHecho)?.proporcion ?: 1.25
    val alto = if (ids.size == 1) (ancho / suya.coerceIn(0.75, 1.9)).toInt() else ancho * 2 / 3
    val bajo = (alto - 6) / 2
    fun LinearLayout.foto(i: Int, w: Int, h: Int, arriba: Int = 0, antes: Int = 0) {
        val foto = act.fotoDeHecho(ids[i], w, h)
        val sobran = ids.size - 3
        val v = if (i < 2 || sobran < 1) foto.apply {
            contentDescription = act.pulga.nombreDeFoto(i, ids)
            if (act.pulga.esVideo(ids[i])) foreground = SenalVideo(act, 52)
        } else FrameLayout(act).apply {
            addView(foto, LLENO, LLENO)
            addView(act.texto("+$sobran", 28f, Color.WHITE, NEGRITA).apply {
                gravity = Gravity.CENTER
                background = act.forma(0x80000000.toInt(), 14)
            }, LLENO, LLENO)
            contentDescription = "Ver las ${ids.size}"
        }
        v.setOnClickListener { verFotos(act, ids, ids[i]) }
        poner(v, w, h, arriba = arriba, antes = antes)
    }
    poner(act.fila {
        when (ids.size) {
            1 -> foto(0, ancho, alto)
            2 -> { foto(0, medio, alto); foto(1, medio, alto, antes = 6) }
            else -> {
                foto(0, medio, alto)
                poner(act.columna { foto(1, medio, bajo); foto(2, medio, bajo, arriba = 6) }, medio, antes = 6)
            }
        }
        setPadding(0, 0, 0, act.dp(14))
    })
}

/** Las fotos de algo que se hizo, con el botón para sumar otras al final. */
fun LinearLayout.tiraFotos(
    act: MainActivity, ids: List<String>, agregar: ((List<Captura>) -> Unit)?,
    sePuedeQuitar: (String) -> Boolean, quitar: (String) -> Unit, hecho: String? = null,
) = tira(act, ids.size, hecho, agregar) {
    ids.forEachIndexed { i, id ->
        poner(act.fotoDeHecho(id, LADO_TIRA, LADO_TIRA).apply {
            contentDescription = act.pulga.nombreDeFoto(i, ids)
            if (act.pulga.esVideo(id)) foreground = SenalVideo(act, 38)
            setOnClickListener { verFotos(act, ids, id, sePuedeQuitar, quitar) }
        }, LADO_TIRA, LADO_TIRA, antes = if (i == 0) 0 else 10)
    }
}

/** Una foto completa; hacia los lados están las demás. */
private fun verFotos(
    act: MainActivity, todas: List<String>, primera: String,
    sePuedeQuitar: (String) -> Boolean = { false }, quitar: (String) -> Unit = {},
) {
    val ids = todas.toMutableList()
    var i = ids.indexOf(primera)
    lateinit var hoja: Hoja
    lateinit var mostrar: () -> Unit
    val borrar = act.botonIcono(Icono.BORRAR, "Borrar foto", ROJO) {
        val pregunta = if (act.pulga.esVideo(ids[i])) "¿Borrar el video?" else "¿Borrar la foto?"
        act.preguntar(pregunta, "No se puede recuperar.", "Borrar") {
            quitar(ids.removeAt(i))
            // Queda a la vista la que sigue, o la anterior si era la última.
            i = minOf(i, ids.size - 1)
            if (ids.isEmpty()) hoja.dismiss() else mostrar()
        }
    }
    val encuadrar = Escuadras(act) {
        val id = ids[i]
        act.telefono.pedir({ act.pulga.foto(id) }) { jpg, _ ->
            val f = act.pulga.hogar?.get(id)?.let(::FotoHecho)
            if (jpg != null && f != null) encuadrarDeNuevo(act, f.recorte?.let { conRecorte(jpg, it) } ?: jpg, Marco.LIBRE) {
                act.pulga.encuadrar(id, it)
                mostrar()
            }
        }
    }
    hoja = Hoja(act, "Foto", "Listo", act.fila {
        addView(encuadrar)
        poner(borrar, 48, 48)
    })
    val fotos = PasaFotos(act, { i + it in ids.indices }) { i += it; mostrar() }
    hoja.cuerpo.llenar(act, fotos)
    mostrar = {
        val id = ids[i]
        val esVideo = act.pulga.esVideo(id)
        hoja.titulo.text = if (ids.size > 1) "${i + 1} de ${ids.size}" else if (esVideo) "Video" else "Foto"
        borrar.visibility = if (sePuedeQuitar(id)) View.VISIBLE else View.GONE
        borrar.contentDescription = if (esVideo) "Borrar video" else "Borrar foto"
        val suya = act.pulga.hogar?.get(id)?.let(::FotoHecho)
        encuadrar.visibility = if (suya != null && !esVideo && act.pulga.puedeBorrar(suya)) View.VISIBLE else View.INVISIBLE
        val espera = act.texto("Cargando…", color = GRIS).apply {
            gravity = Gravity.CENTER
            margen(32)
            // Si ya está en el teléfono aparece al tiro: que no parpadee.
            alpha = 0f
            animate().alpha(1f).startDelay = 400
        }
        fotos.cuadro.removeAllViews()
        if (esVideo) fotos.cuadro.addView(VideoDeHecho(act, id, act.pulga.nombreDeFoto(i, ids)), LLENO, LLENO)
        else fotos.cuadro.addView(espera, LLENO, LLENO)
        if (!esVideo) act.telefono.foto(id) { b ->
            when {
                // Mientras bajaba se pasó a otra.
                ids.getOrNull(i) != id -> {}
                b == null -> espera.text =
                    "Todavía no llega. Revisa la conexión, o espera a que suba desde el otro teléfono."
                else -> {
                    fotos.cuadro.removeAllViews()
                    fotos.cuadro.addView(FotoAmpliable(act, b, "Foto ${i + 1} de ${ids.size}"), LLENO, LLENO)
                }
            }
        }
    }
    mostrar()
    hoja.abrir()
}

/** Ocupa toda la hoja. */
fun LinearLayout.llenar(act: MainActivity, v: View) {
    setPadding(0, 0, 0, 0)
    val m = act.resources.displayMetrics
    poner(v, alto = (m.heightPixels / m.density * 0.8f).toInt())
}

fun qr(texto: String): Bitmap {
    val m = Qr.crear(texto)
    val lado = Qr.LADO + 8
    val b = Bitmap.createBitmap(lado, lado, Bitmap.Config.ARGB_8888)
    b.eraseColor(Color.WHITE)
    for (y in m.indices) for (x in m.indices) if (m[y][x]) b.setPixel(x + 4, y + 4, Color.BLACK)
    return b
}

fun pincel(color: Int, armar: Paint.() -> Unit = {}) =
    Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color; armar() }
