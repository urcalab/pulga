package cl.urcalab.pulga

import java.io.File
import java.nio.file.Files
import java.util.Base64
import org.junit.Assert.*
import org.junit.Test

/** Teléfonos completos que se sincronizan, como en la vida real. */
class TelefonosTest {
    private var ahora = hora(7)
    private val servidor = ServidorDeMentira()

    private class Mudos : Servicios {
        var enPaseo = false
        override fun paseoEmpezo(nombre: String, inicio: Long) { enPaseo = true }
        override fun paseoTermino() { enPaseo = false }
        val sonaron = ArrayList<String>()
        override fun avisar(n: Novedad) { sonaron += "${n.titulo} | ${n.cuerpo}" }
    }

    private fun carpeta(): File = Files.createTempDirectory("pulga").toFile().also { it.deleteOnExit() }
    private fun telefono(c: File = carpeta(), s: Servicios = Mudos()) = Pulga(Almacen(c), s, servidor) { ahora }

    private fun sumar(nombre: String, rol: Rol, de: Pulga, a: Pulga) {
        val r = de.guardar(Tipo.PERSONA, datos("nombre" to nombre, "rol" to rol.clave))!!
        a.entrar(Invitacion.leer(de.invitar(Persona(r)).url)!!)
    }

    private val leo = telefono()
    private val ema = telefono()
    private val cami = telefono()

    private fun manada() {
        leo.crearHogar(datos("nombre" to "Luna"), "Leo")
        leo.guardar(Tipo.RUTINA, datos("clase" to "comida", "titulo" to "Desayuno", "hora" to "08:00"))
        sumar("Ema", Rol.DUENO, leo, ema)
        sumar("Cami", Rol.CUIDADOR, leo, cami)
    }

    private fun falla(texto: String, accion: () -> Unit) {
        val e = assertThrows(Problema::class.java) { accion() }
        assertTrue(e.message, texto in e.message)
    }

    // Fotos

    private val jpg = byteArrayOf(-1, -40, 1, 2, 3)
    private val otra = byteArrayOf(9)

    private fun pasear(p: Pulga, vararg fotos: ByteArray): Hecho {
        p.empezarPaseo()
        p.agregarFotos(fotos.toList())
        ahora += 20 * MINUTO
        p.terminarPaseo(pipi = false, popo = false, nota = null)
        return p.hogar!!.hechos[0]
    }
    private fun Pulga.ids(h: Hecho) = hogar!!.fotosDe(h.id).map { it.id }

    @Test fun encuadrarUnaFotoLeLlegaALosDemasSinSubirlaDeNuevo() {
        manada()
        val paseo = pasear(cami, jpg, otra)
        cami.sincronizar()
        salieron()
        val ids = cami.ids(paseo)
        val subida = servidor.fotos[ids[0]]!!.second
        ahora += 5 * MINUTO
        val r = Recorte(1, Zona(0f, 0.25f, 1f, 0.5f))
        cami.encuadrar(ids[0], conRecorte(jpg, r))
        cami.sincronizar()
        leo.sincronizar()
        val suyas = leo.hogar!!.fotosDe(paseo.id)
        // Sigue en el mismo lugar.
        assertEquals(ids, suyas.map { it.id })
        assertEquals(listOf(r, null), suyas.map { it.recorte })
        assertEquals(cami.yo?.id, suyas[0].persona)
        assertArrayEquals(subida, servidor.fotos[ids[0]]!!.second)
        assertEquals(emptyList<String>(), salieron())
        // Si la borraron mientras la encuadraba, no vuelve.
        leo.borrar(ids[1])
        leo.encuadrar(ids[1], jpg)
        assertEquals(listOf(ids[0]), leo.ids(paseo))
    }

    @Test fun lasFotosDelPaseoLleganCifradasALosDemas() {
        manada()
        salieron()
        servidor.sinSenal = true
        val paseo = pasear(cami, jpg, otra)
        cami.sincronizar()
        // Sin señal se ven igual en su teléfono.
        val ids = cami.ids(paseo)
        assertEquals(2, ids.size)
        assertNotNull(cami.foto(ids[0]))
        servidor.sinSenal = false
        cami.sincronizar()
        assertEquals(listOf("duenos: Cami paseó a Luna | 20 min · 2 fotos"), salieron())
        assertEquals(ids.toSet(), servidor.fotos.keys.toSet())
        assertTrue(servidor.fotos.values.none { it.second.contentEquals(jpg) || it.second.contentEquals(otra) })

        leo.sincronizar()
        assertEquals("07:00 · Cami · 20 min", leo.hogar!!.detalle(leo.hogar!!.hechos[0]))
        assertEquals(setOf(jpg.toList(), otra.toList()), ids.map { leo.foto(it)!!.toList() }.toSet())
        // Ya vistas, no necesitan señal. La que no se abrió, sí.
        servidor.sinSenal = true
        assertNotNull(leo.foto(ids[0]))
        assertNull(ema.foto(ids[0]))
    }

