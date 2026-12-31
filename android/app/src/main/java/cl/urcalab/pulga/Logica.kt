package cl.urcalab.pulga

import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import kotlin.math.roundToInt

// Los días se guardan como "2026-12-28" y no como instante, para que un viaje o un cambio de hora
// no mueva una vacuna de día.

const val MINUTO = 60_000L

fun Long.local(): ZonedDateTime = Instant.ofEpochMilli(this).atZone(ZoneId.systemDefault())
fun Long.dia(): LocalDate = local().toLocalDate()
fun Long.hora(): String = local().run { "%02d:%02d".format(hour, minute) }
fun leerDia(iso: String?): LocalDate? = iso?.let { runCatching { LocalDate.parse(it) }.getOrNull() }
fun leerHora(hora: String): LocalTime =
    runCatching { LocalTime.parse(hora) }.getOrDefault(LocalTime.of(9, 0))
fun LocalDate.a(hora: String): Long =
    atTime(leerHora(hora)).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()

enum class EstadoTarea { PENDIENTE, ATRASADO, HECHO }

/** Una rutina en un día concreto, con lo que ya se hizo. */
class Tarea(
    val rutina: Rutina, val cuando: Long, val hechos: List<Hecho>, val responsable: Persona?,
    val estado: EstadoTarea,
    /** Se guardó hoy, cuando su hora ya había pasado. Se puede marcar, pero no se reclama. */
    val yaPaso: Boolean,
) {
    val falta get() = estado != EstadoTarea.HECHO && !yaPaso
}

/** Algo que se hizo, como se muestra en el inicio. */
class Publicacion(
    val hecho: Hecho, val fotos: List<String>,
    /**
     * Cuántas veces se marcó ese día la misma comida o remedio: puede que haya sido doble. Va solo en
     * la última; en las demás es uno.
     */
    val veces: Int,
)

/** Lo que se hizo, por día y lo último primero. */
class Feed(val dias: List<Dia>, val hayMas: Boolean) {
    class Dia(
        val dia: LocalDate, val publicaciones: List<Publicacion>,
        /** Lo que quedó pendiente, en los días que ya pasaron. */
        val sinMarcar: List<Tarea>,
    )

    companion object {
        /** Hasta cuántos días atrás se ofrece marcar lo que quedó pendiente. */
        const val ATRASO = 7
    }
}

class Reparto(var comidas: Int = 0, var paseos: Int = 0, var caminado: Long = 0)

fun Hogar.tareas(dia: LocalDate, ahora: Long, delDia: List<Hecho> = hechosDe("$dia")): List<Tarea> {
    val porRutina = delDia.groupBy { it.rutina }
    val fuera = quitadas.filter { it.fecha == dia.toString() }.map { it.rutina }.toSet()
    return rutinas.mapNotNull { r ->
        // Si igual se hizo, manda lo hecho.
        if (r.id in fuera && r.id !in porRutina) return@mapNotNull null
        val cuando = dia.a(r.hora)
        val hechos = porRutina[r.id].orEmpty().sortedBy { it.inicio }
        val yaPaso = hechos.isEmpty() && dia == ahora.dia() && cuando < ahora && r.toca(dia) && r.parteDespues(dia)
        // Lo que se marcó se ve siempre, aunque después le cambien la hora o los días.
        if (!r.corre(dia) && !yaPaso && hechos.isEmpty()) return@mapNotNull null
        val estado = when {
            hechos.isNotEmpty() -> EstadoTarea.HECHO
            !yaPaso && ahora > cuando + 30 * MINUTO -> EstadoTarea.ATRASADO
            else -> EstadoTarea.PENDIENTE
        }
        Tarea(r, cuando, hechos, persona(r.turno(dia.dayOfWeek.value)), estado, yaPaso)
    }
}

/** Las que alguien quitó de ese día, para poder devolverlas. */
fun Hogar.quitadas(dia: LocalDate): List<Rutina> {
    val fuera = quitadas.filter { it.fecha == dia.toString() }.map { it.rutina }.toSet()
    if (fuera.isEmpty()) return emptyList()
    val hechas = hechosDe("$dia").map { it.rutina }.toSet()
    return rutinas.filter { it.id in fuera && it.id !in hechas }
}

/** Los últimos [dias] en que hay algo que mostrar. */
fun Hogar.feed(ahora: Long, dias: Int): Feed {
    val porDia = hechos.groupBy { it.fecha }
    val porHecho = fotos.groupBy({ it.hecho }, { it.id })
    val hoy = ahora.dia()
    val recientes = (1L..Feed.ATRASO).map { hoy.minusDays(it).toString() }.toSet()
    val salida = ArrayList<Feed.Dia>()
    for (fecha in (recientes + porDia.keys).sortedDescending()) {
        val dia = leerDia(fecha) ?: continue
        val delDia = porDia[fecha].orEmpty()
        val sinMarcar =
            if (fecha in recientes) tareas(dia, ahora, delDia).filter { it.estado != EstadoTarea.HECHO }
            else emptyList()
        if (delDia.isEmpty() && sinMarcar.isEmpty()) continue
        if (salida.size == dias) return Feed(salida, hayMas = true)
        val veces = delDia.filter { it.clase != Clase.PASEO && it.rutina != null }
            .groupingBy { it.rutina }.eachCount().toMutableMap()
        salida += Feed.Dia(dia, delDia.map { h ->
            val n = if (h.clase == Clase.PASEO) null else veces.remove(h.rutina)
            Publicacion(h, porHecho[h.id].orEmpty(), n ?: 1)
        }, sinMarcar)
    }
    return Feed(salida, hayMas = false)
}

