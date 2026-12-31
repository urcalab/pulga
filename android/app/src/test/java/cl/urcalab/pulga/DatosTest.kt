package cl.urcalab.pulga

import java.util.TimeZone
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class DatosTest {
    // Fusión

    @Test fun dosTelefonosQueMarcanCosasDistintasQuedanConLasDos() {
        val a = Hogar("hogar-0001")
        a.poner(Tipo.HECHO, "1", datos("clase" to "comida"), "A")
        val b = Hogar("hogar-0001")
        b.poner(Tipo.HECHO, "2", datos("clase" to "paseo"), "B")
        val antes = a.todos
        a.fusionar(b.todos)
        b.fusionar(antes)
        assertEquals(2, a.hechos.size)
        assertEquals(a.foto, b.foto)
    }

    @Test fun sePuedeCorregirLoDeUnTelefonoConLaHoraAdelantada() {
        val otro = Hogar("hogar-0001")
        otro.poner(Tipo.MASCOTA, "m", datos("nombre" to "Frutila"), "B", hora(8, ano = 2031))
        val h = Hogar("hogar-0001", otro.todos)
        h.poner(Tipo.MASCOTA, "m", datos("nombre" to "Luna"))
        otro.fusionar(h.todos)
        assertEquals("Luna", otro.mascota?.nombre)
    }

    @Test fun loBorradoNoReviveConUnaCopiaVieja() {
        val h = Hogar("hogar-0001")
        h.poner(Tipo.PESO, "p", datos("kg" to 12))
        val viejo = h.todos
        h.borrar("p", "A", hora(8, 1))
        h.fusionar(viejo)
        assertTrue(h.pesos.isEmpty())
    }

    @Test fun cualquierOrdenLlegaALoMismo() {
        repeat(200) { ronda ->
            val equipos = List(4) { Hogar("hogar-0001") }
            repeat(40) {
                val i = (0..3).random()
                val id = "r${(0..7).random()}"
                val ahora = hora(8, (0..29).random())
                if ((0..4).random() == 0) equipos[i].borrar(id, "E$i", ahora)
                else equipos[i].poner(Tipo.PESO, id, datos("kg" to (0..98).random()), "E$i", ahora)
                if ((0..3).random() == 0) equipos.random().fusionar(equipos[i].todos)
            }
            val resultados = List(4) {
                val destino = Hogar("hogar-0001")
                (equipos + equipos.random()).shuffled().forEach { destino.fusionar(it.todos) }
                destino.foto
            }
            assertEquals("ronda $ronda", 1, resultados.toSet().size)
        }
    }

    @Test fun editarConservaLoQueEstaVersionNoConoceYUnNuloBorra() {
        val h = Hogar("hogar-0001")
        h.poner(Tipo.MASCOTA, "m", datos("nombre" to "Luna", "del-futuro" to 7, "chip" to "1"))
        h.poner(Tipo.MASCOTA, "m", datos("chip" to null))
        assertEquals(7L, h.mascota!!.r.largo("del-futuro"))
        assertFalse(h.mascota!!.r.datos.has("chip"))
    }

    // Roles

    @Test fun cadaQuienPoneSuFotoYNoLaDeOtro() {
        val casa = casa()
        val leo = casa.persona("leo")!!
        val yo = casa.persona("cami")!!
        casa.poner(Tipo.CARA, leo.idCara, datos("persona" to "leo", "jpg" to "leo"))
        val cami = Hogar("hogar-0001", casa.todos)
        cami.poner(Tipo.CARA, yo.idCara, datos("persona" to "cami", "jpg" to "cami"), "C", hora(8, 1))
        cami.poner(Tipo.CARA, leo.idCara, datos("persona" to "cami", "jpg" to "otra"), "C", hora(8, 1))
        cami.poner(Tipo.MANADA, Hogar.FOTO_MANADA, datos("jpg" to "todos"), "C", hora(8, 1))
        assertNull(cami.cara(leo))
        assertEquals(2, casa.fusionar(cami.todos, "cami", Rol.CUIDADOR).rechazados)
        assertEquals("cami", casa.cara(yo))
        assertEquals("leo", casa.cara(leo))
        assertNull(casa.fotoManada)
    }

    private fun casa() = Hogar("hogar-0001").apply {
        poner(Tipo.MASCOTA, "m", datos("nombre" to "Luna", "alergias" to "Pollo"))
        poner(Tipo.PERSONA, "leo", datos("nombre" to "Leo", "rol" to "dueno"))
        poner(Tipo.PERSONA, "cami", datos("nombre" to "Cami", "rol" to "cuidador"))
        poner(Tipo.HECHO, "h-leo", datos("clase" to "comida", "persona" to "leo"))
    }

    @Test fun elCuidadorSoloMarcaYDeshaceLoSuyo() {
        val casa = casa()
        val cami = Hogar("hogar-0001", casa.todos)
        cami.poner(Tipo.HECHO, "h1", datos("clase" to "paseo", "persona" to "cami"), "C", hora(8, 1))
        cami.poner(Tipo.HECHO, "h2", datos("clase" to "comida", "persona" to "cami"), "C", hora(8, 1))
        cami.poner(Tipo.MASCOTA, "m", datos("alergias" to null), "C", hora(8, 2))
        cami.poner(Tipo.PERSONA, "cami", datos("rol" to "dueno"), "C", hora(8, 2))
        cami.borrar("h-leo", "C", hora(8, 3))
        val r = casa.fusionar(cami.todos, "cami", Rol.CUIDADOR)
        assertEquals(setOf("h1", "h2", "h-leo"), casa.hechos.map { it.id }.toSet())
        assertEquals("Pollo", casa.mascota?.alergias)
        assertEquals(Rol.CUIDADOR, casa.persona("cami")?.rol)
        assertEquals(3, r.rechazados)
        cami.borrar("h2", "C", hora(8, 4))
        casa.fusionar(cami.todos, "cami", Rol.CUIDADOR)
        assertNull(casa["h2"])
    }

    @Test fun laVeterinariaEditaLaFichaPeroNoLaRutinaNiLaManada() {
        val casa = casa()
        val vet = Hogar("hogar-0001", casa.todos)
        vet.poner(Tipo.MASCOTA, "m", datos("alergias" to "Trigo"), "V", hora(8, 1))
        vet.poner(Tipo.SALUD, "s", datos("clase" to "vacuna"), "V", hora(8, 1))
        vet.poner(Tipo.RUTINA, "r", datos("clase" to "comida"), "V", hora(8, 1))
        vet.borrar("leo", "V", hora(8, 1))
        vet.borrar("h-leo", "V", hora(8, 1))
        val r = casa.fusionar(vet.todos, "vet", Rol.VETERINARIA)
        assertEquals("Trigo", casa.mascota?.alergias)
        assertEquals(1, casa.salud.size)
        assertEquals(3, r.rechazados)
    }

    @Test fun unRolDesconocidoRecibeElPermisoMinimo() {
        assertEquals(Rol.DUENO, Rol.leer("familia"))
        assertEquals(Rol.DUENO, Rol.leer(null))
        assertEquals(Rol.CUIDADOR, Rol.leer("del-futuro"))
    }

    // Lo mismo que el iPhone. Ver ejemplos/README.md.

    @Test fun unaFotoCifradaPorFueraSeLeeIgual() {
        val e = ejemplo("cifrado.json")
        val f = e.getJSONObject("foto")
        val c = Cifrado(e.getString("clave"), e.getString("hogar"))
        val id = f.getString("id")
        val b64 = java.util.Base64.getDecoder()
        val jpg = b64.decode(f.getString("jpg"))
        assertArrayEquals(jpg, c.abrirFoto(b64.decode(f.getString("contenido")), id))
        assertArrayEquals(jpg, c.abrirFoto(c.cerrarFoto(jpg, id), id))
        // Ni con otro nombre ni cambiada.
        assertNull(c.abrirFoto(c.cerrarFoto(jpg, id), "otra-foto"))
        assertNull(c.abrirFoto(byteArrayOf(1, 2, 3), id))
    }

    @Test fun unVideoCifradoPorFueraSeLeeIgual() {
        val e = ejemplo("cifrado.json")
        val v = e.getJSONObject("video")
        val c = Cifrado(e.getString("clave"), e.getString("hogar"))
        val id = v.getString("id")
        val b64 = java.util.Base64.getDecoder()
        val mp4 = b64.decode(v.getString("mp4"))
        val salida = temporal()
        fun abrir(d: ByteArray, id: String): ByteArray? =
            runCatching { c.abrirVideo(archivo(d), salida, id); salida.readBytes() }.getOrNull()
        fun cerrar(d: ByteArray): ByteArray { c.cerrarVideo(archivo(d), salida, id); return salida.readBytes() }
        assertArrayEquals(mp4, abrir(b64.decode(v.getString("contenido")), id))
        assertNull(abrir(cerrar(mp4), "otro-video"))
        assertNull(abrir(ByteArray(0), id))

        // De varios trozos: completo sí; sin el último, desordenado o cambiado, no.
        val trozo = v.getInt("trozo")
        val largo = ByteArray(trozo * 2 + 5) { (it / 3).toByte() }
        val cerrado = cerrar(largo)
        assertEquals(largo.size + 3 * 28, cerrado.size)
        assertArrayEquals(largo, abrir(cerrado, id))
        val uno = trozo + 28
        assertNull(abrir(cerrado.copyOf(uno * 2), id))
        assertNull(abrir(cerrado.copyOfRange(uno, uno * 2) + cerrado.copyOf(uno) + cerrado.copyOfRange(uno * 2, cerrado.size), id))
    }

    @Test fun unaFotoConUnNombreRaroNoSeUsa() {
        val h = Hogar()
        h.poner(Tipo.HECHO, "paseo-0001", datos("clase" to "paseo"))
        h.poner(Tipo.FOTO_HECHO, "../../ajustes.json", datos("hecho" to "paseo-0001"))
        assertTrue(h.fotos.isEmpty())
    }

    @Test fun entiendeLoCifradoYElEnlace() {
        val e = ejemplo("cifrado.json")
        fun t(campo: String) = e.getString(campo)
        val c = Cifrado(t("clave"), t("hogar"))
        val r = Registro.leer(e.getJSONObject("registro"))!!
        for (leido in listOf(c.abrir(t("contenido"), t("id")), c.abrir(c.cerrar(r), r.id))) {
            assertEquals("${r.id} ${r.tipo} ${r.marca}", "${leido!!.id} ${leido.tipo} ${leido.marca}")
            assertEquals("Ñandú 🐾", leido.texto("nota"))
            assertEquals(12.5, leido.numero("kg")!!, 0.0)
        }
        assertNotEquals(c.cerrar(r), c.cerrar(r))
        // Ni otro id, ni otro hogar, ni otra clave, ni un contenido cambiado.
        assertNull(c.abrir(t("contenido"), "otro"))
        assertNull(Cifrado(t("clave"), "otro").abrir(t("contenido"), t("id")))
        assertNull(Cifrado(Secreto.nuevo(), t("hogar")).abrir(t("contenido"), t("id")))
        assertNull(c.abrir("BBBB" + t("contenido").drop(4), t("id")))
        assertNull(c.abrir("", t("id")))

        val i = Invitacion(t("hogar"), t("codigo"), t("clave"))
        assertEquals(t("enlace"), i.url)
        assertEquals(i, Invitacion.leer("Hola! Entra aquí: ${t("enlace")} 🐾"))
        assertEquals(i, Invitacion.leer(t("enlace").replace("https://pulga.urcalab.com/i", "pulga://i")))
        assertNull(Invitacion.leer(t("enlace").dropLast(1)))
        assertNull(Invitacion.leer(t("enlace").replace("urcalab", "otro")))
        assertNull(Invitacion.leer(null))
    }

    @Test fun laFichaNoLlevaNadaQueDigaDeQuienEs() {
        val caso = ejemplo("ficha.json")
        val h = Hogar("hogar-0001")
        h.fusionar(caso.getJSONArray("registros").objetos().map { Registro.leer(it)!! })
        // Ida y vuelta por texto y sin importar el orden de los campos.
        fun plano(v: Any?): Any? = when (v) {
            is JSONObject -> v.keys().asSequence().associateWith { plano(v.get(it)) }
            is JSONArray -> (0 until v.length()).map { plano(v.get(it)) }
            is Number -> v.toDouble()
            else -> v
        }
        assertEquals(plano(caso.getJSONObject("ficha")), plano(JSONObject("${h.ficha()}")))
        assertTrue(Catalogo.razas("Gato").size > 10)
    }

    @Test fun enUnConflictoGanaLoMismoQueEnElIphone() {
        val caso = ejemplo("fusion.json")
        fun lista(n: String) = caso.getJSONArray(n).objetos().map { Registro.leer(it)!! }
        for (orden in listOf(listOf("a", "b"), listOf("b", "a"))) {
            val h = Hogar("hogar-0001")
            orden.forEach { h.fusionar(lista(it)) }
            val ganan = caso.getJSONObject("ganan")
            assertEquals(ganan.keys().asSequence().associateWith { ganan.getString(it) }, h.todos.associate { it.id to "${it.marca}" })
        }
    }

    // Agenda y avisos

    private fun rutina(h: Hogar, id: String, clase: String, hora: String, vararg mas: Pair<String, Any?>) =
        h.poner(Tipo.RUTINA, id, datos("clase" to clase, "titulo" to id, "hora" to hora, *mas))

    @Test fun unaTareaPasaDePendienteAAtrasadaYAHecha() {
        val h = casa()
        rutina(h, "Desayuno", "comida", "08:00")
        fun estado(ahora: Long) = h.tareas(ahora.dia(), ahora)[0].estado
        assertEquals(EstadoTarea.PENDIENTE, estado(hora(8, 30)))
        assertEquals(EstadoTarea.ATRASADO, estado(hora(8, 31)))
        val hecho = datos("clase" to "comida", "rutina" to "Desayuno", "fecha" to "2026-12-28")
        h.poner(Tipo.HECHO, "x", hecho)
        assertEquals(EstadoTarea.HECHO, estado(hora(8, 31)))
        assertEquals(hora(8, dia = 29), h.proxima(hora(9))?.cuando)
    }

    private fun marcar(h: Hogar, rutina: String, clase: String, cuando: Long) = h.poner(
        Tipo.HECHO, "$rutina-$cuando", datos(
            "clase" to clase, "rutina" to rutina, "fecha" to "${cuando.dia()}", "inicio" to cuando, "persona" to "leo"))

    @Test fun laMismaComidaDosVecesSeNota() {
        val h = casa()
        fun veces() = h.feed(hora(20), 1).dias[0].publicaciones.map { it.veces }
        marcar(h, "Desayuno", "comida", hora(8))
        assertEquals(listOf(1), veces())
        // Lo avisa la última, que es la que está de más.
        marcar(h, "Desayuno", "comida", hora(8, 40))
        assertEquals(listOf(2, 1), veces())
        // Dos paseos son dos paseos.
        marcar(h, "Paseo", "paseo", hora(18))
        marcar(h, "Paseo", "paseo", hora(19))
        assertEquals(listOf(1, 1, 2, 1), veces())
    }

    @Test fun loHechoVaPorDiaYLoUltimoPrimero() {
        val h = casa()
        rutina(h, "Desayuno", "comida", "08:00")
        marcar(h, "Desayuno", "comida", hora(8))
        marcar(h, "Paseo", "paseo", hora(19))
        marcar(h, "Desayuno", "comida", hora(8, dia = 26))
        for (d in listOf("2026-11-02", "2026-11-01")) marcar(
            h, "Desayuno", "comida", java.time.LocalDate.parse(d).atTime(8, 0).atZone(java.time.ZoneId.systemDefault())
                .toInstant().toEpochMilli())
        h.poner(Tipo.FOTO_HECHO, "foto-0001", datos("hecho" to "Paseo-${hora(19)}", "persona" to "leo"))

        val feed = h.feed(hora(20), 9)
        assertEquals(
            listOf("12-28", "12-27", "12-26", "12-25", "12-24", "12-23", "12-22", "12-21", "11-02"),
            feed.dias.map { "${it.dia}".drop(5) })
        assertEquals(listOf("Paseo", "Desayuno"), feed.dias[0].publicaciones.map { it.hecho.rutina })
        assertEquals(listOf(listOf("foto-0001"), emptyList()), feed.dias[0].publicaciones.map { it.fotos })
        // Lo pendiente de hoy va arriba, y lo de hace más de una semana ya no se reclama.
        assertEquals(listOf(0, 1, 0), feed.dias.take(3).map { it.sinMarcar.size })
        assertEquals("Desayuno", feed.dias[1].sinMarcar[0].rutina.id)
        assertEquals(0, feed.dias[8].sinMarcar.size)
        assertTrue(feed.hayMas)
        assertFalse(h.feed(hora(20), 10).hayMas)
        assertEquals(10, h.feed(hora(20), 10).dias.size)
    }

    @Test fun salirAPasearCumpleElPaseoMasCercano() {
        val h = casa()
        rutina(h, "Manana", "paseo", "08:30")
        rutina(h, "Tarde", "paseo", "18:00")
        rutina(h, "Desayuno", "comida", "09:00")
        fun toca(ahora: Long) = h.paseoQueToca(ahora)?.id
        assertEquals("Manana", toca(hora(7)))
        assertEquals("Manana", toca(hora(10, 30)))
        assertNull(toca(hora(14)))
        assertEquals("Tarde", toca(hora(17, 5)))
        marcar(h, "Manana", "paseo", hora(8))
        assertNull(toca(hora(9)))
    }

    @Test fun cadaRutinaCorreSoloSusDiasYDesdeQueExiste() {
        val h = casa()
        // El 28 de diciembre de 2026 es lunes.
        rutina(h, "Martes", "paseo", "08:00", "dias" to JSONArray(listOf(2)))
        rutina(h, "Manana", "paseo", "09:00", "desde" to "2026-12-29")
        assertEquals(0, h.tareas(hora(7).dia(), hora(7)).size)
        assertEquals(2, h.tareas(hora(7).dia().plusDays(1), hora(7)).size)
    }

    @Test fun unHorarioCuyaHoraYaPasoSeVeHoySinReclamarse() {
        val h = casa()
        val ahora = hora(13, 14)
        rutina(h, "Almuerzo", "comida", "13:00", "desde" to primerDia("13:00", ahora))
        rutina(h, "Cena", "comida", "19:00")
        val t = h.tareas(ahora.dia(), ahora)
        assertEquals(listOf("Almuerzo" to true, "Cena" to false), t.map { it.rutina.id to it.yaPaso })
        assertEquals(EstadoTarea.PENDIENTE, h.tareas(ahora.dia(), hora(18))[0].estado)
        assertEquals("Cena", h.proxima(ahora)?.rutina?.id)
        assertTrue(planear(listOf(h to "leo"), ahora).none { it.titulo == "Almuerzo sin marcar" && it.cuando < hora(23) })
        assertEquals(listOf("Cena"), h.tareas(ahora.dia().minusDays(1), ahora).map { it.rutina.id })
        h.poner(Tipo.HECHO, "x", datos("clase" to "comida", "rutina" to "Almuerzo", "fecha" to "2026-12-28"))
        assertEquals(EstadoTarea.HECHO, h.tareas(ahora.dia(), ahora)[0].estado)
        assertEquals(EstadoTarea.ATRASADO, h.tareas(ahora.dia().plusDays(1), hora(14, dia = 29))[0].estado)
    }

    @Test fun cambiarLaHoraNoEscondeLoQueYaSeMarco() {
        val h = casa()
        h.poner(Tipo.HECHO, "x", datos("clase" to "comida", "rutina" to "Desayuno", "fecha" to "2026-12-28"))
        rutina(h, "Desayuno", "comida", "08:30", "dias" to JSONArray(listOf(2)), "desde" to "2026-12-29")
        assertEquals(EstadoTarea.HECHO, h.tareas(hora(13).dia(), hora(13))[0].estado)
        assertEquals(EstadoTarea.HECHO, h.tareas(hora(13).dia(), hora(9, dia = 30))[0].estado)
    }

    @Test fun loQueNoIbaSaleSoloDeEseDia() {
        val h = casa()
        rutina(h, "Desayuno", "comida", "08:00")
        rutina(h, "Cena", "comida", "19:00")
        val hoy = hora(9).dia()
        val id = Quitada.id("Desayuno", hoy)
        fun ids(dia: java.time.LocalDate) = h.tareas(dia, hora(9)).map { it.rutina.id }
        h.poner(Tipo.QUITADA, id, datos("rutina" to "Desayuno", "fecha" to "2026-12-28", "persona" to "leo"))
        assertEquals(listOf("Cena"), ids(hoy))
        assertEquals(listOf("Desayuno"), h.quitadas(hoy).map { it.id })
        assertEquals("Cena", h.proxima(hora(9))?.rutina?.id)
        assertEquals(
            hora(8, dia = 29), planear(listOf(h to "leo"), hora(7)).first { "esayuno" in it.titulo }.cuando)
        assertEquals(listOf("Desayuno", "Cena"), ids(hoy.plusDays(1)))
        assertTrue(h.quitadas(hoy.plusDays(1)).isEmpty())

        // Otra persona igual lo hizo: no se puede esconder.
        h.poner(Tipo.HECHO, "x", datos("clase" to "comida", "rutina" to "Desayuno", "fecha" to "2026-12-28"))
        assertEquals(EstadoTarea.HECHO, h.tareas(hoy, hora(9))[0].estado)
        assertTrue(h.quitadas(hoy).isEmpty())
        h.borrar("x", "A", hora(9))
        assertEquals(listOf("Cena"), ids(hoy))

        h.borrar(id, "A", hora(9))
        assertEquals(listOf("Desayuno", "Cena"), ids(hoy))
    }

    @Test fun elCarnetSeLeeComoElDePapel() {
        val h = casa()
        fun salud(id: String, vararg c: Pair<String, Any?>) = h.poner(Tipo.SALUD, id, datos(*c))
        salud("a", "clase" to "vacuna", "titulo" to "Séxtuple", "dosis" to "1ª dosis", "fecha" to "2026-11-11",
            "proxima" to "2026-12-01", "producto" to "Marca A", "serie" to "123A", "vence" to "2027-05-04")
        salud("b", "clase" to "vacuna", "titulo" to "Séxtuple", "dosis" to "2ª dosis", "fecha" to "2026-12-01")
        salud("c", "clase" to "vacuna", "titulo" to "Séxtuple", "dosis" to "Anual", "proxima" to "2027-09-27")
        salud("d", "clase" to "antiparasitario", "titulo" to "Antiparasitario externo", "dosis" to "10 a 20 kg",
            "producto" to "Marca B", "fecha" to "2026-12-23", "proxima" to "2027-01-23")
        h.poner(Tipo.PESO, "peso-d", datos("fecha" to "2026-12-23", "kg" to 10.5))

        val vacunas = h.hechas { it == ClaseSalud.VACUNA }
        assertEquals(listOf("Séxtuple · 2ª dosis", "Séxtuple · 1ª dosis"), vacunas.map { it.conDosis })
        assertEquals(listOf("Marca A", "Serie 123A · vence 4 may 2027"), h.renglones(vacunas[1]))
        assertEquals(listOf("Marca B · 10,5\u00a0kg"), h.renglones(h.hechas { it == ClaseSalud.ANTIPARASITARIO }[0]))
        assertEquals(10.5, h.pesos.last().kg, 0.0)
        assertEquals(listOf("Antiparasitario externo", "Séxtuple · Anual"), h.saludPendiente().map { it.loQueToca })
    }

    @Test fun unRegistroNuevoDeLoMismoReemplazaAlPendiente() {
        val h = casa()
        fun salud(id: String, vararg c: Pair<String, Any?>) =
            h.poner(Tipo.SALUD, id, datos("clase" to "vacuna", "titulo" to "Antirrábica", *c))
        salud("a", "fecha" to "2025-12-20", "proxima" to "2026-12-20")
        assertEquals(listOf("a"), h.saludPendiente().map { it.id })
        salud("b", "fecha" to "2026-12-22", "proxima" to "2027-12-22")
        assertEquals(listOf("b"), h.saludPendiente().map { it.id })
        h.poner(Tipo.SALUD, "c", datos("clase" to "control", "titulo" to "Control", "proxima" to "2027-01-04"))
        h.poner(Tipo.SALUD, "d", datos("clase" to "control", "titulo" to "Otro nombre", "fecha" to "2026-12-28", "cumple" to "c"))
        assertEquals(listOf("b"), h.saludPendiente().map { it.id })
    }

    @Test fun avisaSoloAQuienLeToca() {
        val h = casa()
        h.poner(Tipo.PERSONA, "vet", datos("nombre" to "Vale", "rol" to "veterinaria"))
        rutina(h, "Desayuno", "comida", "08:00", "turnos" to JSONObject().put("1", "cami"))
        h.poner(Tipo.SALUD, "s", datos("clase" to "vacuna", "titulo" to "Antirrábica", "proxima" to "2026-12-29"))
        fun hoy(yo: String) = planear(listOf(h to yo), hora(7)).filter { it.cuando < hora(23) }.map { it.titulo }
        assertEquals(listOf("Luna tiene hambre: desayuno", "Desayuno sin marcar"), hoy("cami"))
        // Que nadie lo haya hecho les importa a los dueños aunque no les tocara.
        assertEquals(listOf("Desayuno sin marcar", "Antirrábica de Luna"), hoy("leo"))
        assertTrue(planear(listOf(h to "vet"), hora(7)).isEmpty())
    }

    @Test fun loMarcadoDejaDeSonarYLoRecienVencidoSuena() {
        val h = casa()
        rutina(h, "Desayuno", "comida", "08:00")
        fun entre(desde: Long, hasta: Long) =
            planear(listOf(h to "leo"), hasta, desde).filter { it.cuando <= hasta }.map { it.titulo }
        assertEquals(1, entre(hora(7, 59), hora(8)).size)
        assertEquals(listOf("Desayuno sin marcar"), entre(hora(8), hora(8, 31)))
        h.poner(Tipo.HECHO, "x", datos("clase" to "comida", "rutina" to "Desayuno", "fecha" to "2026-12-28"))
        assertTrue(entre(hora(7, 59), hora(8, 31)).isEmpty())
    }

    /** En Chile el cambio de hora es a medianoche: un día al año parte a la 01:00. */
    @Test fun elCambioDeHoraNoCorreNada() {
        val previa = TimeZone.getDefault()
        TimeZone.setDefault(TimeZone.getTimeZone("America/Santiago"))
        try {
            var d = leerDia("2026-01-01")!!
            repeat(800) {
                assertEquals("08:00", d.a("08:00").hora())
                assertEquals(d, d.a("00:00").dia())
                d = d.plusDays(1)
            }
        } finally { TimeZone.setDefault(previa) }
    }

    @Test fun textos() {
        val ahora = hora(9)
        assertEquals("7 meses", edad("2026-05-10", ahora))
        assertEquals("2 años y 1 mes", edad("2024-11-28", ahora))
        assertEquals("2 semanas", edad("2026-12-14", ahora))
        assertNull(edad("2027-01-01", ahora))
        assertEquals("Venció hace 2 días", cuantoFalta("2026-12-26", ahora))
        assertEquals("En 12 meses", cuantoFalta("2027-12-28", ahora))
        assertEquals("32,5\u00a0kg", kilos(32.5))
        assertEquals("32\u00a0kg", kilos(32.0))
        assertEquals(12.5, leerKilos(" 12,5 ")!!, 0.0)
        assertNull(leerKilos("NaN"))
        assertEquals("34 min", duracionTexto((34 * 60 + 5) * 1000L))
        assertEquals("1 h 5 min", duracionTexto(65 * MINUTO))
        assertEquals("Lunes 28 de diciembre", fechaLarga(ahora.dia()))
        assertEquals("28 dic 2026", fechaCorta("2026-12-28"))
    }

    // Encuadrar fotos

    @Test fun elMarcoPartePorElMedioYLoMasGrandeQueCabe() {
        assertEquals(Zona(0.25f, 0f, 0.5f, 1f), Zona.centrada(foto = 2f, marco = 1f))
        assertEquals(Zona(0f, 0.25f, 1f, 0.5f), Zona.centrada(foto = 0.5f, marco = 1f))
        assertEquals(Zona(0f, 0f, 1f, 1f), Zona.centrada(foto = 1.5f, marco = 1.5f))
    }

    @Test fun laFotoNoSeSaleDelMarco() {
        val total = Zona.centrada(foto = 2f, marco = 1f)
        assertEquals(0f, total.mover(9f, 9f).x, 0f)
        assertEquals(total.copy(x = 0.5f), total.mover(-9f, -9f))
        // Un dedo que avanza medio marco corre la foto medio marco.
        assertEquals(0f, total.mover(0.5f, 0f).x, 0.001f)
        // Al alejarla del todo vuelve a llenar el marco, y no se acerca sin fin.
        val cerca = total.acercar(100f, 1f, 1f, total)
        assertEquals(total.ancho / 5, cerca.ancho, 0.001f)
        assertEquals(total, cerca.acercar(0.001f, 0f, 0f, total).copy(x = total.x))
        // Lo que está bajo los dedos queda donde mismo.
        val doble = total.acercar(2f, 0.25f, 0.75f, total)
        assertEquals(total.x + total.ancho * 0.25f, doble.x + doble.ancho * 0.25f, 0.001f)
        assertEquals(total.alto * 0.75f, doble.y + doble.alto * 0.75f, 0.001f)
        assertEquals(doble.ancho / doble.alto, total.ancho / total.alto, 0.001f)
    }

    @Test fun `El encuadre viaja dentro de la foto y se puede cambiar`() {
        // Mide 800 por 400.
        val antes = byteArrayOf(-1, -40, -1, -64, 0, 11, 8, 1, -112, 3, 32, 1, 2)
        assertNull(recorteDe(antes))
        val r = Recorte(1, Zona(0f, 0.25f, 1f, 0.5f))
        val otra = conRecorte(antes, r)
        assertEquals(r, recorteDe(otra))
        assertEquals("1 0 2500 10000 5000", r.texto)
        // Girada queda de 400 por 800, y de eso se ve la mitad del alto.
        assertEquals(1.0, proporcionDe(otra)!!, 0.0)
        assertEquals(2.0, proporcionDe(otra, Recorte.ENTERA)!!, 0.0)
        // Otro encuadre reemplaza al anterior, y al dejarla entera vuelve a ser la misma.
        val tercera = Recorte(0, Zona(0.5f, 0f, 0.5f, 1f))
        assertEquals(tercera, recorteDe(conRecorte(otra, tercera)))
        assertArrayEquals(antes, conRecorte(otra, Recorte.ENTERA))
    }

    @Test fun `Un encuadre que no se entiende no cuenta`() {
        assertEquals("3 2500 0 5000 10000", Recorte.leer("3 2500 0 5000 10000")?.texto)
        for (malo in listOf(null, "", "0 0 0 1", "4 0 0 10000 10000", "0 6000 0 5000 10000", "0 -1 0 10 10", "a b c d e"))
            assertNull(Recorte.leer(malo))
        assertNull(recorteDe(ByteArray(0)))
        assertNull(recorteDe("no es una foto".toByteArray()))
    }

    @Test fun laProporcionSeLeeDelEncabezado() {
        fun jpg(marca: Int, ancho: Int, alto: Int) = listOf(
            0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1, 0xFF, 0xC4, 0, 3, 9, 0xFF, marca, 0, 17, 8,
            alto shr 8, alto and 255, ancho shr 8, ancho and 255, 3, 0, 0).map { it.toByte() }.toByteArray()
        assertEquals(1.5, proporcionDe(jpg(0xC0, 1200, 800))!!, 0.0)
        assertEquals(0.67, proporcionDe(jpg(0xC2, 800, 1200))!!, 0.0)
        assertNull(proporcionDe(jpg(0xC0, 0, 800)))
        assertNull(proporcionDe(jpg(0xDA, 1200, 800)))
        assertNull(proporcionDe("no es una foto".toByteArray()))
        assertNull(proporcionDe(ByteArray(0)))
    }

    /** Lo lee otro programa: ver la salida en build/qr.txt. */
    @Test fun elQrCabeYSeEscribe() {
        val m = Qr.crear(ejemplo("cifrado.json").getString("enlace"))
        java.io.File("build/qr.txt").writeText(m.joinToString("\n") { f -> f.joinToString("") { if (it) "1" else "0" } })
    }
}
