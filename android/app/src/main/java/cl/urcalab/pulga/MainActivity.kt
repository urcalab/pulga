package cl.urcalab.pulga

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import java.io.ByteArrayOutputStream

/** Para una foto que, si el teléfono cierra Pulga mientras se saca, no se puede guardar en otra parte. */
const val SOLO_AQUI = ""

class MainActivity : Activity() {
    val pulga get() = app.pulga
    val telefono get() = app.telefono
    /** Lo que está abierto encima. */
    val hojas = ArrayList<Hoja>()
    /** Cuántos días de lo hecho se muestran en el inicio. Al llegar al final aparecen más. */
    var dias = SEMANA
    var hayMas = false

    private var pestana = 0
    private lateinit var raiz: LinearLayout
    private lateinit var barra: LinearLayout
    private val desplazables = List(4) { i ->
        lazy { ScrollView(this).apply { if (i == 0) setOnScrollChangeListener { _, _, y, _, _ -> masDias(this, y) } } }
    }
    private val reloj = Handler(Looper.getMainLooper())

    override fun onCreate(estado: Bundle?) {
        super.onCreate(estado)
        raiz = columna {
            setBackgroundColor(Color.WHITE)
            respetarBarras()
        }
        barra = fila { setBackgroundColor(Color.WHITE) }
        setContentView(raiz)
        deHecho = estado?.getString("hecho")
        if (estado == null) recibir(intent)
    }

    override fun onNewIntent(i: Intent) {
        super.onNewIntent(i)
        recibir(i)
    }

    override fun onConfigurationChanged(c: android.content.res.Configuration) {
        super.onConfigurationChanged(c)
        pintar()
    }

    override fun onStart() {
        super.onStart()
        telefono.alDibujar = ::pintar
        cadaMinuto.run()
        cadaRato.run()
    }

    override fun onStop() {
        super.onStop()
        telefono.alDibujar = null
        reloj.removeCallbacksAndMessages(null)
    }

    /** Para que algo pase a «atrasado» con la app abierta. */
    private val cadaMinuto = object : Runnable {
        override fun run() {
            pintar()
            reloj.postDelayed(this, MINUTO - System.currentTimeMillis() % MINUTO)
        }
    }

    /** Con la app a la vista, lo que marcan los demás aparece solo. */
    private val cadaRato = object : Runnable {
        override fun run() {
            telefono.sincronizar()
            reloj.postDelayed(this, 30_000)
        }
    }

    // Pantallas

    fun ir(p: Int) {
        if (p == pestana) desplazables[p].value.smoothScrollTo(0, 0)
        else dias = SEMANA
        pestana = p
        pintar()
    }

    private fun masDias(caja: ScrollView, y: Int) {
        val queda = (caja.getChildAt(0)?.height ?: return) - caja.height - y
        if (!hayMas || queda > caja.height) return
        hayMas = false
        dias += SEMANA
        // Después de terminar de moverse por este cuadro.
        caja.post(::pintar)
    }

    fun pintar() {
        pulga.falla?.let {
            pulga.falla = null
            avisar("Algo salió mal", it)
        }
        hojas.toList().forEach { it.pintar?.invoke() }
        val h = pulga.hogar
        raiz.removeAllViews()
        if (h == null) return raiz.pantallaCompleta { bienvenida(this@MainActivity) }
        if (h.enlace?.fuera == true || h.mascota == null || pulga.yo == null) {
            return raiz.pantallaCompleta { sinDatos(this@MainActivity, h) }
        }
        val caja = desplazables[pestana].value
        val alto = caja.scrollY
        caja.removeAllViews()
        caja.addView(columna {
            setPadding(dp(20), dp(8), dp(20), dp(32))
            when (pestana) {
                0 -> hoy(this@MainActivity, h)
                1 -> rutina(this@MainActivity, h)
                2 -> salud(this@MainActivity, h)
                else -> manada(this@MainActivity, h)
            }
        })
        if (pestana == 0 && !letraGrande) raiz.poner(columna {
            setPadding(dp(20), dp(8), dp(20), dp(8))
            arriba(this@MainActivity, h)
        })
        raiz.poner(caja, alto = 0, peso = 1f)
        raiz.linea()
        raiz.poner(pestanas())
        caja.post { caja.scrollTo(0, alto) }
    }

