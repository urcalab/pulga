package cl.urcalab.pulga

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.drawable.Drawable
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.VideoView
import java.io.File
import java.io.FileDescriptor

/** Uno que todavía no se guarda. Los tiempos van en milisegundos. */
class VideoOriginal(private val c: Context, uri: Uri) {
    /** El que viene de internet no se puede recorrer: se copia primero. */
    val uri: Uri = c.contentResolver.openFileDescriptor(uri, "r")!!.use { fd ->
        if (fd.statSize > 0) return@use uri
        val copia = temporal()
        ParcelFileDescriptor.AutoCloseInputStream(fd).use { de -> copia.outputStream().use { de.copyTo(it) } }
        Uri.fromFile(copia)
    }
    val dura: Long
    val portada: Bitmap
    /** Desde dónde se guarda. */
    var desde = 0L

    init {
        val (dura, portada) = abrir { cuadro(it) }
        this.dura = dura
        this.portada = portada
    }

    private fun <T> abrir(f: (FileDescriptor) -> T): T =
        c.contentResolver.openFileDescriptor(uri, "r")!!.use { f(it.fileDescriptor) }

    /** Demora: no en el hilo de la pantalla. [avance] devuelve falso si hay que parar. */
    fun achicar(avance: (Float) -> Boolean): Captura {
        val destino = temporal()
        try {
            val hasta = minOf(dura, desde + MAXIMO)
            abrir { a -> abrir { b -> Achicador(a, b, desde * 1000, hasta * 1000).achicar(destino, avance) } }
            val portada = destino.inputStream().use { cuadro(it.fd).second }
            return Captura(portada.jpg(FotoHecho.LADO.toFloat()), destino)
        } catch (e: Throwable) {
            destino.delete()
            throw e
        }
    }

    companion object {
        /** De uno más largo se elige qué parte. */
        const val MAXIMO = 60_000L

        /** Cuánto dura y cómo parte. */
        private fun cuadro(f: FileDescriptor): Pair<Long, Bitmap> {
            val m = MediaMetadataRetriever()
            try {
                m.setDataSource(f)
                val dura = m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toLong()
                val como = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
                val b = if (Build.VERSION.SDK_INT >= 27) m.getScaledFrameAtTime(0, como, 1280, 1280) else m.getFrameAtTime(0, como)
                return dura to b!!
            } finally {
                m.release()
            }
        }
    }
}

/** «0:35». */
fun relojVideo(ms: Long) = "%d:%02d".format(ms / 60_000, ms / 1000 % 60)

/** La señal de que algo es un video, encima de su portada. */
class SenalVideo(c: Context, lado: Int) : Drawable() {
    private val r = c.dp(lado) / 2f
    private val fondo = pincel(0x80000000.toInt())
    private val punta = pincel(0xFFFFFFFF.toInt())

    override fun draw(c: Canvas) {
        val (x, y) = bounds.exactCenterX() to bounds.exactCenterY()
        c.drawCircle(x, y, r, fondo)
        c.drawPath(Path().apply {
            moveTo(x - r * 0.28f, y - r * 0.42f)
            lineTo(x + r * 0.46f, y)
            lineTo(x - r * 0.28f, y + r * 0.42f)
            close()
        }, punta)
    }
    override fun setAlpha(a: Int) {}
    override fun setColorFilter(f: ColorFilter?) {}
    @Deprecated("Lo pide el sistema")
    override fun getOpacity() = PixelFormat.TRANSLUCENT
}

/** Parte solo; al tocarlo para y sigue. Mientras no aparece el primer cuadro se ve la [portada]. */
@SuppressLint("ViewConstructor")
class Reproductor(c: Context, uri: Uri, portada: Bitmap?, nombre: String, desde: Long = 0) : FrameLayout(c) {
    private val video = VideoView(c)
    private val tapa = ImageView(c).apply { setImageBitmap(portada) }
    private val senal = View(c).apply { background = SenalVideo(c, 64); visibility = INVISIBLE }
    private val linea = View(c).apply { setBackgroundColor(NARANJO); pivotX = 0f; scaleX = 0f }
    private var fallo = false
    private var player: MediaPlayer? = null