    @Test fun todoLoQueSeAnotaPuedeLlevarFotos() {
        manada()
        salieron()
        ahora = hora(8, 5)
        cami.marcarDesayuno()
        val desayuno = cami.hogar!!.hechos[0]
        cami.agregarFotos(listOf(jpg), desayuno)
        ahora = hora(8, 15)
        cami.anotar(Clase.OTRA, "Vomitó", listOf(jpg, otra).map { Captura(it) })
        cami.sincronizar()
        assertEquals(
            listOf(
                "duenos: Desayuno de Luna | Cami lo marcó a las 08:05.",
                "duenos: Cami anotó algo de Luna | Nota · 2 fotos · Vomitó"), salieron())
        leo.sincronizar()
        val nota = leo.hogar!!.hechos.first { it.rutina == null }
        assertEquals(1, leo.ids(desayuno).size)
        assertEquals(2, leo.ids(nota).size)
        assertTrue(leo.foto(leo.ids(desayuno)[0])!!.contentEquals(jpg))
        leo.borrar(nota.id)
        leo.sincronizar()
        assertEquals(1, servidor.fotos.size)
    }

    @Test fun loMarcadoSeCorrigeYLesLlegaATodos() {
        manada()
        ahora = hora(8, 5)
        cami.marcarDesayuno()
        listOf(cami, ema, leo).forEach { it.sincronizar() }
        salieron()

        // Leo abre el desayuno y, antes de que guarde, llega lo que escribió Cami.
        val visto = leo.hogar!!.hechos[0]
        cami.corregir(cami.hogar!!.hechos[0], Detalles(visto).copy(nota = " Comió la mitad "))
        listOf(cami, leo).forEach { it.sincronizar() }
        assertEquals(listOf("duenos: Cami anotó algo de Luna | Desayuno · Comió la mitad"), salieron())
        val deLeo = Detalles(visto).conHora("07:50").copy(persona = ema.yo!!.id)
        leo.corregir(visto, deLeo)
        listOf(leo, ema, cami).forEach { it.sincronizar() }
        // Corregir la hora o quién fue no es noticia.
        assertEquals(emptyList<String>(), salieron())
        for (p in listOf(leo, ema, cami)) {
            assertEquals(listOf("07:50 · Ema · Comió la mitad"), p.hogar!!.hechos.map(p.hogar!!::detalle))
            assertEquals(EstadoTarea.HECHO, p.hogar!!.tareas(ahora.dia(), ahora)[0].estado)
        }
        // Ya no es de Cami.
        assertFalse(cami.puedeDeshacer(cami.hogar!!.hechos[0]))
        assertTrue(leo.puedeDeshacer(leo.hogar!!.hechos[0]))

        // Guardar sin cambios no escribe nada.
        val igual = leo.hogar!!.hechos[0]
        leo.corregir(igual, Detalles(igual))
        assertTrue(leo.hogar!!.pendientes.isEmpty())

        // Si lo desmarcan mientras alguien lo corrige, no vuelve a aparecer.
        leo.borrar(igual.id)
        listOf(leo, ema).forEach { it.sincronizar() }
        ema.corregir(igual, deLeo)
        assertEquals(0, ema.hogar!!.hechos.size)
    }

    @Test fun sePuedeMarcarConSusDatos() {
        manada()
        salieron()
        ahora = hora(9)
        val tarea = leo.hogar!!.tareas(ahora.dia(), ahora)[0]
        val d = leo.detalles(tarea).conHora("08:10").copy(persona = ema.yo!!.id, nota = "Con calma")
        leo.marcar(tarea, d, listOf(Captura(jpg)))
        leo.sincronizar()
        assertEquals(listOf("duenos: Leo anotó algo de Luna | Desayuno · 1 foto · Con calma"), salieron())
        assertEquals("08:10 · Ema · Con calma", leo.hogar!!.detalle(leo.hogar!!.hechos[0]))
    }

    @Test fun unPaseoSeCorrigeSinPerderCuantoDuro() {
        manada()
        leo.empezarPaseo()
        ahora += 20 * MINUTO + 10_000
        leo.terminarPaseo(pipi = true, popo = false, nota = null)
        fun paseo() = leo.hogar!!.hechos[0]
        fun detalle() = leo.hogar!!.detalle(paseo())
        fun corregir(cambiar: Detalles.() -> Detalles) = leo.corregir(paseo(), Detalles(paseo()).cambiar())
        // Escribir los mismos minutos no pierde los segundos.
        corregir { conMinutos(20) }
        assertEquals(1_210_000L, paseo().duracion)
        corregir { conHora("06:30").copy(popo = true) }
        assertEquals("06:30 · Leo · 20 min · pipí · popó", detalle())
        corregir { conMinutos(45) }
        assertEquals("06:30 · Leo · 45 min · pipí · popó", detalle())
        // Si al final no era un paseo, no quedan sus datos.
        corregir { copy(clase = Clase.OTRA) }
        assertEquals("Nota", paseo().titulo)
        assertEquals("06:30 · Leo", detalle())
        corregir { copy(clase = Clase.PASEO).conMinutos(null) }
        assertEquals("Paseo extra", paseo().titulo)
        assertEquals("06:30 · Leo", detalle())
    }

