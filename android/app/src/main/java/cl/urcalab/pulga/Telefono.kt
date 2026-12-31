package cl.urcalab.pulga

import android.app.AlarmManager
import android.app.Application
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.ThumbnailUtils
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.util.Log
import android.util.LruCache
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class App : Application() {
    lateinit var telefono: Telefono
    lateinit var pulga: Pulga

    override fun onCreate() {
        super.onCreate()
        // Los videos que quedaron a medio hacer.
        cacheDir.listFiles { f -> f.extension == TEMPORAL }?.forEach { it.delete() }
        telefono = Telefono(this)
        pulga = Pulga(Almacen(File(filesDir, "pulga"), File(cacheDir, "pulga")), telefono, RedPulga())
        telefono.alCambiar()
    }
}

val Context.app get() = applicationContext as App

/** Avisos, notificaciones, paseo en vivo y trabajo de fondo. */
class Telefono(private val app: App) : Servicios {
    private val principal = Handler(Looper.getMainLooper())
    private val fondo = Executors.newSingleThreadExecutor()
    /** Aparte, para que ver una foto no espere a que termine de subir otra. */
    private val fotos = Executors.newFixedThreadPool(2)
    private val videos = Executors.newSingleThreadExecutor()
    private val miniaturas = object : LruCache<String, Bitmap>((Runtime.getRuntime().maxMemory() / 6).toInt()) {
        override fun sizeOf(clave: String, b: Bitmap) = b.byteCount
    }
    private val avisos = app.getSystemService(NotificationManager::class.java)
    private val alarmas = app.getSystemService(AlarmManager::class.java)
    private val marcas = app.getSharedPreferences("avisos", Context.MODE_PRIVATE)

    /** La pantalla que está a la vista. */
    var alDibujar: (() -> Unit)? = null

    init {
        avisos.createNotificationChannel(
            NotificationChannel("rutina", "Rutina y salud", NotificationManager.IMPORTANCE_HIGH)
                .apply { description = "Comidas, paseos, vacunas y controles" })
        avisos.createNotificationChannel(
            NotificationChannel("paseo", "Paseo en curso", NotificationManager.IMPORTANCE_LOW)
                .apply { description = "Cronómetro mientras dura el paseo" })
        avisos.createNotificationChannel(
            NotificationChannel("novedades", "Novedades de la manada", NotificationManager.IMPORTANCE_HIGH)
                .apply { description = "Lo que hacen o anotan los demás" })
        if (!marcas.contains(ULTIMO)) avanzar(System.currentTimeMillis())
    }

    override fun <T> enPrincipal(accion: () -> T): T {
        if (Looper.myLooper() == Looper.getMainLooper()) return accion()
        val tarea = FutureTask(accion)
        principal.post(tarea)
        try { return tarea.get() } catch (e: ExecutionException) { throw e.cause ?: e }
    }

    override fun enFondo(accion: () -> Unit) = fondo.execute {
        try { accion() } catch (e: Exception) { Log.e("Pulga", "Falló una tarea de fondo", e) }
    }

    /** Corre [accion] en el fondo y entrega el resultado, o el problema, en el principal. */
    fun <T> pedir(accion: () -> T, listo: (T?, Problema?) -> Unit) = enFondo {
        var problema: Problema? = null
        val r = try { accion() } catch (e: Problema) { problema = e; null }
        principal.post { listo(r, problema) }
    }

    /** En un hilo propio, para lo que puede tardar minutos. Si falla, entrega nulo. */
    fun <T> aparte(accion: () -> T, listo: (T?) -> Unit) {
        thread {
            val r = runCatching(accion).onFailure { Log.w("Pulga", "No se pudo", it) }.getOrNull()
            principal.post { listo(r) }
        }
    }

    private fun leer(id: String, r: Recorte?): Bitmap? =
        runCatching { app.pulga.foto(id)?.let { abrirEncuadrada(it, r) } }.getOrNull()

    private fun recorte(id: String) = app.pulga.hogar?.get(id)?.let(::FotoHecho)?.recorte

    /** Sin achicar. */
    fun foto(id: String, listo: (Bitmap?) -> Unit) {
        val r = recorte(id)
        fotos.execute {
            val b = leer(id, r)
            principal.post { listo(b) }
        }
    }

    private fun clave(id: String, ancho: Int, alto: Int) = "$id $ancho $alto ${recorte(id)?.texto}"