/**
 * El paseo que se cumple al salir a esta hora: el más cercano de hoy que siga sin marcar, hasta dos
 * horas antes o después.
 */
fun Hogar.paseoQueToca(ahora: Long): Rutina? = tareas(ahora.dia(), ahora)
    .filter { it.rutina.clase == Clase.PASEO && it.estado != EstadoTarea.HECHO }
    .filter { kotlin.math.abs(it.cuando - ahora) <= 120 * MINUTO }
    .minByOrNull { kotlin.math.abs(it.cuando - ahora) }?.rutina

/** Lo próximo por hacer, mirando hoy y mañana. */
fun Hogar.proxima(ahora: Long): Tarea? =
    (0L..1L).firstNotNullOfOrNull { i ->
        tareas(ahora.dia().plusDays(i), ahora).firstOrNull { it.falta }
    }

/** Vacunas, controles y tratamientos por delante o vencidos, ordenados por urgencia. */
fun Hogar.saludPendiente(): List<Salud> {
    val todo = salud
    val cumplidos = todo.mapNotNull { it.cumple }.toSet()
    return todo.filter { r ->
        val proxima = r.proxima ?: return@filter false
        // Aunque no se haya usado «Ya se hizo», un registro posterior de lo mismo deja sin efecto
        // al anterior.
        r.id !in cumplidos && todo.none { s ->
            val hecho = s.fecha
            s.id != r.id && s.grupo == r.grupo && hecho != null &&
                (r.fecha?.let { hecho > it } ?: (hecho >= proxima))
        }
    }.sortedWith(compareBy({ it.proxima }, { it.id }))
}

/** Lo que ya se hizo, lo último primero. */
fun Hogar.hechas(cuales: (ClaseSalud) -> Boolean) = salud.filter { it.fecha != null && cuales(it.clase) }

/** Lo que va bajo el nombre en el carnet, una cosa por línea. */
fun Hogar.renglones(s: Salud): List<String> = listOf(
    listOf(s.producto, this[s.idPeso]?.let { kilos(Peso(it).kg) }),
    listOf(s.serie?.let { "Serie $it" }, s.vence?.let { "vence ${fechaCorta(it)}" }),
    listOf(s.lugar), listOf(s.nota),
).map { it.filterNotNull().joinToString(" · ") }.filter { it.isNotEmpty() }

/** Cuánto hizo cada persona en los últimos siete días, contando hoy. */
fun Hogar.reparto(ahora: Long): Map<String, Reparto> {
    val hoy = ahora.dia()
    val rango = hoy.minusDays(6).toString()..hoy.toString()
    val cuenta = HashMap<String, Reparto>()
    for (h in hechos) {
        val quien = h.persona
        if (h.fecha !in rango || quien == null) continue
        val r = cuenta.getOrPut(quien) { Reparto() }
        if (h.clase == Clase.COMIDA) r.comidas++
        if (h.clase == Clase.PASEO) {
            r.paseos++
            r.caminado += h.duracion ?: 0
        }
    }
    return cuenta
}

// Avisos

data class Aviso(val cuando: Long, val titulo: String, val cuerpo: String)

/**
 * Los avisos de este teléfono después de [desde], en orden. Se calcula cada vez con los datos del
 * momento: lo que ya se marcó deja de estar.
 */