    @Test fun loQueNoVaLoSabenTodosYSePuedeDevolver() {
        manada()
        salieron()
        ahora = hora(7)
        fun cuantas() = listOf(leo, ema, cami).map { it.hogar!!.tareas(ahora.dia(), ahora).size }
        fun quitar(p: Pulga, dia: java.time.LocalDate = ahora.dia()) = p.quitar(p.hogar!!.tareas(dia, ahora)[0])
        assertFalse(cami.puedo(Tipo.QUITADA))
        quitar(leo)
        // A la vez, desde otro teléfono.
        quitar(ema)
        leo.sincronizar()
        assertEquals(listOf("todos: Desayuno de Luna: hoy no va | Lo quitó Leo."), salieron())
        listOf(ema, cami, leo).forEach { it.sincronizar() }
        salieron()
        assertEquals(listOf(0, 0, 0), cuantas())

        ema.devolver(ema.hogar!!.quitadas(ahora.dia())[0], ahora.dia())
        listOf(ema, cami, leo).forEach { it.sincronizar() }
        assertEquals(listOf(1, 1, 1), cuantas())
        // Corregir un día que ya pasó no es noticia.
        ahora = hora(7, dia = 29)
        quitar(leo, ahora.dia().minusDays(1))
        leo.sincronizar()
        assertEquals(emptyList<String>(), salieron())
        // Si se arrepiente antes de que salga, no se cuenta.
        quitar(leo)
        leo.devolver(leo.hogar!!.quitadas(ahora.dia())[0], ahora.dia())
        leo.sincronizar()
        assertEquals(emptyList<String>(), salieron())
    }

    // Videos

    /** Más de un trozo, para que no baste con el primero. */
    private val video = ByteArray(2_500_000) { (it / 7).toByte() }
    private fun captura() = Captura(jpg, archivo(video))
    private fun Pulga.subir() { sincronizar(); subirVideos() }
    private fun videosArriba() = servidor.fotos.keys.count { it.endsWith("-video") }

    @Test fun unVideoLlegaCifradoALosDemas() {
        manada()
        salieron()
        cami.empezarPaseo()
        val origen = captura()
        cami.agregarFotos(listOf(origen, Captura(otra)))
        // No queda una copia dando vueltas, y se puede ver antes de terminar el paseo.
        assertFalse(origen.video!!.exists())
        assertEquals(listOf(true, false), cami.paseo!!.fotos.map(cami::esVideo))
        cami.subir()
        assertEquals(0, servidor.fotos.size)
        cami.terminarPaseo(pipi = false, popo = false, nota = null)
        cami.sincronizar()
        assertEquals(listOf("duenos: Cami paseó a Luna | 1 foto y 1 video"), salieron())
        leo.sincronizar()
        val (suyo, foto) = leo.ids(leo.hogar!!.hechos[0]).sortedByDescending(leo::esVideo)
        assertEquals(listOf(true, false), listOf(suyo, foto).map(leo::esVideo))
        cami.subirVideos()
        assertEquals(setOf(suyo, foto, "$suyo-video"), servidor.fotos.keys.toSet())
        assertEquals(video.size + 3 * 28, servidor.fotos["$suyo-video"]!!.second.size)
        assertArrayEquals(video, leo.video(suyo)!!.readBytes())
        // Ya visto, no necesita señal. Y el de quien lo grabó sigue en su teléfono.
        servidor.sinSenal = true
        for (p in listOf(leo, cami)) assertArrayEquals(video, p.video(suyo)!!.readBytes())
        assertNull(ema.video(suyo))
    }

    @Test fun loQueSeMarcaNoEsperaAlVideo() {
        manada()
        leo.anotar(Clase.OTRA, null, listOf(captura()))
        leo.sincronizar()
        var llego = false
        servidor.alSubir = {
            // A medio subir, algo nuevo sale igual.
            leo.anotar(Clase.COMIDA, null, emptyList())
            leo.sincronizar()
            ema.sincronizar()
            llego = ema.hogar!!.hechos.size == 2
        }
        leo.subirVideos()
        assertTrue(llego)
    }

    @Test fun alBorrarUnVideoSeBorraEnTodasPartes() {
        manada()
        cami.anotar(Clase.OTRA, null, listOf(captura()))
        cami.subir()
        assertEquals(2, servidor.fotos.size)
        ema.sincronizar()
        val id = ema.hogar!!.fotos[0].id
        assertNotNull(ema.video(id))
        cami.borrar(id)
        cami.sincronizar()
        ema.sincronizar()
        assertEquals(0, servidor.fotos.size)
        for (p in listOf(cami, ema)) assertNull(p.video(id))
    }

    @Test fun unVideoQueOtroBorraMientrasSubiaNoQuedaEnElServidor() {
        manada()
        cami.anotar(Clase.OTRA, null, listOf(captura()))
        val id = cami.hogar!!.fotos[0].id
        cami.sincronizar()
        servidor.alSubir = {
            leo.sincronizar()
            leo.borrar(id)
            leo.sincronizar()
            cami.sincronizar()
            // Lo que estaba en camino alcanza a llegar después de que lo borraran.
            servidor.fotos["$id-video"] = "cami" to byteArrayOf(1)
        }
        cami.subirVideos()
        assertEquals(setOf("$id-video"), servidor.fotos.keys.toSet())
        servidor.fotos["$id-video"] = cami.yo!!.id to byteArrayOf(1)
        cami.sincronizar()
        assertEquals(0, servidor.fotos.size)
    }