    init {
        addView(video, LayoutParams(LLENO, LLENO, Gravity.CENTER))
        addView(tapa, LLENO, LLENO)
        addView(senal, LLENO, LLENO)
        addView(linea, LayoutParams(LLENO, c.dp(4), Gravity.BOTTOM))
        contentDescription = nombre
        comoBoton(null)
        // La música que estaba sonando sigue después.
        video.setAudioFocusRequest(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        video.setOnInfoListener { _, que, _ ->
            if (que == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) tapa.visibility = GONE
            false
        }
        video.setOnPreparedListener { player = it }
        video.setOnCompletionListener { mostrar() }
        video.setOnErrorListener { _, _, _ ->
            fallo = true
            mostrar()
            true
        }
        video.setVideoURI(uri)
        if (desde > 0) video.seekTo(desde.toInt())
        video.start()
        setOnClickListener { if (video.isPlaying) parar() else seguir() }
    }

    private val seguirLinea = object : Runnable {
        override fun run() {
            if (video.duration > 0) linea.scaleX = video.currentPosition.toFloat() / video.duration
            if (isAttachedToWindow) postDelayed(this, 50)
        }
    }

    private fun mostrar() { senal.visibility = if (video.isPlaying) INVISIBLE else VISIBLE }

    fun parar() {
        video.pause()
        mostrar()
    }

    private fun seguir() {
        if (fallo) return
        video.start()
        senal.visibility = INVISIBLE
    }

    /** Al cuadro justo, no al completo más cercano. */
    fun desde(ms: Long, sigue: Boolean) {
        tapa.visibility = GONE
        runCatching { player?.seekTo(ms, MediaPlayer.SEEK_CLOSEST) }
        if (sigue) seguir()
    }

    /** Al salir de la app el sistema cierra el video: queda la portada, lista para verlo de nuevo. */
    override fun onWindowVisibilityChanged(v: Int) {
        super.onWindowVisibilityChanged(v)
        if (v == VISIBLE) return
        parar()
        tapa.visibility = VISIBLE
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        post(seguirLinea)
    }

    override fun onDetachedFromWindow() {
        video.stopPlayback()
        super.onDetachedFromWindow()
    }
}

/** El video de algo que se hizo. Mientras baja se ve su portada. */
@SuppressLint("ViewConstructor")
class VideoDeHecho(private val act: MainActivity, private val id: String, private val nombre: String) : FrameLayout(act) {
    private var portada: Bitmap? = null
    private var cerrado = false
    private val aviso = act.texto("Cargando el video…").apply {
        gravity = Gravity.CENTER
        margen(16, 12)
        background = act.forma(0xEBFFFFFF.toInt(), 14)
        // Si ya está en el teléfono aparece al tiro: que no parpadee.
        alpha = 0f
        animate().alpha(1f).startDelay = 400
    }

    init {
        val fondo = ImageView(act)
        addView(fondo, LLENO, LLENO)
        addView(aviso, LayoutParams(JUSTO, JUSTO, Gravity.CENTER).apply { marginStart = act.dp(24); marginEnd = act.dp(24) })
        act.telefono.foto(id) {
            portada = it
            fondo.setImageBitmap(it)
            traer()
        }
    }

    private fun traer() {
        if (!cerrado) act.telefono.aparte({ act.pulga.video(id) }) { archivo ->
            when {
                cerrado -> {}
                archivo == null -> {
                    aviso.text = "El video todavía no llega. Revisa la conexión, o espera a que suba desde el otro teléfono."
                    postDelayed(::traer, 10_000)
                }
                else -> {
                    removeAllViews()
                    addView(Reproductor(act, Uri.fromFile(archivo), portada, nombre), LLENO, LLENO)
                }
            }
        }
    }

    override fun onDetachedFromWindow() {
        cerrado = true
        super.onDetachedFromWindow()
    }
}
