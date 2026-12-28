package cl.urcalab.pulga

import java.io.IOException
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
    /** Se muestra si el teléfono no pudo guardar, por ejemplo por falta de espacio. */
    var falla: String? = null

    /** Por dónde le llegan notificaciones a este teléfono, cuando ya se sabe. */
    @Volatile var destino: String? = null

    private val candado = Any()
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
        cambio(h)
        servicios.sincronizarPronto()
        return r
    }

    fun borrar(id: String) {
        val h = hogar ?: return
        val e = h.enlace
        if (e != null && h.persona(id) != null) e.porSacar += id
        h.borrar(id, ajustes.equipo, ahora())
        // Se deshizo antes de que saliera: no hay nada que contar.
        h.novedades = h.novedades.filter { it.id != "aviso-$id" }
        cambio(h)
        servicios.sincronizarPronto()
    }

    fun marcar(t: Tarea) {
        // Si se marca una tarea de otro día, queda a la hora en que tocaba.
        val inicio = if (t.cuando.dia() == ahora().dia()) ahora() else t.cuando
        guardar(
            Tipo.HECHO,
            datos(
                "clase" to t.rutina.clase.clave, "titulo" to t.rutina.titulo, "rutina" to t.rutina.id,
                "fecha" to t.cuando.dia().toString(), "inicio" to inicio, "persona" to yo?.id))
    }

    fun puedeDeshacer(h: Hecho) = puedo(Tipo.HECHO) || (h.persona != null && h.persona == yo?.id)

    // Paseo

    val paseo get() = ajustes.paseo?.takeIf { it.hogar == hogar?.id }

    fun empezarPaseo(rutina: Rutina? = null) {
        val h = hogar ?: return
        if (ajustes.paseo != null) return
        val inicio = ahora()
        ajustes.paseo = PaseoEnCurso(h.id, inicio, rutina?.id)
        guardarAjustes()
        servicios.paseoEmpezo(h.mascota?.nombre ?: "Tu mascota", inicio)
    }

    fun terminarPaseo(pipi: Boolean, popo: Boolean, nota: String?) {
        val p = paseo ?: return
        // Primero se guarda y después se cierra: si algo falla, no se pierde.
        guardar(
            Tipo.HECHO,
            datos(
                "clase" to Clase.PASEO.clave,
                "titulo" to (hogar!![p.rutina]?.texto("titulo") ?: "Paseo"), "rutina" to p.rutina,
                "fecha" to p.inicio.dia().toString(), "inicio" to p.inicio, "fin" to ahora(),
                "persona" to yo?.id, "pipi" to true.takeIf { pipi }, "popo" to true.takeIf { popo },
                "nota" to nota))
        descartarPaseo()
    }

    fun descartarPaseo() {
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
            val t = servicios.enPrincipal {
                val h = hogares.find { it.id == id }
                val e = h?.enlace
                if (h == null || e == null || !e.creada || e.fuera) null else Turno(h, e, h.porSubir(), h.novedades.takeLast(20))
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
                // Si lo quitaron del teléfono mientras tanto, no hay que revivirlo.
                if ((lote.isNotEmpty() || hasta != desde || t.novedades.isNotEmpty()) && t.h in hogares) cambio(t.h)
                repetidas.isNotEmpty() || (lote.isNotEmpty() && t.h.pendientes.isNotEmpty())
            }
            if (!r.json.optBoolean("mas") && !quedan) {
                sacarPendientes(t.h, t.e, red)
                return registrarDestino(t.h, t.e, red)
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
        servicios.enPrincipal {
            val previo = hogares.find { it.id == i.hogar }
            if (previo != null && previo.enlace?.fuera != true) {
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

    private fun intentar(accion: () -> Unit) {
        try { accion() } catch (_: IOException) {
            falla = "No se pudo guardar el último cambio. Revisa si queda espacio en el teléfono."
        }
    }
}