    @Test fun sinEspacioParaVideosNoInsisteHastaQueSeBorreUno() {
        manada()
        leo.anotar(Clase.OTRA, null, listOf(captura()))
        leo.subir()
        leo.anotar(Clase.COMIDA, null, listOf(captura()))
        servidor.sinSenal = true
        leo.subir()
        assertFalse(leo.videosLlenos)
        servidor.sinSenal = false
        servidor.sinEspacio = true
        leo.subir()
        assertTrue(leo.videosLlenos)
        assertEquals(Conexion.AL_DIA, leo.conexion)
        servidor.sinEspacio = false
        leo.subir()
        assertEquals(1, videosArriba())
        leo.borrar(leo.hogar!!.fotos[0].id)
        leo.subir()
        assertFalse(leo.videosLlenos)
        assertEquals(1, videosArriba())
        assertEquals(2, servidor.fotos.size)
    }

    @Test fun descartarElPaseoBorraSusVideos() {
        val c = carpeta()
        val otro = telefono(c)
        otro.crearHogar(datos("nombre" to "Luna"), "Leo")
        otro.empezarPaseo()
        otro.agregarFotos(listOf(captura(), captura()))
        val a = Almacen(c)
        val h = otro.hogar!!.id
        val ids = otro.paseo!!.fotos
        assertEquals(ids.sorted(), a.fotosGuardadas(h).sorted())
        otro.quitarFotoDelPaseo(ids[0])
        assertEquals(listOf(false, true), ids.map { a.video(it, h) != null })
        otro.descartarPaseo()
        assertNull(a.video(ids[1], h))
    }

    @Test fun dosPersonasSumanFotosAlMismoPaseoSinPisarse() {
        manada()
        val paseo = pasear(leo)
        leo.sincronizar()
        ema.sincronizar()
        leo.agregarFotos(listOf(jpg), paseo)
        ema.agregarFotos(listOf(jpg), paseo)
        leo.sincronizar()
        ema.sincronizar()
        leo.sincronizar()
        assertEquals(2, leo.ids(paseo).size)
        assertEquals(2, ema.ids(paseo).size)
        // No más de las que caben.
        leo.agregarFotos(List(20) { jpg }, paseo)
        assertEquals(FotoHecho.MAXIMAS, leo.ids(paseo).size)
    }

    @Test fun alBorrarUnaFotoOElPaseoSeBorraEnTodasPartes() {
        manada()
        val paseo = pasear(cami, jpg, jpg)
        cami.sincronizar()
        ema.sincronizar()
        val ids = ema.ids(paseo)
        ids.forEach { ema.foto(it) }
        cami.borrar(ids[0])
        cami.sincronizar()
        ema.sincronizar()
        assertEquals(setOf(ids[1]), servidor.fotos.keys.toSet())
        assertNull(ema.foto(ids[0]))

        // Ema sumó una al paseo de Cami: al desmarcarlo Cami no puede borrarla, y lo hace un dueño.
        ema.agregarFotos(listOf(jpg), paseo)
        ema.sincronizar()
        cami.sincronizar()
        assertEquals(2, cami.ids(paseo).size)
        cami.borrar(paseo.id)
        cami.sincronizar()
        assertEquals(1, servidor.fotos.size)
        leo.sincronizar()
        assertEquals(0, servidor.fotos.size)
        leo.sincronizar()
        ema.sincronizar()
        assertTrue(ema.hogar!!.fotos.isEmpty())
    }

    @Test fun unaFotoBorradaMientrasSubiaNoQuedaEnElServidor() {
        manada()
        val id = leo.ids(pasear(leo, jpg))[0]
        servidor.alSubir = { leo.borrar(id) }
        leo.sincronizar()
        assertEquals(0, servidor.fotos.size)
        assertNull(leo.foto(id))
    }

    @Test fun lasFotosNoSalenDelTelefonoSinManadaYSubenAlInvitar() {
        leo.crearHogar(datos("nombre" to "Luna"), "Leo")
        pasear(leo, jpg)
        leo.sincronizar()
        assertEquals(0, servidor.fotos.size)
        sumar("Ema", Rol.DUENO, leo, ema)
        assertEquals(1, servidor.fotos.size)
    }

    @Test fun elPaseoEnCursoGuardaSusFotosYDescartarloLasBorra() {
        val c = carpeta()
        telefono(c).run {
            crearHogar(datos("nombre" to "Luna"), "Leo")
            empezarPaseo()
            agregarFotos(listOf(jpg, jpg))
        }
        // Se cerró la app a medio paseo.
        val otro = telefono(c)
        val guardadas = { Almacen(c).fotosGuardadas(otro.hogar!!.id) }
        val ids = otro.paseo!!.fotos
        assertEquals(2, ids.size)
        otro.quitarFotoDelPaseo(ids[0])
        assertEquals(listOf(ids[1]), guardadas())
        otro.descartarPaseo()
        assertTrue(guardadas().isEmpty())
    }

    @Test fun sinEspacioLasFotosEsperanYLoDemasSigue() {
        manada()
        servidor.sinEspacio = true
        val paseo = pasear(leo, jpg)
        leo.sincronizar()
        assertTrue(leo.fotosLlenas)
        assertEquals(Conexion.AL_DIA, leo.conexion)
        ema.sincronizar()
        assertEquals(paseo.id, ema.hogar!!.hechos[0].id)
        servidor.sinEspacio = false
        leo.sincronizar()
        assertFalse(leo.fotosLlenas)
        assertEquals(1, servidor.fotos.size)
    }