fun planear(hogares: List<Pair<Hogar, String?>>, ahora: Long, desde: Long = ahora): List<Aviso> {
    val avisos = ArrayList<Aviso>()
    for ((hogar, yo) in hogares) {
        val nombre = hogar.mascota?.nombre ?: "Tu mascota"
        val rol = hogar.persona(yo)?.rol
        // A la veterinaria no le toca ni el desayuno ni recordar los controles.
        if (rol == Rol.VETERINARIA) continue
        if (rol != Rol.CUIDADOR) {
            for (s in hogar.saludPendiente()) {
                val dia = leerDia(s.proxima) ?: continue
                for ((antes, texto) in listOf(7L to "Es en una semana.", 1L to "Es mañana.", 0L to "Es hoy.")) {
                    avisos += Aviso(dia.minusDays(antes).a("10:00"), "${s.titulo} de $nombre", texto)
                }
            }
        }
        for (i in -1L..7L) {
            for (t in hogar.tareas(ahora.dia().plusDays(i), ahora)) {
                // Con turno, suena solo donde corresponde. Sin turno, a todos.
                val ajeno = t.responsable?.takeIf { it.id != yo }
                if (!t.falta || (ajeno != null && rol != Rol.DUENO)) continue
                val titulo = when (t.rutina.clase) {
                    Clase.COMIDA -> "$nombre tiene hambre: ${t.rutina.titulo.lowercase()}"
                    Clase.PASEO -> "Hora de pasear a $nombre"
                    Clase.MEDICAMENTO -> "${t.rutina.titulo} de $nombre"
                    Clase.OTRA -> "${t.rutina.titulo} · $nombre"
                }
                if (ajeno == null) avisos += Aviso(t.cuando, titulo, t.rutina.detalle ?: "Márcalo en Pulga cuando esté listo.")
                // Que nadie lo haya hecho les importa a los dueños aunque no les tocara.
                avisos += Aviso(
                    t.cuando + 30 * MINUTO, "${t.rutina.titulo} sin marcar",
                    (ajeno?.let { "Le tocaba a ${it.nombre}. " } ?: "") + "Si ya se hizo, márcalo en Pulga.")
            }
        }
    }
    return avisos.filter { it.cuando > desde }.sortedBy { it.cuando }
}

// Textos

private val DIAS = listOf("lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo")
private val MESES = listOf(
    "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre",
    "noviembre", "diciembre")

fun contar(n: Int, uno: String, varios: String) = "$n ${if (n == 1) uno else varios}"

fun mesCorto(d: LocalDate) = "${d.dayOfMonth} ${MESES[d.monthValue - 1].take(3)}"
fun fechaCorta(iso: String?) = leerDia(iso)?.let { "${mesCorto(it)} ${it.year}" } ?: ""
fun fechaLarga(d: LocalDate) =
    "${DIAS[d.dayOfWeek.value - 1]} ${d.dayOfMonth} de ${MESES[d.monthValue - 1]}"
        .replaceFirstChar { it.uppercase() }
fun nombreDia(d: Int) = DIAS[d - 1].replaceFirstChar { it.uppercase() }

fun cuantoFalta(iso: String, ahora: Long): String {
    val n = ChronoUnit.DAYS.between(ahora.dia(), leerDia(iso) ?: return "").toInt()
    return when {
        n == 0 -> "Es hoy"
        n == 1 -> "Mañana"
        n == -1 -> "Venció ayer"
        n < 0 -> "Venció hace ${-n} días"
        n < 60 -> "En $n días"
        else -> "En ${(n / 30.4).roundToInt()} meses"
    }
}

fun edad(nacimiento: String?, ahora: Long): String? {
    val nacio = leerDia(nacimiento) ?: return null
    val hoy = ahora.dia()
    if (nacio > hoy) return null
    val meses = ChronoUnit.MONTHS.between(nacio, hoy).toInt()
    if (meses < 2) return contar(ChronoUnit.WEEKS.between(nacio, hoy).toInt(), "semana", "semanas")
    if (meses < 12) return contar(meses, "mes", "meses")
    val anos = contar(meses / 12, "año", "años")
    return if (meses % 12 == 0) anos else "$anos y ${contar(meses % 12, "mes", "meses")}"
}

fun duracionTexto(ms: Long): String {
    val minutos = ms / MINUTO
    return if (minutos >= 60) "${minutos / 60} h ${minutos % 60} min" else "$minutos min"
}

fun numero(kg: Double): String {
    val decimas = (kg * 10).roundToInt()
    return if (decimas % 10 == 0) "${decimas / 10}" else "${decimas / 10},${decimas % 10}"
}

/** Con un espacio que no se corta, para que «kg» no quede solo en otra línea. */
fun kilos(kg: Double) = "${numero(kg)}\u00a0kg"

/** "12,5" y "12.5" valen lo mismo. */
fun leerKilos(texto: String): Double? =
    texto.trim().replace(',', '.').toDoubleOrNull()?.takeIf { it > 0 && it < 200 }

fun Hogar.detalle(h: Hecho, conNota: Boolean = true) = listOfNotNull(
    h.inicio.hora(), persona(h.persona)?.nombre ?: "Alguien", h.duracion?.let(::duracionTexto),
    if (h.pipi) "pipí" else null, if (h.popo) "popó" else null, h.nota.takeIf { conNota },
).joinToString(" · ")

fun Hogar.cuantasFotos(h: Hecho): String? {
    val fotos = fotosDe(h.id)
    val videos = fotos.count { it.esVideo }
    return listOf(fotos.size - videos to "foto", videos to "video").filter { it.first > 0 }
        .joinToString(" y ") { (n, que) -> if (n == 1) "1 $que" else "$n ${que}s" }.oNada()
}

/**
 * Un horario nuevo cuya hora ya pasó parte mañana: si no, aparecería atrasado al guardarlo. Hoy se ve
 * igual, ver [Tarea.yaPaso].
 */
fun primerDia(hora: String, ahora: Long): String =
    ahora.dia().let { if (it.a(hora) < ahora) it.plusDays(1) else it }.toString()