    private fun LinearLayout.pantallaCompleta(armar: LinearLayout.() -> Unit) {
        poner(ScrollView(context).apply {
            isFillViewport = true
            addView(columna {
                gravity = Gravity.CENTER_HORIZONTAL
                margen(24)
                armar()
            }, FrameLayout.LayoutParams(LLENO, LLENO))
        }, alto = 0, peso = 1f)
    }

    private fun pestanas(): View = barra.apply {
        removeAllViews()
        listOf(Icono.HOY to "Hoy", Icono.RELOJ to "Rutina", Icono.SALUD to "Salud", Icono.MANADA to "Manada")
            .forEachIndexed { i, (icono, nombre) ->
                val color = if (i == pestana) ACENTO else GRIS
                poner(columna {
                    gravity = Gravity.CENTER
                    setPadding(0, dp(8), 0, dp(8))
                    poner(icono(icono, 24f, color).apply { textSize = 0f; setTextSize(1, 24f) })
                    poner(texto(nombre, 0f, color, NEGRITA).apply {
                        setTextSize(1, 12f)
                        gravity = Gravity.CENTER
                    }, arriba = 2)
                    tocable { ir(i) }
                    contentDescription = nombre
                    isSelected = i == pestana
                }, 0, peso = 1f)
            }
    }

    // Invitaciones

    /** Único camino para una invitación, venga del QR, de un enlace o pegada. */
    private fun recibir(i: Intent?) {
        val enlace = i?.data?.toString() ?: return
        // Al recrear la pantalla no hay que volver a usarla.
        i.data = null
        val invitacion = Invitacion.leer(enlace) ?: return avisar(
            "No se pudo entrar",
            "El enlace no es una invitación de Pulga, o llegó incompleto. Pide que te lo manden de nuevo.")
        entrar(invitacion)
    }

    /** Con mala señal entrar tarda, y sin mostrarlo parece que el QR no hizo nada. */
    private var llegando: android.app.AlertDialog? = null

    fun entrar(i: Invitacion) {
        // Es fácil tocar dos veces el aviso de la cámara.
        if (llegando != null) return
        hojas.toList().forEach { it.dismiss() }
        llegando = android.app.AlertDialog.Builder(this).setMessage("Entrando a la manada").setCancelable(false).show()
        telefono.pedir({ pulga.entrar(i) }) { _, problema ->
            if (!isDestroyed) llegando?.dismiss()
            llegando = null
            if (problema != null) return@pedir avisar("No se pudo entrar", problema.message)
            val m = pulga.hogar?.mascota?.nombre ?: "tu mascota"
            val yo = pulga.yo
            val vet = yo?.rol == Rol.VETERINARIA
            ir(if (vet) 2 else 0)
            avisar(
                yo?.let { "Hola, ${it.nombre}" } ?: "Ya entraste",
                if (vet) "Ya puedes ver y completar la ficha de $m."
                else "Ya estás en la manada de $m. Pulga te avisará de sus horarios si le das permiso.",
                "Empezar") { if (!vet) pedirAvisos() }
        }
    }

    // Permisos