    @Test fun seSabeQuienYaEntro() {
        manada()
        leo.sincronizar()
        fun fuera(p: Pulga) = p.hogar!!.personas.filter { !p.hogar!!.estaDentro(it) }.map { it.nombre }
        assertEquals(emptyList<String>(), fuera(leo))
        val vale = leo.guardar(Tipo.PERSONA, datos("nombre" to "Vale", "rol" to "veterinaria"))!!
        leo.invitar(Persona(vale))
        ema.sincronizar()
        assertEquals(listOf("Vale"), fuera(leo))
        assertEquals(listOf("Vale"), fuera(ema))
        // Quien quitó la mascota de su teléfono necesita otra invitación.
        servidor.miembros.values.removeIf { it.second == "cuidador" }
        leo.sincronizar()
        assertEquals(listOf("Cami", "Vale"), fuera(leo))
    }

    // Novedades

    /** Lo que salió hacia los demás, como lo lee uno de sus teléfonos. */
    private fun salieron(): List<String> {
        val c = Cifrado(leo.hogar!!.enlace!!.clave, leo.hogar!!.id)
        return servidor.avisos.also { servidor.avisos = emptyList() }.map { a ->
            val r = c.abrir(a.getString("contenido"), a.getString("id"))!!
            "${a.getString("para")}: ${r.texto("titulo")} | ${r.texto("cuerpo")}"
        }
    }

    private fun Pulga.marcarDesayuno() = ahora().let { marcar(hogar!!.tareas(it.dia(), it)[0]) }

    @Test fun losDuenosSeEnteranDeLoImportante() {
        manada()
        assertEquals(
            listOf(
                "duenos: Ema entró a la manada de Luna | Dueño/a",
                "duenos: Cami entró a la manada de Luna | Cuidador/a"), salieron())
        ahora = hora(8, 5)
        leo.empezarPaseo()
        ahora = hora(8, 25)
        leo.terminarPaseo(pipi = true, popo = false, nota = null)
        leo.sincronizar()
        assertEquals(listOf("duenos: Leo paseó a Luna | 20 min · pipí"), salieron())
        leo.guardar(Tipo.PESO, datos("fecha" to "2026-12-28", "kg" to 8.4))
        leo.sincronizar()
        assertEquals(listOf("duenos: Luna pesa 8,4\u00a0kg | Lo anotó Leo."), salieron())

        cami.marcarDesayuno()
        cami.sincronizar()
        assertEquals(listOf("duenos: Desayuno de Luna | Cami lo marcó a las 08:25."), salieron())
        cami.empezarPaseo()
        ahora = hora(8, 57)
        cami.terminarPaseo(pipi = true, popo = true, nota = null)
        cami.sincronizar()
        assertEquals(listOf("duenos: Cami paseó a Luna | 32 min · pipí · popó"), salieron())

        ema.guardar(
            Tipo.HECHO, datos("clase" to "otra", "titulo" to "Otra", "fecha" to "2026-12-28", "nota" to "Vomitó"))
        ema.guardar(Tipo.SALUD, datos("clase" to "vacuna", "titulo" to "Óctuple", "fecha" to "2026-12-28"))
        ema.sincronizar()
        assertEquals(
            listOf(
                "duenos: Ema anotó algo de Luna | Otra · Vomitó",
                "duenos: Vacuna de Luna | Óctuple. Lo anotó Ema."), salieron())

        // El peso que va con un antiparasitario no suena aparte.
        val s = ema.guardar(
            Tipo.SALUD, datos("clase" to "antiparasitario", "titulo" to "Pastilla", "fecha" to "2026-12-28"))!!
        ema.guardar(Tipo.PESO, datos("fecha" to "2026-12-28", "kg" to 8.6), Salud(s).idPeso)
        ema.sincronizar()
        assertEquals(listOf("duenos: Antiparasitario de Luna | Pastilla. Lo anotó Ema."), salieron())
    }

    @Test fun laMismaComidaDosVecesLesSuenaATodos() {
        manada()
        val mudos = Mudos()
        val vale = telefono(s = mudos)
        sumar("Vale", Rol.DUENO, leo, vale)
        salieron()
        ahora = hora(8, 2)
        ema.marcarDesayuno()
        ahora = hora(8, 10)
        vale.marcarDesayuno()
        listOf(ema, vale, ema).forEach { it.sincronizar() }
        val texto = "Desayuno de Luna, dos veces | Ema lo marcó a las 08:02 y Vale a las 08:10."
        assertEquals(
            listOf(
                "duenos: Desayuno de Luna | Ema lo marcó a las 08:02.",
                "duenos: Desayuno de Luna | Vale lo marcó a las 08:10.", "todos: $texto"), salieron())
        assertEquals(listOf(texto), mudos.sonaron)
    }

    @Test fun loDeshechoOVencidoNoSeCuenta() {
        manada()
        salieron()
        ahora = hora(8, 5)
        cami.marcarDesayuno()
        cami.borrar(cami.hogar!!.hechos[0].id)
        cami.sincronizar()
        assertEquals(emptyList<String>(), salieron())
        servidor.sinSenal = true
        cami.marcarDesayuno()
        cami.sincronizar()
        ahora = hora(21, 6)
        servidor.sinSenal = false
        cami.sincronizar()
        assertEquals(emptyList<String>(), salieron())
        assertTrue(cami.hogar!!.novedades.isEmpty())
    }

