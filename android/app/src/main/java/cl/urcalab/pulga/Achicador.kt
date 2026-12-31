package cl.urcalab.pulga

import android.graphics.SurfaceTexture
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLExt
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.system.Os
import android.view.Surface
import java.io.File
import java.io.FileDescriptor
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit

private const val AVC = MediaFormat.MIMETYPE_VIDEO_AVC
private const val LADO = 1280
/** Bits por segundo: con el sonido, un minuto queda en unos 16 MB. */
private const val PESO = 2_000_000
private const val ESPERA = 5_000L

/**
 * Deja un trozo de un video en 720p y liviano, sin lo que trae el original, como el lugar donde se
 * grabó. Android no lo hace solo: se lee, se dibuja más chico y se vuelve a grabar. El sonido se
 * copia tal cual. Los tiempos van en microsegundos.
 */
class Achicador(
    /** El mismo archivo abierto dos veces, porque la imagen y el sonido se leen a la vez. */
    private val original: FileDescriptor, private val sonido: FileDescriptor,
    private val desde: Long, private val hasta: Long,
) {
    /** [avance] recibe de 0 a 1 y devuelve falso si hay que parar. */
    fun achicar(destino: File, avance: (Float) -> Boolean) {
        val lector = MediaExtractor()
        try {
            lector.setDataSource(original)
            val pista = lector.pista("video/") ?: throw IOException("sin video")
            val f = lector.getTrackFormat(pista)
            val segundos = f.getLong(MediaFormat.KEY_DURATION) / 1e6
            val pesa = Os.fstat(original).st_size * 8 / segundos
            val esAvc = f.getString(MediaFormat.KEY_MIME) == AVC
            lector.selectTrack(pista)
            lector.seekTo(desde, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            // Uno que ya es liviano, como los que llegan por mensaje, solo se copia.
            if (esAvc && maxOf(f.getInteger(MediaFormat.KEY_WIDTH), f.getInteger(MediaFormat.KEY_HEIGHT)) <= LADO &&
                pesa < PESO * 1.3) return copiar(lector, f, destino, avance)
            try {
                volverAGrabar(lector, f, destino, avance)
            } catch (e: Exception) {
                // Hay teléfonos que no pueden con algunos videos: si cabe, va como estaba.
                if (e is Detenido || !esAvc || pesa * (hasta - desde) / 8e6 > MAXIMO) throw e
                lector.seekTo(desde, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                copiar(lector, f, destino, avance)
            }
            if (destino.length() > MAXIMO) throw IOException("quedó en ${destino.length()}")
        } finally {
            lector.release()
        }
    }

    class Detenido : IOException()

    private fun MediaExtractor.pista(tipo: String) =
        (0 until trackCount).firstOrNull { getTrackFormat(it).getString(MediaFormat.KEY_MIME).orEmpty().startsWith(tipo) }

    /**
     * El archivo que se va armando: el video que le entregan y, a su lado, el sonido del original
     * entre [inicio] y [fin].
     */
    private inner class Salida(destino: File, giro: Int, private val inicio: Long, private val fin: Long) : AutoCloseable {
        private val mezcla = MediaMuxer(destino.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4).apply { setOrientationHint(giro) }
        private val lector = MediaExtractor().apply { setDataSource(sonido) }
        // El que no es AAC, que casi no existe en un teléfono, no se podría oír en un iPhone.
        private val pista = lector.pista(MediaFormat.MIMETYPE_AUDIO_AAC)
        private val trozo = ByteBuffer.allocateDirect(1 shl 18)
        private val info = MediaCodec.BufferInfo()
        private var video = -1
        private var audio = -1

        fun empezar(f: MediaFormat) {
            video = mezcla.addTrack(f)
            if (pista != null) {
                audio = mezcla.addTrack(lector.getTrackFormat(pista))
                lector.selectTrack(pista)
                lector.seekTo(inicio, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            }
            mezcla.start()
        }

        fun video(b: ByteBuffer, i: MediaCodec.BufferInfo) {
            mezcla.writeSampleData(video, b, i)
            sonarHasta(i.presentationTimeUs)
        }

        /** Se van intercalando, para que al verlo no haya que saltar de un lado a otro. */
        fun sonarHasta(t: Long) {
            while (audio >= 0) {
                val cuando = lector.sampleTime
                if (cuando < 0 || cuando >= fin || cuando - inicio > t) return
                val n = lector.readSampleData(trozo, 0)
                if (cuando >= inicio && n > 0) {
                    info.set(0, n, cuando - inicio, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                    mezcla.writeSampleData(audio, trozo, info)
                }
                lector.advance()
            }
        }

        fun terminar() {
            sonarHasta(Long.MAX_VALUE)
            mezcla.stop()
        }

        override fun close() {
            runCatching { mezcla.release() }
            lector.release()
        }
    }

    private fun giro(f: MediaFormat) = if (f.containsKey(MediaFormat.KEY_ROTATION)) f.getInteger(MediaFormat.KEY_ROTATION) else 0

    private fun avisar(avance: (Float) -> Boolean, t: Long) {
        if (!avance((t.toFloat() / (hasta - desde)).coerceIn(0f, 1f))) throw Detenido()
    }

    private fun copiar(lector: MediaExtractor, f: MediaFormat, destino: File, avance: (Float) -> Boolean) {
        // Tiene que partir en un cuadro completo, que puede estar un poco antes.
        val inicio = lector.sampleTime
        val fin = inicio + hasta - desde
        Salida(destino, giro(f), inicio, fin).use { salida ->
            salida.empezar(f)
            val b = ByteBuffer.allocateDirect(1 shl 22)
            val info = MediaCodec.BufferInfo()
            while (lector.sampleTime in 0 until fin) {
                val n = lector.readSampleData(b, 0)
                if (n < 0) break
                val completo = lector.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0
                info.set(0, n, lector.sampleTime - inicio, if (completo) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                salida.video(b, info)
                avisar(avance, info.presentationTimeUs)
                lector.advance()
            }
            salida.terminar()
        }
    }

    private fun volverAGrabar(lector: MediaExtractor, f: MediaFormat, destino: File, avance: (Float) -> Boolean) {
        val (w, h) = f.getInteger(MediaFormat.KEY_WIDTH) to f.getInteger(MediaFormat.KEY_HEIGHT)
        val escala = minOf(1f, LADO.toFloat() / maxOf(w, h))
        // Hay grabadoras que solo aceptan múltiplos de 16.
        fun justo(n: Int) = maxOf(16, Math.round(n * escala / 16) * 16)
        val grabadora = MediaCodec.createEncoderByType(AVC)
        var lectora: MediaCodec? = null
        var lienzo: Lienzo? = null
        val salida = Salida(destino, giro(f), desde, hasta)
        try {
            grabadora.configure(MediaFormat.createVideoFormat(AVC, justo(w), justo(h)).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, PESO)
                setInteger(MediaFormat.KEY_FRAME_RATE, 30)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
            }, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            lienzo = Lienzo(grabadora.createInputSurface(), justo(w), justo(h))
            grabadora.start()
            // El giro queda anotado en el archivo: aquí se dibuja como viene.
            f.setInteger(MediaFormat.KEY_ROTATION, 0)
            // Los colores de más de un video HDR se verían lavados.
            if (Build.VERSION.SDK_INT >= 31) f.setInteger(MediaFormat.KEY_COLOR_TRANSFER_REQUEST, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
            lectora = MediaCodec.createDecoderByType(f.getString(MediaFormat.KEY_MIME)!!)
            lectora.configure(f, lienzo.entrada, null, 0)
            lectora.start()
            pasar(lector, lectora, lienzo, grabadora, salida, avance)
            salida.terminar()
        } finally {
            lectora?.let { runCatching { it.stop() }; it.release() }
            runCatching { grabadora.stop() }
            grabadora.release()
            lienzo?.close()
            salida.close()
        }
    }

    private fun pasar(
        lector: MediaExtractor, lectora: MediaCodec, lienzo: Lienzo, grabadora: MediaCodec, salida: Salida,
        avance: (Float) -> Boolean,
    ) {
        val info = MediaCodec.BufferInfo()
        var quedaPorLeer = true
        var quedaPorDibujar = true
        var proximo = desde
        while (true) {
            if (quedaPorLeer) {
                val i = lectora.dequeueInputBuffer(ESPERA)
                if (i >= 0) {
                    val n = lector.readSampleData(lectora.getInputBuffer(i)!!, 0)
                    quedaPorLeer = n >= 0 && lector.sampleTime < hasta
                    if (quedaPorLeer) lectora.queueInputBuffer(i, 0, n, lector.sampleTime, 0)
                    else lectora.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    lector.advance()
                }
            }
            if (quedaPorDibujar) {
                val i = lectora.dequeueOutputBuffer(info, ESPERA)
                if (i >= 0) {
                    val t = info.presentationTimeUs
                    // De los que traen más de 30 cuadros por segundo no hacen falta todos.
                    val sirve = info.size > 0 && t in proximo until hasta
                    lectora.releaseOutputBuffer(i, sirve)
                    if (sirve) {
                        proximo = t + 30_000
                        lienzo.dibujar((t - desde) * 1000)
                    }
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                        quedaPorDibujar = false
                        grabadora.signalEndOfInputStream()
                    }
                }
            }
            while (true) {
                val i = grabadora.dequeueOutputBuffer(info, if (quedaPorDibujar) 0 else ESPERA)
                if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) salida.empezar(grabadora.outputFormat)
                else if (i < 0) break
                else {
                    val esVideo = info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0
                    if (esVideo) {
                        salida.video(grabadora.getOutputBuffer(i)!!, info)
                        avisar(avance, info.presentationTimeUs)
                    }
                    grabadora.releaseOutputBuffer(i, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
            }
        }
    }

    companion object {
        /** Lo que acepta el servidor, con holgura para lo que crece al cifrarse. */
        const val MAXIMO = 24_900_000L
    }
}

/** Recibe los cuadros del original en [entrada] y los dibuja, a otro tamaño, en la grabadora. */
private class Lienzo(private val salida: Surface, ancho: Int, alto: Int) : AutoCloseable {
    private val pantalla = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
    private val contexto: android.opengl.EGLContext
    private val superficie: android.opengl.EGLSurface
    private val hilo = HandlerThread("cuadros").apply { start() }
    private val llego = Semaphore(0)
    private val textura: SurfaceTexture
    val entrada: Surface
    private val matriz = FloatArray(16)
    private val lugarMatriz: Int

    init {
        EGL14.eglInitialize(pantalla, IntArray(1), 0, IntArray(1), 0)
        val configs = arrayOfNulls<EGLConfig>(1)
        val grabable = 0x3142
        EGL14.eglChooseConfig(
            pantalla, intArrayOf(
                EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT, grabable, 1, EGL14.EGL_NONE),
            0, configs, 0, 1, IntArray(1), 0)
        contexto = EGL14.eglCreateContext(
            pantalla, configs[0], EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0)
        superficie = EGL14.eglCreateWindowSurface(pantalla, configs[0], salida, intArrayOf(EGL14.EGL_NONE), 0)
        if (!EGL14.eglMakeCurrent(pantalla, superficie, superficie, contexto)) throw IOException("sin dibujo")

        val programa = GLES20.glCreateProgram()
        for ((tipo, codigo) in listOf(GLES20.GL_VERTEX_SHADER to PUNTOS, GLES20.GL_FRAGMENT_SHADER to COLORES)) {
            val s = GLES20.glCreateShader(tipo)
            GLES20.glShaderSource(s, codigo)
            GLES20.glCompileShader(s)
            GLES20.glAttachShader(programa, s)
        }
        GLES20.glLinkProgram(programa)
        GLES20.glUseProgram(programa)
        GLES20.glViewport(0, 0, ancho, alto)
        val esquinas = ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder()).asFloatBuffer()
            .put(floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f)).apply { position(0) }
        val lugar = GLES20.glGetAttribLocation(programa, "lugar")
        GLES20.glEnableVertexAttribArray(lugar)
        GLES20.glVertexAttribPointer(lugar, 2, GLES20.GL_FLOAT, false, 0, esquinas)
        GLES20.glUniform2f(GLES20.glGetUniformLocation(programa, "cuarto"), 0.25f / ancho, 0.25f / alto)
        lugarMatriz = GLES20.glGetUniformLocation(programa, "matriz")

        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, ids[0])
        for ((que, como) in listOf(
            GLES20.GL_TEXTURE_MIN_FILTER to GLES20.GL_LINEAR, GLES20.GL_TEXTURE_MAG_FILTER to GLES20.GL_LINEAR,
            GLES20.GL_TEXTURE_WRAP_S to GLES20.GL_CLAMP_TO_EDGE, GLES20.GL_TEXTURE_WRAP_T to GLES20.GL_CLAMP_TO_EDGE,
        )) GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, que, como)
        textura = SurfaceTexture(ids[0])
        textura.setOnFrameAvailableListener({ llego.release() }, Handler(hilo.looper))
        entrada = Surface(textura)
    }

    /** El cuadro que acaba de salir hacia [entrada]. */
    fun dibujar(nanos: Long) {
        if (!llego.tryAcquire(3, TimeUnit.SECONDS)) throw IOException("no llegó el cuadro")
        textura.updateTexImage()
        textura.getTransformMatrix(matriz)
        GLES20.glUniformMatrix4fv(lugarMatriz, 1, false, matriz, 0)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        EGLExt.eglPresentationTimeANDROID(pantalla, superficie, nanos)
        if (!EGL14.eglSwapBuffers(pantalla, superficie)) throw IOException("no se dibujó")
    }

    override fun close() {
        entrada.release()
        textura.release()
        EGL14.eglMakeCurrent(pantalla, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroySurface(pantalla, superficie)
        EGL14.eglDestroyContext(pantalla, contexto)
        EGL14.eglReleaseThread()
        hilo.quitSafely()
        salida.release()
    }

    private companion object {
        const val PUNTOS = """
            attribute vec2 lugar;
            varying vec2 punto;
            void main() { punto = lugar; gl_Position = vec4(lugar * 2.0 - 1.0, 0.0, 1.0); }"""
        // El promedio de cuatro puntos: con uno solo, al achicar mucho los bordes tiemblan.
        const val COLORES = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying highp vec2 punto;
            uniform highp vec2 cuarto;
            uniform highp mat4 matriz;
            uniform samplerExternalOES cuadro;
            vec4 color(highp vec2 p) { return texture2D(cuadro, (matriz * vec4(p, 0.0, 1.0)).xy); }
            void main() {
                highp vec2 otro = vec2(cuarto.x, -cuarto.y);
                gl_FragColor = (color(punto + cuarto) + color(punto - cuarto) + color(punto + otro) + color(punto - otro)) / 4.0;
            }"""
    }
}