    fun pedirAvisos() {
        val permiso = Manifest.permission.POST_NOTIFICATIONS
        val puedePreguntar = Build.VERSION.SDK_INT >= 33 && !telefono.avisosPermitidos() &&
            (shouldShowRequestPermissionRationale(permiso) || !getPreferences(MODE_PRIVATE).getBoolean("pedido", false))
        when {
            puedePreguntar -> {
                getPreferences(MODE_PRIVATE).edit().putBoolean("pedido", true).apply()
                requestPermissions(arrayOf(permiso), 0)
            }
            // Ya dijo que no: el sistema no vuelve a preguntar y hay que ir a Ajustes.
            !telefono.avisosPermitidos() -> startActivity(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
            !telefono.horaJusta() && Build.VERSION.SDK_INT >= 31 -> startActivity(
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName")))
        }
    }

    override fun onRequestPermissionsResult(codigo: Int, permisos: Array<String>, dados: IntArray) {
        pintar()
        if (telefono.avisosPermitidos() && !telefono.horaJusta()) avisar(
            "Que suenen a la hora", "Android puede atrasar los avisos. En la pantalla que sigue, permite a Pulga usar alarmas.",
            "Continuar") { pedirAvisos() }
    }

    fun abrir(i: Intent, siNo: String) {
        try { startActivity(i) } catch (_: ActivityNotFoundException) { avisar("No se pudo abrir", siNo) }
    }

    // Fotos

    private var alElegir: ((List<ByteArray>) -> Unit)? = null
    private var maximo = 0
    private var cuantas = 1
    /** De qué es la foto que se está sacando. Nulo si es del paseo en curso. */
    private var deHecho: String? = null

    override fun onSaveInstanceState(estado: Bundle) {
        super.onSaveInstanceState(estado)
        estado.putString("hecho", deHecho)
    }

    fun pedirFotos(
        camara: Boolean, maximo: Int, cuantas: Int = 1, hecho: String? = null, listo: (List<ByteArray>) -> Unit,
    ) {
        alElegir = listo
        deHecho = hecho
        this.maximo = maximo
        this.cuantas = cuantas
        val i = if (camara) {
            FotoTemporal.archivo(this).delete()
            Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT, FotoTemporal.URI).apply {
                clipData = ClipData.newRawUri(null, FotoTemporal.URI)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        } else {
            Intent(Intent.ACTION_GET_CONTENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE)
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, cuantas > 1)
        }
        try {
            startActivityForResult(i, if (camara) CAMARA else GALERIA)
        } catch (_: ActivityNotFoundException) {
            avisar("No se pudo abrir", "Este teléfono no tiene una app para eso.")
        }
    }

    override fun onActivityResult(codigo: Int, resultado: Int, datos: Intent?) {
        // La cámara ocupa mucha memoria y el teléfono puede haber cerrado Pulga mientras tanto: la
        // foto de algo ya marcado o de un paseo en curso igual se guarda.
        if (alElegir == null && codigo == CAMARA) {
            maximo = FotoHecho.LADO
            val hecho = pulga.hogar?.get(deHecho)?.let(::Hecho)
            if (hecho != null) alElegir = { pulga.agregarFotos(it, hecho) }
            else if (deHecho == null && pulga.paseo != null) alElegir = { pulga.agregarFotos(it) }
        }
        val listo = alElegir ?: return
        alElegir = null
        deHecho = null
        if (resultado != RESULT_OK) return
        val uris = when {
            codigo == CAMARA -> listOf(FotoTemporal.URI)
            datos?.clipData != null -> datos.clipData!!.run { (0 until itemCount).map { getItemAt(it).uri } }
            else -> listOfNotNull(datos?.data)
        }.take(cuantas)
        val tope = maximo
        telefono.pedir({ uris.mapNotNull { runCatching { achicar(it, tope) }.getOrNull() } }) { jpgs, _ ->
            FotoTemporal.archivo(this).delete()
            if (!jpgs.isNullOrEmpty()) listo(jpgs)
            if ((jpgs?.size ?: 0) < uris.size) avisar("No se pudo abrir la foto", "Prueba con otra o sácala de nuevo.")
        }
    }

    /**
     * Se achican porque las fotos se sincronizan completas. Al dibujarlas de nuevo pierden lo que trae
     * el original, como el lugar donde se sacaron.
     */
    private fun achicar(uri: Uri, maximo: Int): ByteArray {
        val b = if (Build.VERSION.SDK_INT >= 28) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(contentResolver, uri)) { d, info, _ ->
                val escala = minOf(1f, maximo.toFloat() / maxOf(info.size.width, info.size.height))
                d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                d.setTargetSize(
                    maxOf(1, (info.size.width * escala).toInt()), maxOf(1, (info.size.height * escala).toInt()))
            }
        } else {
            val medida = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, medida) }
            val mayor = maxOf(medida.outWidth, medida.outHeight)
            val o = BitmapFactory.Options().apply { inSampleSize = maxOf(1, mayor / maximo) }
            val b = contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, o) }!!
            val giro = contentResolver.openInputStream(uri)!!.use {
                when (android.media.ExifInterface(it).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)) {
                    3 -> 180f
                    6 -> 90f
                    8 -> 270f
                    else -> 0f
                }
            }
            val escala = minOf(1f, maximo.toFloat() / maxOf(b.width, b.height))
            Bitmap.createBitmap(b, 0, 0, b.width, b.height, Matrix().apply {
                postScale(escala, escala)
                postRotate(giro)
            }, true)
        }
        val salida = ByteArrayOutputStream()
        b.compress(Bitmap.CompressFormat.JPEG, 72, salida)
        return salida.toByteArray()
    }

    private companion object {
        const val CAMARA = 1
        const val GALERIA = 2
        const val SEMANA = 7
    }
}