    @Test fun registraADondeAvisarleUnaVez() {
        manada()
        ema.destino = "abc"
        ema.sincronizar()
        assertEquals(mapOf(ema.yo!!.id to "abc"), servidor.telefonos)
        val antes = servidor.pedidos
        ema.sincronizar()
        assertEquals(antes + 1, servidor.pedidos)
    }

    // Ficha

    @Test fun laFichaSeMandaSeCorrigeYSeBorra() {
        val c = carpeta()
        val p = telefono(c)
        p.crearHogar(datos("nombre" to "Luna", "especie" to "Perro"), "Leo", compartirFicha = true)
        p.sincronizar()
        assertEquals(listOf("perro"), servidor.fichas.values.map { it.getString("especie") })
        assertFalse("Luna" in "${servidor.fichas}")
        val antes = servidor.pedidos
        p.sincronizar()
        assertEquals("si no cambió no se vuelve a mandar", antes, servidor.pedidos)
        p.guardar(Tipo.PESO, datos("fecha" to "2026-12-28", "kg" to 8.4))
        p.sincronizar()
        assertEquals(1, servidor.fichas.values.single().getJSONArray("pesos").length())

        // Apagada sin señal y con la app cerrada, se borra igual después.
        servidor.sinSenal = true
        p.compartirFicha(false)
        p.sincronizar()
        servidor.sinSenal = false
        telefono(c).sincronizar()
        assertTrue(servidor.fichas.isEmpty())
    }

    @Test fun entreDuenosHayUnaSolaFichaYCualquieraLaApaga() {
        manada()
        assertTrue(servidor.fichas.isEmpty())
        leo.compartirFicha(true)
        listOf(leo, ema, cami).forEach { it.sincronizar() }
        assertEquals(1, servidor.fichas.size)
        cami.compartirFicha(false)
        assertNotNull("quien cuida no decide", cami.hogar!!.secretoFicha)
        ema.compartirFicha(false)
        ema.sincronizar()
        assertTrue(servidor.fichas.isEmpty())
        // Otro cambio desde un teléfono que ya se puso al día no la revive.
        leo.sincronizar()
        leo.guardar(Tipo.PESO, datos("fecha" to "2026-12-28", "kg" to 9))
        leo.sincronizar()
        assertTrue(servidor.fichas.isEmpty())
    }

    @Test fun quitarLaMascotaBorraSuFichaSiNadieMasLaTiene() {
        leo.crearHogar(datos("nombre" to "Mora"), "Leo", compartirFicha = true)
        leo.sincronizar()
        leo.olvidar(leo.hogar!!)
        leo.sincronizar()
        assertTrue(servidor.fichas.isEmpty())
    }

    @Test fun nadaSaleDelTelefonoHastaInvitar() {
        leo.crearHogar(datos("nombre" to "Luna"), "Leo")
        leo.sincronizar()
        assertEquals(0, servidor.pedidos)
    }

    @Test fun laInvitacionDejaACadaUnoConSuIdentidad() {
        manada()
        assertEquals("Ema", ema.yo?.nombre)
        assertTrue(ema.soyDueno)
        assertEquals("Cami", cami.yo?.nombre)
        assertFalse(cami.puedo(Tipo.RUTINA))
        assertEquals(1, cami.hogar!!.rutinas.size)
    }

    @Test fun elServidorNoVeNingunDato() {
        manada()
        for (f in servidor.filas) {
            val crudo = String(Base64.getDecoder().decode(f.contenido))
            for (dato in listOf("Luna", "Ema", "Desayuno")) assertFalse(dato in crudo)
        }
        assertTrue(servidor.filas.isNotEmpty())
    }

    @Test fun loQueMarcaUnoLeLlegaATodos() {
        manada()
        ahora = hora(8, 5)
        cami.marcar(cami.hogar!!.tareas(ahora.dia(), ahora)[0])
        listOf(cami, leo, ema).forEach { it.sincronizar() }
        for (p in listOf(leo, ema)) {
            assertEquals(EstadoTarea.HECHO, p.hogar!!.tareas(ahora.dia(), ahora)[0].estado)
            assertEquals("08:05 · Cami", p.hogar!!.detalle(p.hogar!!.hechos[0]))
        }
    }

    @Test fun sinSenalSeGuardaYSeMandaDespues() {
        manada()
        val disco = carpeta()
        val vale = telefono(disco)
        sumar("Vale", Rol.DUENO, leo, vale)
        servidor.sinSenal = true
        vale.guardar(Tipo.PESO, datos("kg" to 12, "fecha" to "2026-12-28"))
        vale.sincronizar()
        assertEquals(Conexion.SIN_CONEXION, vale.conexion)
        // Ni cerrar la app lo pierde.
        val despues = telefono(disco)
        assertEquals(1, despues.hogar!!.pesos.size)
        assertEquals(1, despues.hogar!!.pendientes.size)
        servidor.sinSenal = false
        despues.sincronizar()
        leo.sincronizar()
        assertEquals(Conexion.AL_DIA, despues.conexion)
        assertTrue(despues.hogar!!.pendientes.isEmpty())
        assertEquals(1, leo.hogar!!.pesos.size)
    }

