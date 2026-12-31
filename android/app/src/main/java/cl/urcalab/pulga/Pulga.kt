package cl.urcalab.pulga

import java.io.File
import java.io.IOException
import java.security.GeneralSecurityException
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

/** Lo que la app le pide al teléfono. En las pruebas no hace nada. */
interface Servicios {
    /** Corre en el hilo principal y espera el resultado. */
    fun <T> enPrincipal(accion: () -> T): T = accion()
    /** Vuelve a programar los avisos y a dibujar la pantalla. */
    fun alCambiar() {}
    /** Hay algo nuevo por subir. */
    fun sincronizarPronto() {}
    fun enFondo(accion: () -> Unit) = accion()
    fun paseoEmpezo(nombre: String, inicio: Long) {}
    fun paseoTermino() {}
    /** Suena ahora en este teléfono. */
    fun avisar(n: Novedad) {}
}

enum class Conexion { AL_DIA, SIN_CONEXION, LLENO }

/**
 * Todo el estado de la app. Se lee y se cambia solo en el hilo principal; [sincronizar], [invitar]
 * y [entrar] usan la red y se llaman desde otro.
 */
class Pulga(
    private val almacen: Almacen,
    private val servicios: Servicios,
    private val red: Red,
    val ahora: () -> Long = System::currentTimeMillis,
) {
    val ajustes = almacen.leerAjustes()
    val hogares = almacen.leerHogares()
    var conexion = Conexion.AL_DIA
        private set
    /** El servidor no acepta más fotos de paseos. Las nuevas quedan en este teléfono. */
    var fotosLlenas = false
        private set
    /** Lo mismo con los videos, que tienen su propio espacio. */
    var videosLlenos = false
        private set
    /** Se muestra si el teléfono no pudo guardar, por ejemplo por falta de espacio. */
    var falla: String? = null

    /** Por dónde le llegan notificaciones a este teléfono, cuando ya se sabe. */
    @Volatile var destino: String? = null

    private val candado = Any()
    private val candadoVideos = Any()
    /** Para que reintentar una invitación con mala señal no la dé por usada. */
    private val tokens = HashMap<String, String>()

    init {
        // Si el teléfono se reinició a medio paseo, el cronómetro vuelve a salir.
        ajustes.paseo?.let { p ->
            hogares.find { it.id == p.hogar }
                ?.let { servicios.paseoEmpezo(it.mascota?.nombre ?: "Tu mascota", p.inicio) }
        }
    }

    val hogar get() = hogares.find { it.id == ajustes.hogarActivo } ?: hogares.firstOrNull()
    val yo get() = hogar?.let(::yoEn)
    fun yoEn(h: Hogar) = h.persona(ajustes.yo[h.id])
    val soyDueno get() = yo?.rol == Rol.DUENO
    fun puedo(tipo: String) = yo?.rol?.edita(tipo) == true

    // Hogares y personas

    fun crearHogar(mascota: JSONObject, miNombre: String, compartirFicha: Boolean = false) {
        val h = Hogar()
        h.guardar(Tipo.MASCOTA, mascota, equipo = ajustes.equipo, ahora = ahora())
        val yo = h.guardar(
            Tipo.PERSONA, datos("nombre" to miNombre, "rol" to Rol.DUENO.clave, "color" to 0),
            equipo = ajustes.equipo, ahora = ahora())
        sumar(h, yo.id)
        if (compartirFicha) compartirFicha(true)
    }

    /** La ficha sin nombres de la mascota activa. Apagarla la borra del servidor. */
    fun compartirFicha(si: Boolean) {
        val h = hogar ?: return
        val id = h.idFicha ?: return
        if (!soyDueno || si == (h.secretoFicha != null)) return
        if (si) guardar(Tipo.FICHA, datos("secreto" to Secreto.nuevo()), id) else borrar(id)
    }

    private fun sumar(h: Hogar, yo: String) {
        hogares.removeAll { it.id == h.id }
        hogares += h
        ajustes.hogarActivo = h.id
        ajustes.yo[h.id] = yo
        intentar { almacen.guardar(h) }
        guardarAjustes()
    }

    fun activar(h: Hogar) {
        ajustes.hogarActivo = h.id
        guardarAjustes()
    }

    /** Saca un hogar de este teléfono. Los demás conservan su copia. */
    fun olvidar(h: Hogar) {
        val e = h.enlace
        val yo = ajustes.yo[h.id]
        if (e != null && e.creada && yo != null) {
            // Si no hay señal no importa: este teléfono ya no guarda el token.
            servicios.enFondo {
                try { red.pedir("DELETE", "manadas/${h.id}/miembros/$yo", e.token, null) } catch (_: IOException) {}
            }
        }
        if (ajustes.paseo?.hogar == h.id) descartarPaseo()
        // Si no queda otro dueño que la mantenga, su ficha se borra del servidor.
        val hayOtro = e?.creada == true && h.personas.count { it.rol == Rol.DUENO } > 1
        ajustes.fichas.remove(h.id)?.let { if (!hayOtro) ajustes.fichasPorBorrar += it.secreto }
        hogares.remove(h)
        ajustes.yo.remove(h.id)
        if (ajustes.hogarActivo == h.id) ajustes.hogarActivo = hogares.firstOrNull()?.id
        almacen.borrar(h.id)
        guardarAjustes()
        if (ajustes.fichasPorBorrar.isNotEmpty()) servicios.sincronizarPronto()
    }

    // Datos

    /** Guarda en el hogar activo. Al editar conserva lo que no se toca; un nulo borra el campo. */
    fun guardar(tipo: String, cambios: JSONObject, id: String? = null): Registro? {
        val h = hogar ?: return null
        val antes = h[id]
        val r = h.guardar(tipo, cambios, id, ajustes.equipo, ahora())
        val yo = yoEn(h)
        if (h.enlace?.creada == true && yo != null) h.novedad(r, antes, yo, ahora())?.let(h::contar)
        val e = h.enlace
        if (tipo == Tipo.PERSONA && antes != null && e?.creada == true) {
            val rol = Persona(r).rol
            if (rol != Persona(antes).rol) e.porRol += r.id to rol.clave
        }
        cambio(h)
        servicios.sincronizarPronto()
        return r
    }

    fun borrar(id: String) {
        val h = hogar ?: return
        val e = h.enlace
        h.persona(id)?.let { p ->
            if (e != null) e.porSacar += id
            h.borrar(p.idCara, ajustes.equipo, ahora())
        }
        // Un cuidador no puede borrar la foto que otro sumó a su paseo; lo hará un dueño.
        h.fotosDe(id).filter(::puedeBorrar).forEach { quitar(it, h) }
        h.fotos.find { it.id == id }?.let { quitar(it, h) } ?: h.borrar(id, ajustes.equipo, ahora())
        // Se deshizo antes de que saliera: no hay nada que contar.
        h.novedades = h.novedades.filter { it.id != "aviso-$id" }
        cambio(h)
        servicios.sincronizarPronto()
    }

    /** Lo que queda al marcarla de un toque. Si es de otro día, a la hora en que tocaba. */
    fun detalles(t: Tarea) = Detalles(
        t.rutina.clase, if (t.cuando.dia() == ahora().dia()) ahora() else t.cuando, persona = yo?.id)

    fun marcar(t: Tarea, d: Detalles = detalles(t), fotos: List<Captura> = emptyList()) {
        val h = hogar ?: return
        hacer(t.rutina.titulo, t.rutina.id, d, guardarFotos(fotos.take(FotoHecho.MAXIMAS), h.id))
    }

    /** Guarda solo lo que cambió, para no pisar lo que otro teléfono haya corregido mientras tanto. */
    fun corregir(h: Hecho, d: Detalles) {
        // La desmarcaron en otro teléfono: no vuelve a aparecer.
        if (hogar?.get(h.id) == null) return
        val cambios = d.datos()
        for (k in cambios.keys().asSequence().toList()) {
            if (cambios[k] == (h.r.datos.opt(k) ?: JSONObject.NULL)) cambios.remove(k)
        }
        if (cambios.length() == 0) return
        if (d.clase != h.clase) cambios.put("titulo", tituloExtra(d.clase))
        guardar(Tipo.HECHO, cambios, h.id)
    }

    private fun hacer(titulo: String, rutina: String?, d: Detalles, fotos: List<String>) {
        val id = nuevoId()
        // Las fotos van antes para que la novedad las cuente.
        fotos.forEach { anotarFoto(it, id) }
        val datos = d.datos().put("titulo", titulo).put("fecha", d.inicio.dia().toString())
        if (rutina != null) datos.put("rutina", rutina)
        guardar(Tipo.HECHO, datos, id)
    }

    private fun tituloExtra(c: Clase) = if (c == Clase.OTRA) "Nota" else "${c.nombre} extra"

    fun puedeDeshacer(h: Hecho) = puedo(Tipo.HECHO) || (h.persona != null && h.persona == yo?.id)

    /** Algo que no es parte de la rutina. */
    fun anotar(clase: Clase, nota: String?, fotos: List<Captura>) {
        val h = hogar ?: return
        hacer(
            tituloExtra(clase), null, Detalles(clase, ahora(), persona = yo?.id, nota = nota ?: ""),
            guardarFotos(fotos.take(FotoHecho.MAXIMAS), h.id))
    }

    /** Saca la tarea de ese día. El horario no cambia. */
    fun quitar(t: Tarea) {
        val dia = t.cuando.dia()
        guardar(
            Tipo.QUITADA, datos("rutina" to t.rutina.id, "fecha" to dia.toString(), "persona" to yo?.id),
            Quitada.id(t.rutina.id, dia))
    }

    fun devolver(r: Rutina, dia: LocalDate) = borrar(Quitada.id(r.id, dia))

    // Fotos

    /** Cada quien la suya; los dueños, la de todos. Sin foto, la quita. */
    fun ponerFoto(jpg: String?, p: Persona) = poner(jpg, Tipo.CARA, p.idCara, datos("persona" to p.id))

    fun ponerFotoManada(jpg: String?) = poner(jpg, Tipo.MANADA, Hogar.FOTO_MANADA, JSONObject())

    private fun poner(jpg: String?, tipo: String, id: String, datos: JSONObject) {
        if (jpg == null) borrar(id) else guardar(tipo, datos.put("jpg", jpg), id)
    }

    fun puedeBorrar(f: FotoHecho) = puedo(Tipo.FOTO_HECHO) || (f.persona != null && f.persona == yo?.id)

    /** Suma fotos y videos a algo que ya se marcó. */
    fun agregarFotos(nuevas: List<Captura>, hecho: Hecho) {
        val h = hogar ?: return
        val caben = maxOf(0, FotoHecho.MAXIMAS - h.fotosDe(hecho.id).size)
        guardarFotos(nuevas.take(caben), h.id).forEach { anotarFoto(it, hecho.id) }
    }

    /** Las suma al paseo en curso. Quedan guardadas aunque se cierre la app. */
    fun agregarFotos(nuevas: List<Captura>) {
        val p = paseo ?: return
        val ids = guardarFotos(nuevas.take(maxOf(0, FotoHecho.MAXIMAS - p.fotos.size)), p.hogar)
        ajustes.paseo = p.copy(fotos = p.fotos + ids)
        guardarAjustes()
    }

    fun quitarFotoDelPaseo(id: String) {
        val p = paseo ?: return
        ajustes.paseo = p.copy(fotos = p.fotos - id)
        guardarAjustes()
        almacen.borrarFoto(id, p.hogar)
    }

    private fun guardarFotos(nuevas: List<Captura>, hogar: String) = nuevas.mapNotNull { c ->
        val id = nuevoId()
        val guardada = intentar {
            c.video?.let { almacen.guardarVideo(it, id, hogar) }
            almacen.guardarFoto(c.jpg, id, hogar)
        }
        if (!guardada) almacen.borrarFoto(id, hogar)
        id.takeIf { guardada }
    }

    private fun anotarFoto(id: String, hecho: String) {
        val forma = hogar?.let { almacen.foto(id, it.id) }?.let { proporcionDe(it) }
        guardar(Tipo.FOTO_HECHO, datos(
            "hecho" to hecho, "persona" to yo?.id, "proporcion" to forma, "video" to if (esVideo(id)) true else null), id)
    }

    /** Los del paseo en curso todavía no tienen registro. */
    fun esVideo(id: String): Boolean {
        val h = hogar ?: return false
        return h[id]?.let { FotoHecho(it).esVideo } ?: (almacen.video(id, h.id) != null)
    }

    /** Cambia qué parte se ve. La imagen no se toca ni se vuelve a subir. */
    fun encuadrar(id: String, jpg: ByteArray) {
        // La pueden haber borrado mientras se encuadraba.
        val f = FotoHecho(hogar?.get(id) ?: return)
        val r = recorteDe(jpg) ?: Recorte.ENTERA
        guardar(Tipo.FOTO_HECHO, datos(
            "encuadre" to r.texto, "proporcion" to proporcionDe(jpg, r), "puesta" to f.puesta.toString()), id)
    }

    private fun quitar(f: FotoHecho, h: Hogar) {
        // Puede que ahora sí quepan los que esperaban.
        if (f.esVideo) videosLlenos = false
        h.borrar(f.id, ajustes.equipo, ahora())
        // Aunque no haya alcanzado a subir: puede ir en camino.
        h.enlace?.let { it.fotosPorBorrar += f.id }
        almacen.borrarFoto(f.id, h.id)
    }

    /**
     * La imagen, de este teléfono o del servidor. Usa la red. Nulo si no hay señal o si quien la sacó
     * todavía no la sube.
     */
    fun foto(id: String): ByteArray? {
        val h = servicios.enPrincipal { hogar } ?: return null
        almacen.foto(id, h.id)?.let { return it }
        val e = h.enlace?.takeIf { it.creada } ?: return null
        val datos = try { red.bajar("manadas/${h.id}/fotos/$id", e.token) } catch (_: IOException) { null }
        val jpg = Cifrado(e.clave, h.id).abrirFoto(datos ?: return null, id) ?: return null
        servicios.enPrincipal {
            // Si la borraron mientras bajaba, no se guarda.
            if (h in hogares && h[id] != null) runCatching { almacen.guardarFoto(jpg, id, h.id, subida = true) }
        }
        return jpg
    }

    /** El archivo del video, de este teléfono o del servidor. Usa la red. Nulo por lo mismo que [foto]. */
    fun video(id: String): File? {
        val h = servicios.enPrincipal { hogar } ?: return null
        almacen.video(id, h.id)?.let { return it }
        val e = h.enlace?.takeIf { it.creada } ?: return null
        val (bajado, abierto) = temporal() to temporal()
        try {
            if (!red.bajar("manadas/${h.id}/fotos/${FotoHecho.delVideo(id)}", e.token, bajado)) return null
            Cifrado(e.clave, h.id).abrirVideo(bajado, abierto, id)
            servicios.enPrincipal {
                // Si lo borraron mientras bajaba, no se guarda.
                if (h in hogares && h[id] != null) almacen.guardarVideo(abierto, id, h.id, subido = true)
            }
            return almacen.video(id, h.id)
        } catch (_: IOException) {
            return null
        } catch (_: GeneralSecurityException) {
            return null
        } finally {
            bajado.delete()
            abierto.delete()
        }
    }

    // Paseo

    val paseo get() = ajustes.paseo?.takeIf { it.hogar == hogar?.id }

    /** Si no se dice cuál es, cuenta como el que tocaba a esta hora. */
    fun empezarPaseo(rutina: Rutina? = null) {
        val h = hogar ?: return
        if (ajustes.paseo != null) return
        val inicio = ahora()
        ajustes.paseo = PaseoEnCurso(h.id, inicio, (rutina ?: h.paseoQueToca(inicio))?.id)
        guardarAjustes()
        servicios.paseoEmpezo(h.mascota?.nombre ?: "Tu mascota", inicio)
    }

    fun terminarPaseo(pipi: Boolean, popo: Boolean, nota: String?) {
        val p = paseo ?: return
        // Primero se guarda y después se cierra: si algo falla, no se pierde.
        hacer(
            hogar!![p.rutina]?.texto("titulo") ?: "Paseo", p.rutina,
            Detalles(Clase.PASEO, p.inicio, ahora() - p.inicio, yo?.id, pipi, popo, nota ?: ""), p.fotos)
        cerrarPaseo()
    }

    fun descartarPaseo() {
        ajustes.paseo?.let { p -> p.fotos.forEach { almacen.borrarFoto(it, p.hogar) } }
        cerrarPaseo()
    }

    private fun cerrarPaseo() {
        ajustes.paseo = null
        guardarAjustes()
        servicios.paseoTermino()
    }

    // Sincronizar

    /**
     * Sube lo pendiente y trae lo nuevo. Sin señal no pasa nada: todo sigue guardado y se manda la
     * próxima vez.
     */
    fun sincronizar(red: Red = this.red) = synchronized(candado) {
        for (id in servicios.enPrincipal { hogares.map { it.id } }) {
            try {
                sincronizar(id, red)
            } catch (_: IOException) {
                conectado(Conexion.SIN_CONEXION)
            }
        }
        // Sin señal quedan para la próxima.
        try { mandarFichas(red) } catch (_: IOException) {}
    }

    private fun conectado(c: Conexion) = servicios.enPrincipal {
        if (conexion != c) {
            conexion = c
            servicios.alCambiar()
        }
    }

    private class Turno(val h: Hogar, val e: Enlace, val porSubir: List<Registro>, val novedades: List<Novedad>)

    private fun sincronizar(id: String, red: Red) {
        while (true) {
            cambiarRoles(id, red)
            val t = servicios.enPrincipal {
                val h = hogares.find { it.id == id }
                val e = h?.enlace
                if (h == null || e == null || !e.creada || e.fuera) null
                // Un rol que se cambió recién espera a que el servidor lo sepa.
                else Turno(h, e, h.porSubir().filter { it.id !in e.porRol }, h.novedades.takeLast(20))
            } ?: return
            val cifrado = Cifrado(t.e.clave, id)
            val lote = ArrayList<Registro>()
            val cambios = JSONArray()
            var bytes = 0
            for (r in t.porSubir) {
                val contenido = cifrado.cerrar(r)
                if (contenido.length > 1_500_000) continue
                bytes += contenido.length
                if (lote.size == 100 || (lote.isNotEmpty() && bytes > 3_000_000)) break
                lote += r
                cambios.put(datos("id" to r.id, "contenido" to contenido, "privado" to (r.tipo == Tipo.FOTO)))
            }
            val desde = t.e.hasta
            val avisos = JSONArray(t.novedades.filter { it.cuando + Novedad.DURA > ahora() }.map {
                datos("id" to it.id, "para" to it.para, "contenido" to cifrado.cerrar(it.registro))
            })
            val r = red.pedir("POST", "manadas/$id/sync", t.e.token, datos("desde" to desde, "cambios" to cambios, "avisos" to avisos))
            when (r.estado) {
                200 -> conectado(Conexion.AL_DIA)
                401 -> return servicios.enPrincipal {
                    t.e.fuera = true
                    cambio(t.h)
                }
                413 -> return conectado(Conexion.LLENO)
                else -> throw IOException("${r.estado}")
            }
            val llegaron = r.json.optJSONArray("registros").objetos().mapNotNull { j ->
                cifrado.abrir(j.getString("contenido"), j.getString("id"))
                    ?.let { Triple(it, j.getString("autor"), Rol.leer(j.getString("rol"))) }
            }
            val hasta = r.json.optLong("hasta", desde)
            val quedan = servicios.enPrincipal {
                t.h.subidos(lote)
                t.h.novedades -= t.novedades.toSet()
                val yo = yoEn(t.h)
                val repetidas = llegaron.mapNotNull { (registro, autor, rol) ->
                    val nuevo = t.h.fusionar(listOf(registro), autor, rol).nuevos > 0
                    if (nuevo && yo != null) t.h.repetida(registro, yo, ahora()) else null
                }
                repetidas.forEach { t.h.contar(it); servicios.avisar(it) }
                t.e.hasta = hasta
                val dentro = r.json.optJSONArray("dentro")?.textos() ?: t.e.dentro
                val entraron = dentro != t.e.dentro
                t.e.dentro = dentro
                // Si le cambiaron el rol, lo que ya no le toca ver sale de su teléfono.
                val olvido = r.json.optString("rol") == Rol.CUIDADOR.clave && t.h.olvidarPrivados()
                // Si lo quitaron del teléfono mientras tanto, no hay que revivirlo.
                if ((lote.isNotEmpty() || hasta != desde || t.novedades.isNotEmpty() || entraron || olvido) &&
                    t.h in hogares) cambio(t.h)
                repetidas.isNotEmpty() || (lote.isNotEmpty() && t.h.pendientes.isNotEmpty())
            }
            if (!r.json.optBoolean("mas") && !quedan) {
                sacarPendientes(t.h, t.e, red)
                registrarDestino(t.h, t.e, red)
                return sincronizarFotos(t.h, t.e, red)
            }
        }
    }

    /** Sube las fotos que faltan y borra del servidor las que se quitaron. */
    private fun sincronizarFotos(h: Hogar, e: Enlace, red: Red) {
        val porSubir = servicios.enPrincipal {
            if (h !in hogares) return@enPrincipal emptyList()
            val sueltas = if (yoEn(h)?.rol == Rol.DUENO) h.fotosSueltas else emptyList()
            if (sueltas.isNotEmpty()) {
                sueltas.forEach { quitar(it, h) }
                cambio(h)
                servicios.sincronizarPronto()
            }
            // Las que quitó otra persona salen también de este teléfono.
            val vivas = h.fotos.map { it.id }.toSet()
            val sirven = vivas + ajustes.paseo?.fotos.orEmpty()
            almacen.fotosGuardadas(h.id).filter { it !in sirven }.forEach { almacen.borrarFoto(it, h.id) }
            // Las del paseo en curso esperan a que termine.
            almacen.fotosSinSubir(h.id).filter { it in vivas }
        }
        val cifrado = Cifrado(e.clave, h.id)
        var llenas = false
        for (id in porSubir) {
            val jpg = almacen.foto(id, h.id) ?: continue
            val r = red.subir("manadas/${h.id}/fotos/$id", e.token, cifrado.cerrarFoto(jpg, id))
            // Muchas seguidas: el resto va en la próxima vuelta.
            if (r.estado == 429) return
            if (r.estado != 200 && r.estado != 413) throw IOException("${r.estado}")
            llenas = r.estado == 413
            if (llenas) break
            servicios.enPrincipal {
                // Si la quitaron mientras subía, ya está anotada para borrarse.
                if (h in hogares && h[id] != null) {
                    almacen.guardarFoto(jpg, id, h.id, subida = true)
                    almacen.fotoSubida(id, h.id)
                }
            }
        }
        if (llenas != fotosLlenas) servicios.enPrincipal {
            fotosLlenas = llenas
            servicios.alCambiar()
        }
        while (true) {
            val id = servicios.enPrincipal { e.fotosPorBorrar.firstOrNull() } ?: return
            val r = red.pedir("DELETE", "manadas/${h.id}/fotos/$id", e.token, null)
            if (r.estado != 200 && r.estado != 403) throw IOException("${r.estado}")
            servicios.enPrincipal {
                e.fotosPorBorrar -= id
                if (h in hogares) cambio(h)
            }
        }
    }

    /** Aparte de lo demás: un video tarda, y mientras tanto lo que se marca tiene que llegar igual. */
    fun subirVideos(red: Red = this.red) = synchronized(candadoVideos) {
        for (id in servicios.enPrincipal { hogares.map { it.id } }) {
            // Sin señal quedan para la próxima.
            try { while (subirVideo(id, red)) {} } catch (_: IOException) {}
        }
    }

    fun faltanVideos() = servicios.enPrincipal { hogares.any { videoPorSubir(it.id) != null } }

    private fun videoPorSubir(id: String): Triple<Hogar, Enlace, String>? {
        val h = hogares.find { it.id == id } ?: return null
        val e = h.enlace
        if (videosLlenos || e == null || !e.creada || e.fuera) return null
        // Los del paseo en curso esperan a que termine.
        return almacen.videosSinSubir(id).firstOrNull { h[it] != null }?.let { Triple(h, e, it) }
    }

    /** Falso si no queda ninguno, o si hay que dejarlo para la próxima vuelta. */
    private fun subirVideo(id: String, red: Red): Boolean {
        val (h, e, video) = servicios.enPrincipal { videoPorSubir(id) } ?: return false
        val abierto = almacen.video(video, id) ?: return false
        val cerrado = temporal()
        val estado = try {
            Cifrado(e.clave, id).cerrarVideo(abierto, cerrado, video)
            red.subir("manadas/$id/fotos/${FotoHecho.delVideo(video)}", e.token, cerrado).estado
        } finally {
            cerrado.delete()
        }
        // No se insiste: mandarlo entero cada vez para nada gasta datos.
        if (estado == 413) servicios.enPrincipal {
            videosLlenos = true
            servicios.alCambiar()
        }
        if (estado != 200) return false
        servicios.enPrincipal {
            if (h !in hogares) return@enPrincipal
            if (h[video] != null) return@enPrincipal almacen.guardarVideo(abierto, video, id, subido = true)
            // Lo quitaron mientras subía, quizás desde otro teléfono: que no quede en el servidor.
            e.fotosPorBorrar += video
            cambio(h)
            servicios.sincronizarPronto()
        }
        return true
    }

    /**
     * Va antes que los datos: si la persona se entera primero por ellos, lo que haga mientras tanto
     * llega con su rol anterior y los demás teléfonos no se lo aceptan.
     */
    private fun cambiarRoles(id: String, red: Red) {
        while (true) {
            val (h, e, cambio) = servicios.enPrincipal {
                val h = hogares.find { it.id == id }
                val e = h?.enlace?.takeIf { it.creada && !it.fuera }
                e?.porRol?.entries?.firstOrNull()?.let { Triple(h, e, it.key to it.value) }
            } ?: return
            val (persona, rol) = cambio
            val r = red.pedir("POST", "manadas/$id/miembros/$persona", e.token, datos("rol" to rol))
            // Lo sacaron de la manada: se entera al pedir los datos.
            if (r.estado == 401) return
            if (r.estado != 200 && r.estado != 403) throw IOException("${r.estado}")
            servicios.enPrincipal {
                if (e.porRol[persona] == rol) e.porRol -= persona
                if (h in hogares) cambio(h)
            }
        }
    }

    private fun sacarPendientes(h: Hogar, e: Enlace, red: Red) {
        while (true) {
            val persona = servicios.enPrincipal { e.porSacar.firstOrNull() } ?: return
            val r = red.pedir("DELETE", "manadas/${h.id}/miembros/$persona", e.token, null)
            if (r.estado != 200 && r.estado != 403) throw IOException("${r.estado}")
            servicios.enPrincipal {
                e.porSacar -= persona
                cambio(h)
            }
        }
    }

    /** Le dice al servidor a dónde mandar las notificaciones de esta manada. */
    private fun registrarDestino(h: Hogar, e: Enlace, red: Red) {
        val d = destino ?: return
        if (servicios.enPrincipal { e.push } == d) return
        val r = red.pedir(
            "POST", "manadas/${h.id}/telefono", e.token, datos("plataforma" to "android", "destino" to d))
        if (r.estado == 200) servicios.enPrincipal {
            e.push = d
            if (h in hogares) cambio(h)
        }
    }

    /**
     * Manda las fichas que cambiaron y borra las que se apagaron. Solo desde los teléfonos de los
     * dueños.
     */
    private fun mandarFichas(red: Red) {
        val nuevas = servicios.enPrincipal {
            hogares.filter { yoEn(it)?.rol == Rol.DUENO && it.enlace?.fuera != true }.mapNotNull { h ->
                val secreto = h.secretoFicha
                val previa = ajustes.fichas[h.id]
                if (previa != null && previa.secreto != secreto) {
                    ajustes.fichas.remove(h.id)
                    ajustes.fichasPorBorrar += previa.secreto
                    guardarAjustes()
                }
                val ficha = secreto?.let { h.ficha() } ?: return@mapNotNull null
                Triple(h, ficha, FichaEnviada(secreto, "$ficha")).takeIf { it.third != previa }
            }
        }
        for ((h, ficha, nueva) in nuevas) {
            if (red.pedir("PUT", "fichas", nueva.secreto, ficha).estado != 200) throw IOException()
            servicios.enPrincipal {
                // Si la quitaron mientras se mandaba, queda anotada para borrarse.
                if (h in hogares) ajustes.fichas[h.id] = nueva else ajustes.fichasPorBorrar += nueva.secreto
                guardarAjustes()
            }
        }
        for (secreto in servicios.enPrincipal { ajustes.fichasPorBorrar }) {
            if (red.pedir("DELETE", "fichas", secreto, null).estado != 200) throw IOException()
            servicios.enPrincipal {
                ajustes.fichasPorBorrar -= secreto
                guardarAjustes()
            }
        }
    }

    /** Un enlace para que [p] entre a la manada. Sirve una vez y dura siete días. */
    fun invitar(p: Persona): Invitacion = conRed {
        val (h, yo) = servicios.enPrincipal {
            val h = hogar!!
            if (h.enlace == null) {
                h.enlace = Enlace()
                cambio(h)
            }
            h to yo!!
        }
        val e = h.enlace!!
        if (!e.creada) {
            exigir(red.pedir("POST", "manadas/${h.id}", e.token, datos("persona" to yo.id)))
            servicios.enPrincipal {
                e.creada = true
                cambio(h)
            }
        }
        // Primero los datos: quien entra tiene que encontrar algo.
        sincronizar()
        when (servicios.enPrincipal { conexion }) {
            Conexion.AL_DIA -> {}
            Conexion.LLENO -> throw Problema(
                "No queda espacio para sincronizar. Borra fotos antiguas de la ficha.")
            Conexion.SIN_CONEXION -> throw Problema(SIN_CONEXION)
        }
        val codigo = Secreto.nuevo()
        exigir(
            red.pedir(
                "POST", "manadas/${h.id}/invitaciones", e.token,
                datos("codigo" to codigo, "persona" to p.id, "rol" to p.rol.clave)))
        Invitacion(h.id, codigo, e.clave)
    }

    /** Entra a una manada con el enlace que mandó un dueño. */
    fun entrar(i: Invitacion): Unit = conRed {
        fun previo() = hogares.find { it.id == i.hogar && it.enlace?.fuera != true }
        // Quizás lo sacaron para invitarlo de nuevo y este teléfono todavía no lo sabe.
        if (servicios.enPrincipal { previo() } != null) sincronizar()
        servicios.enPrincipal {
            previo()?.let { previo ->
                val m = previo.mascota?.nombre ?: "esta mascota"
                throw Problema("Ya estás en la manada de $m. Si el enlace es para otra persona, ábrelo en su teléfono.")
            }
        }
        val token = synchronized(tokens) { tokens.getOrPut(i.codigo) { Secreto.nuevo() } }
        val r = red.pedir("POST", "manadas/${i.hogar}/entrar", token, datos("codigo" to i.codigo))
        if (r.estado == 410) {
            throw Problema("Esta invitación ya se usó o venció. Pide que te manden otra.")
        }
        exigir(r)
        // Lo que había de antes se vuelve a traer completo.
        servicios.enPrincipal {
            sumar(Hogar(i.hogar, enlace = Enlace(token, i.clave, creada = true)), r.json.getString("persona"))
        }
        sincronizar()
        // Con los datos ya aquí, los dueños se enteran de quién entró.
        servicios.enPrincipal {
            hogares.find { it.id == i.hogar }?.let { h ->
                yoEn(h)?.let { h.contar(h.entro(it, ahora())) }
                cambio(h)
            }
        }
        sincronizar()
    }

    private fun <T> conRed(accion: () -> T): T =
        try { accion() } catch (_: IOException) { throw Problema(SIN_CONEXION) }

    private fun exigir(r: Respuesta) {
        if (r.estado == 200) return
        throw Problema(
            if (r.estado == 429 || r.estado >= 500)
                "El servidor no pudo responder. Intenta de nuevo en un minuto."
            else "No se pudo completar. Actualiza Pulga e intenta de nuevo.")
    }

    // Interno

    private fun cambio(h: Hogar) {
        intentar { almacen.guardar(h) }
        servicios.alCambiar()
    }

    private fun guardarAjustes() {
        intentar { almacen.guardar(ajustes) }
        servicios.alCambiar()
    }

    private fun intentar(accion: () -> Unit) = try {
        accion()
        true
    } catch (_: IOException) {
        falla = "No se pudo guardar el último cambio. Revisa si queda espacio en el teléfono."
        false
    }
}