    /** Una miniatura ya vista sale de inmediato, para que no parpadee al redibujar la pantalla. */
    fun miniatura(id: String, ancho: Int, alto: Int): Bitmap? = miniaturas[clave(id, ancho, alto)]

    fun miniatura(id: String, ancho: Int, alto: Int, listo: (Bitmap?) -> Unit) {
        val (r, clave) = recorte(id) to clave(id, ancho, alto)
        fotos.execute {
            val b = leer(id, r)?.let { ThumbnailUtils.extractThumbnail(it, ancho, alto) }
            principal.post {
                if (b != null) miniaturas.put(clave, b)
                listo(b)
            }
        }
    }

    fun sincronizar(alTerminar: () -> Unit = {}) = enFondo {
        try { app.pulga.sincronizar() } finally {
            videos.execute {
                try { app.pulga.subirVideos() }
                catch (e: Exception) { Log.e("Pulga", "Falló subir un video", e) }
                finally { alTerminar() }
            }
        }
    }

    private val sincronizarYa = Runnable { sincronizar() }

    /** Junta varios cambios seguidos en un solo pedido. */
    override fun sincronizarPronto() {
        principal.removeCallbacks(sincronizarYa)
        principal.postDelayed(sincronizarYa, 1000)
    }

    private val actualizar = Runnable {
        programar()
        agendarSync()
        pedirDestino()
        alDibujar?.invoke()
    }

    override fun alCambiar() {
        principal.removeCallbacks(actualizar)
        principal.post(actualizar)
    }

    // Avisos

    fun avisosPermitidos() = avisos.areNotificationsEnabled()
    fun horaJusta() = Build.VERSION.SDK_INT < 31 || alarmas.canScheduleExactAlarms()

    private fun avanzar(ms: Long) = marcas.edit().putLong(ULTIMO, ms).apply()

    private fun plan(ahora: Long): List<Aviso> {
        val p = app.pulga
        // Si el teléfono estuvo apagado, lo de hace más de una hora ya no sirve.
        val desde = maxOf(marcas.getLong(ULTIMO, ahora), ahora - 60 * MINUTO)
        return planear(p.hogares.map { it to p.yoEn(it)?.id }, ahora, desde)
    }

    private fun intento(clase: Class<*>) = Intent(app, clase)