    @Test fun siSeCortaLaRespuestaNadaSePierdeNiSeRepite() {
        manada()
        leo.guardar(Tipo.PESO, datos("kg" to 12, "fecha" to "2026-12-28"))
        servidor.cortarRespuesta = true
        leo.sincronizar()
        assertEquals(1, leo.hogar!!.pendientes.size)
        leo.sincronizar()
        ema.sincronizar()
        assertEquals(1, ema.hogar!!.pesos.size)
        assertEquals(leo.hogar!!.foto, ema.hogar!!.foto)

        // Lo mismo al entrar: el enlace no queda perdido.
        val i = leo.invitar(Persona(leo.guardar(Tipo.PERSONA, datos("nombre" to "Vale", "rol" to "dueno"))!!))
        val vale = telefono()
        servidor.cortarRespuesta = true
        falla("No hay conexión") { vale.entrar(i) }
        vale.entrar(i)
        assertEquals("Vale", vale.yo?.nombre)
    }

    @Test fun loQueCambiaMientrasSubeSigueSuCamino() {
        manada()
        val id = leo.guardar(Tipo.PESO, datos("kg" to 12, "fecha" to "2026-12-28"))!!.id
        servidor.alSincronizar = { leo.guardar(Tipo.PESO, datos("kg" to 13), id) }
        leo.sincronizar()
        ema.sincronizar()
        assertEquals(listOf(13.0), ema.hogar!!.pesos.map { it.kg })
        assertTrue(leo.hogar!!.pendientes.isEmpty())
    }

    @Test fun unCuidadorNoInvitaNiCambiaLoQueNoEsSuyoNiRecibeFotos() {
        manada()
        falla("No se pudo") { cami.invitar(cami.yo!!) }
        cami.guardar(Tipo.MASCOTA, datos("nombre" to "Otra"), cami.hogar!!.mascota!!.id)
        cami.guardar(Tipo.PERSONA, datos("rol" to "dueno"), cami.yo!!.id)
        leo.guardar(Tipo.FOTO, datos("jpg" to "x"), "foto-0001")
        listOf(cami, leo, ema, cami).forEach { it.sincronizar() }
        for (p in listOf(leo, ema)) {
            assertEquals("Luna", p.hogar!!.mascota?.nombre)
            assertEquals(Rol.CUIDADOR, p.hogar!!.personas.first { it.nombre == "Cami" }.rol)
        }
        assertNotNull(ema.hogar!!["foto-0001"])
        assertNull(cami.hogar!!["foto-0001"])
    }

    @Test fun alSacarAAlguienDejaDeRecibir() {
        manada()
        servidor.sinSenal = true
        leo.borrar(cami.yo!!.id)
        leo.sincronizar()
        servidor.sinSenal = false
        leo.sincronizar()
        cami.sincronizar()
        assertEquals(true, cami.hogar?.enlace?.fuera)
        assertEquals(2, leo.hogar!!.personas.size)
        assertEquals(false, ema.hogar?.enlace?.fuera)
        // Y puede volver con otra invitación.
        sumar("Cami", Rol.CUIDADOR, leo, cami)
        assertEquals("Cami", cami.yo?.nombre)
        assertEquals(1, cami.hogares.size)
    }

    private fun Pulga.de(nombre: String) = hogar!!.personas.first { it.nombre == nombre }
    private fun Pulga.cambiarRol(nombre: String, rol: Rol) = guardar(Tipo.PERSONA, datos("rol" to rol.clave), de(nombre).id)

    @Test fun unDuenoCambiaElRolDeAlguienYValeEnTodosLosTelefonos() {
        manada()
        leo.guardar(Tipo.FOTO, datos("jpg" to "carnet"))
        leo.sincronizar()
        cami.sincronizar()
        assertTrue(cami.hogar!!.todos.none { it.tipo == Tipo.FOTO })

        leo.cambiarRol("Cami", Rol.DUENO)
        leo.sincronizar()
        cami.sincronizar()
        assertTrue(cami.soyDueno)
        // Le llega lo que antes no podía ver, y lo que cambia vale para los demás.
        assertEquals(1, cami.hogar!!.todos.count { it.tipo == Tipo.FOTO })
        cami.guardar(Tipo.RUTINA, datos("titulo" to "Brunch"), cami.hogar!!.rutinas[0].id)
        cami.sincronizar()
        ema.sincronizar()
        assertEquals("Brunch", ema.hogar!!.rutinas[0].titulo)

        ema.cambiarRol("Cami", Rol.CUIDADOR)
        ema.sincronizar()
        cami.sincronizar()
        assertFalse(cami.soyDueno)
        assertTrue(cami.hogar!!.todos.none { it.tipo == Tipo.FOTO })
        cami.guardar(Tipo.RUTINA, datos("titulo" to "Once"), cami.hogar!!.rutinas[0].id)
        cami.sincronizar()
        ema.sincronizar()
        assertEquals("Brunch", ema.hogar!!.rutinas[0].titulo)
    }