    /** Solo se programa el próximo; al sonar se calcula el siguiente con los datos del momento. */
    private fun programar() {
        val (alarma, respaldo) = List(2) {
            PendingIntent.getBroadcast(app, it, intento(Alarma::class.java), PendingIntent.FLAG_IMMUTABLE)
        }
        alarmas.cancel(alarma)
        alarmas.cancel(respaldo)
        val proximo = plan(System.currentTimeMillis()).firstOrNull()
        when {
            proximo == null -> return
            horaJusta() -> alarmas.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, proximo.cuando, alarma)
            // Sin permiso para la hora justa: a los diez minutos si el teléfono está en uso, y si está
            // dormido cuando el sistema quiera. La que llega segunda no encuentra nada que avisar.
            else -> {
                alarmas.setWindow(AlarmManager.RTC_WAKEUP, proximo.cuando, 10 * MINUTO, respaldo)
                alarmas.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, proximo.cuando, alarma)
            }
        }
    }

    /**
     * Antes de sonar pregunta si alguien ya lo marcó, y así no insiste con el desayuno que ya sirvió
     * otra persona. Si la red no contesta pronto, suena igual.
     */
    fun sonar(terminar: () -> Unit) {
        val listo = CountDownLatch(1)
        enFondo { try { app.pulga.sincronizar(RedPulga(4000)) } finally { listo.countDown() } }
        thread {
            listo.await(6, TimeUnit.SECONDS)
            enPrincipal {
                val ahora = System.currentTimeMillis()
                plan(ahora).filter { it.cuando <= ahora }.forEach(::mostrar)
                avanzar(ahora)
                programar()
            }
            terminar()
        }
    }

    private fun abrir() = PendingIntent.getActivity(app, 0, intento(MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)

    private fun aviso(canal: String, titulo: String, cuerpo: String) =
        Notification.Builder(app, canal).setSmallIcon(R.drawable.ic_aviso).setColor(ACENTO)
            .setContentTitle(titulo).setContentText(cuerpo).setContentIntent(abrir())

    private fun mostrar(a: Aviso) = avisos.notify(
        a.titulo, 2,
        aviso("rutina", a.titulo, a.cuerpo).setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER).setWhen(a.cuando).setShowWhen(true)
            .setStyle(Notification.BigTextStyle().bigText(a.cuerpo)).build())

    // Notificaciones

    private fun hayManada() = app.pulga.hogares.any { it.enlace?.creada == true && it.enlace?.fuera != true }

    private var pedido = false
    private fun pedirDestino() {
        if (pedido || !hayManada()) return
        pedido = true
        Push.pedirDestino(app, ::destino)
    }

    fun destino(token: String) {
        app.pulga.destino = token
        sincronizar()
    }

    override fun avisar(n: Novedad) = avisos.notify(
        n.id, 3,
        aviso("novedades", n.titulo, n.cuerpo).setAutoCancel(true)
            .setCategory(Notification.CATEGORY_SOCIAL).setStyle(Notification.BigTextStyle().bigText(n.cuerpo)).build())

    /** Llegó cifrada: si no se puede leer, no se muestra nada y el cambio igual se sincroniza. */
    fun llego(manada: String, id: String, contenido: String) {
        val clave = enPrincipal { app.pulga.hogares.find { it.id == manada }?.enlace?.clave } ?: return
        val r = Cifrado(clave, manada).abrir(contenido, id) ?: return
        avisar(Novedad(id, "", r.texto("titulo") ?: return, r.texto("cuerpo") ?: "", r.marca.ms))
    }

    // Paseo en vivo

    override fun paseoEmpezo(nombre: String, inicio: Long) = avisos.notify(
        PASEO,
        aviso("paseo", "$nombre está de paseo", "Toca para terminarlo y anotar cómo le fue.")
            .setOngoing(true).setOnlyAlertOnce(true).setUsesChronometer(true).setWhen(inicio)
            .setShowWhen(true).build())

    override fun paseoTermino() = avisos.cancel(PASEO)

    // Fondo

    private fun agendarSync() {
        val tareas = app.getSystemService(JobScheduler::class.java)
        if (!hayManada()) {
            tareas.cancel(TAREA)
            return tareas.cancel(VIDEOS)
        }
        fun agendar(tarea: Int, cambio: JobInfo.Builder.() -> Unit) {
            if (tareas.getPendingJob(tarea) == null) tareas.schedule(
                JobInfo.Builder(tarea, ComponentName(app, TareaSync::class.java))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true).apply(cambio).build())
        }
        agendar(TAREA) { setPeriodic(30 * MINUTO) }
        // Un video tarda, y sin esto Android congela la app poco después de que se cierra.
        if (app.pulga.faltanVideos()) agendar(VIDEOS) {}
    }

    private companion object {
        const val ULTIMO = "ultimo"
        const val PASEO = 1
        const val TAREA = 1
    }
}

const val VIDEOS = 2

/** La hora de un aviso, o el teléfono se reinició: [App] ya vuelve a programar todo al partir. */
class Alarma : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val espera = goAsync()
        c.app.telefono.sonar { espera.finish() }
    }
}

class TareaSync : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        app.telefono.sincronizar { jobFinished(p, p.jobId == VIDEOS && app.pulga.faltanVideos()) }
        return true
    }
    override fun onStopJob(p: JobParameters) = p.jobId == VIDEOS
}

/** Dónde la cámara deja la foto o el video. Solo existen esos dos archivos. */
class FotoTemporal : ContentProvider() {
    override fun openFile(uri: Uri, modo: String): ParcelFileDescriptor =
        ParcelFileDescriptor.open(archivo(context!!, uri), ParcelFileDescriptor.parseMode(modo))
    override fun onCreate() = true
    override fun getType(uri: Uri) = if (uri == VIDEO) "video/mp4" else "image/jpeg"
    override fun query(u: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?) = null
    override fun insert(u: Uri, v: ContentValues?) = null
    override fun delete(u: Uri, s: String?, a: Array<String>?) = 0
    override fun update(u: Uri, v: ContentValues?, s: String?, a: Array<String>?) = 0

    companion object {
        val FOTO: Uri = Uri.parse("content://cl.urcalab.pulga.foto/foto.jpg")
        val VIDEO: Uri = Uri.parse("content://cl.urcalab.pulga.foto/video.mp4")
        fun archivo(c: Context, uri: Uri) = File(c.cacheDir, if (uri == VIDEO) "video.mp4" else "foto.jpg")
    }
}