    @Test fun elRolNuevoLlegaAlServidorAntesQueALosTelefonos() {
        val c = carpeta()
        val mio = telefono(c)
        mio.crearHogar(datos("nombre" to "Luna"), "Leo")
        sumar("Cami", Rol.CUIDADOR, mio, cami)
        servidor.sinSenal = true
        mio.cambiarRol("Cami", Rol.DUENO)
        mio.sincronizar()
        // Sigue anotado aunque se cierre la app.
        val otro = telefono(c)
        servidor.sinSenal = false
        val persona = otro.de("Cami").id
        var rol: String? = null
        servidor.alSincronizar = { rol = servidor.miembros.values.first { it.first == persona }.second }
        otro.sincronizar()
        assertEquals("dueno", rol)
        cami.sincronizar()
        assertTrue(cami.soyDueno)
    }

    @Test fun quienTodaviaNoEntraLoHaceConSuRolNuevo() {
        manada()
        val r = leo.guardar(Tipo.PERSONA, datos("nombre" to "Vale", "rol" to Rol.CUIDADOR.clave))!!
        val i = leo.invitar(Persona(r))
        leo.cambiarRol("Vale", Rol.VETERINARIA)
        leo.sincronizar()
        val vale = telefono()
        vale.entrar(i)
        assertEquals(Rol.VETERINARIA, vale.yo!!.rol)
        assertEquals("veterinaria", servidor.miembros.values.first { it.first == r.id }.second)
    }

    @Test fun quienFueSacadoEInvitadoDeNuevoEntraAunqueSuTelefonoNoLoSepa() {
        manada()
        leo.borrar(leo.de("Cami").id)
        leo.sincronizar()
        sumar("Cami", Rol.DUENO, leo, cami)
        assertTrue(cami.soyDueno)
    }

    @Test fun nadieUsaPorErrorLaInvitacionDeOtro() {
        manada()
        val i = leo.invitar(Persona(leo.guardar(Tipo.PERSONA, datos("nombre" to "Vale", "rol" to "dueno"))!!))
        falla("es para otra persona") { leo.entrar(i) }
        telefono().entrar(i)
        falla("ya se usó") { telefono().entrar(i) }
    }

    @Test fun lasFotosDeLaManadaLleganATodos() {
        manada()
        salieron()
        val yo = cami.yo!!
        cami.ponerFoto("cami", yo)
        leo.ponerFotoManada("todos")
        listOf(cami, leo, ema, cami).forEach { it.sincronizar() }
        for (p in listOf(leo, ema, cami)) {
            assertEquals("cami", p.hogar!!.cara(yo))
            assertEquals("todos", p.hogar!!.fotoManada)
        }
        // No es algo que haya que avisar.
        assertEquals(emptyList<String>(), salieron())

        cami.ponerFoto(null, yo)
        cami.ponerFoto("otra", yo)
        cami.sincronizar()
        leo.sincronizar()
        assertEquals("otra", leo.hogar!!.cara(yo))
        // Al sacar a alguien se va también su foto.
        leo.borrar(yo.id)
        leo.sincronizar()
        ema.sincronizar()
        assertNull(ema.hogar!!.cara(yo))
    }

    /** Una versión anterior rechazaba las fotos de quien cuida, sin guardar que faltaban. */
    @Test fun alActualizarSeRecibeTodoDeNuevo() {
        val e = Enlace(hasta = 40)
        assertEquals(40L, Enlace.leer(e.json())?.hasta)
        assertEquals(0L, Enlace.leer(e.json().put("version", 2))?.hasta)
    }

    @Test fun salirAPasearCumpleElPaseoQueTocaba() {
        val p = telefono()
        p.crearHogar(datos("nombre" to "Luna"), "Leo")
        val r = p.guardar(Tipo.RUTINA, datos("clase" to "paseo", "titulo" to "Paseo corto", "hora" to "07:30"))!!
        assertEquals(r.id, pasear(p).rutina)
        assertEquals("Paseo corto", p.hogar!!.hechos[0].titulo)
        // El segundo ya no es el de la mañana.
        assertNull(pasear(p).rutina)
    }

    @Test fun elPaseoSobreviveACerrarLaApp() {
        val disco = carpeta()
        val antes = telefono(disco)
        antes.crearHogar(datos("nombre" to "Luna"), "Leo")
        antes.empezarPaseo()
        ahora += 34 * MINUTO
        val servicios = Mudos()
        val despues = telefono(disco, servicios)
        assertTrue(servicios.enPaseo)
        despues.terminarPaseo(pipi = true, popo = false, nota = null)
        assertEquals("07:00 · Leo · 34 min · pipí", despues.hogar!!.detalle(despues.hogar!!.hechos[0]))
        assertFalse(servicios.enPaseo)
        assertNull(telefono(disco).paseo)
    }

    @Test fun quitarUnaMascotaLaBorraDelTelefono() {
        val disco = carpeta()
        val p = telefono(disco)
        p.crearHogar(datos("nombre" to "Luna"), "Leo")
        p.crearHogar(datos("nombre" to "Mora"), "Leo")
        assertEquals("Mora", p.hogar?.mascota?.nombre)
        p.olvidar(p.hogar!!)
        assertEquals("Luna", p.hogar?.mascota?.nombre)
        assertEquals(1, telefono(disco).hogares.size)
    }

    @Test fun avisaSiNoPudoGuardar() {
        // Una carpeta que no se puede crear: es un archivo.
        val p = telefono(File.createTempFile("pulga", null))
        p.crearHogar(datos("nombre" to "Luna"), "Leo")
        assertNotNull(p.falla)
    }
}
