package cl.urcalab.pulga

import java.io.File
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

enum class Rol(val clave: String, val nombre: String, val explicacion: String) {
    DUENO("dueno", "Dueño/a", "Ve y edita todo, e invita a otras personas."),
    CUIDADOR(
        "cuidador", "Cuidador/a",
        "Ve la rutina, la ficha y las emergencias, y marca comidas y paseos. No ve las fotos de documentos."),
    VETERINARIA(
        "veterinaria", "Veterinaria/o",
        "Ve todo, y edita la ficha, la salud y el peso. No recibe avisos de la rutina.");

    /** Lo que puede cambiar, aparte de lo que esa misma persona marcó como hecho. */
    fun edita(tipo: String) = when (this) {
        DUENO -> true
        CUIDADOR -> false
        VETERINARIA -> tipo in setOf(Tipo.MASCOTA, Tipo.SALUD, Tipo.PESO, Tipo.FOTO, Tipo.VETERINARIO)
    }

    companion object {
        /** «familia» es como se guardaba antes. Un rol desconocido recibe el permiso mínimo. */
        fun leer(texto: String?) =
            if (texto == null || texto == "familia") DUENO
            else entries.find { it.clave == texto } ?: CUIDADOR
    }
}

enum class Clase(val clave: String, val nombre: String, val icono: Icono) {
    COMIDA("comida", "Comida", Icono.COMIDA),
    PASEO("paseo", "Paseo", Icono.HUELLA),
    MEDICAMENTO("medicamento", "Medicamento", Icono.REMEDIO),
    OTRA("otra", "Otra", Icono.LISTA);

    companion object { fun leer(t: String?) = entries.find { it.clave == t } ?: OTRA }
}

enum class ClaseSalud(val clave: String, val nombre: String, val icono: Icono) {
    VACUNA("vacuna", "Vacuna", Icono.VACUNA),
    ANTIPARASITARIO("antiparasitario", "Antiparasitario", Icono.BICHO),
    CONTROL("control", "Control veterinario", Icono.CONTROL),
    MEDICAMENTO("medicamento", "Tratamiento", Icono.REMEDIO),
    EXAMEN("examen", "Examen", Icono.EXAMEN),
    CIRUGIA("cirugia", "Cirugía", Icono.CIRUGIA),
    OTRA("otra", "Otro", Icono.NOTA);

    /** Lo que se le da a la mascota tiene dosis y marca; un control o un examen, no. */
    val seDa get() = this == VACUNA || this == ANTIPARASITARIO || this == MEDICAMENTO

    companion object { fun leer(t: String?) = entries.find { it.clave == t } ?: OTRA }
}

/** Un registro con nombre: le pone tipo y valores por defecto a sus campos. */
abstract class Vista(val r: Registro) { val id get() = r.id }

class Mascota(r: Registro) : Vista(r) {
    val nombre get() = r.texto("nombre") ?: "Tu mascota"
    val especie get() = r.texto("especie")
    val raza get() = r.texto("raza")
    val sexo get() = r.texto("sexo")
    val nacimiento get() = r.texto("nacimiento")
    val chip get() = r.texto("chip")
    val alergias get() = r.texto("alergias")
    val condiciones get() = r.texto("condiciones")
    val notas get() = r.texto("notas")
    val esterilizada get() = r.si("esterilizada")
    /** JPEG chico en base64. */
    val foto get() = r.texto("foto")
}

class Persona(r: Registro) : Vista(r) {
    val nombre get() = r.texto("nombre") ?: "Sin nombre"
    val telefono get() = r.texto("telefono")
    val rol get() = Rol.leer(r.texto("rol"))
    val color get() = r.largo("color")?.toInt() ?: 0

    /** Derivado, para que dos teléfonos no le guarden dos fotos. */
    val idCara get() = "cara-$id"

    companion object {
        const val LADO_CARA = 1024
    }
}

class Rutina(r: Registro) : Vista(r) {
    val clase get() = Clase.leer(r.texto("clase"))
    val titulo get() = r.texto("titulo") ?: clase.nombre
    val detalle get() = r.texto("detalle")
    /** "08:30" */
    val hora get() = r.texto("hora") ?: "09:00"
    /** Desde qué día corre, para no mostrar como atrasado lo que no existía. */
    val desde get() = r.texto("desde")
    /** 1 = lunes … 7 = domingo. */
    val dias: Set<Int>
        get() {
            val v = r.datos.optJSONArray("dias")
            if (v == null || v.length() == 0) return (1..7).toSet()
            return (0 until v.length()).mapNotNull { (v.opt(it) as? Number)?.toInt() }.toSet()
        }

    /** Día de la semana → id de la persona a la que le toca. */
    fun turno(dia: Int): String? = r.datos.optJSONObject("turnos")?.opt("$dia") as? String

    fun corre(dia: LocalDate) = toca(dia) && !parteDespues(dia)
    fun toca(dia: LocalDate) = dia.dayOfWeek.value in dias
    fun parteDespues(dia: LocalDate) = desde.let { it != null && it > dia.toString() }
}

/** Algo que se hizo de verdad: una comida servida o un paseo dado. */
class Hecho(r: Registro) : Vista(r) {
    val clase get() = Clase.leer(r.texto("clase"))
    val titulo get() = r.texto("titulo") ?: clase.nombre
    /** La rutina que cumple. Nulo si fue algo extra. */
    val rutina get() = r.texto("rutina")
    val fecha get() = r.texto("fecha") ?: ""
    val persona get() = r.texto("persona")
    val nota get() = r.texto("nota")
    val pipi get() = r.si("pipi")
    val popo get() = r.si("popo")
    val inicio get() = r.largo("inicio") ?: r.marca.ms
    /** En milisegundos. */
    val duracion get() = r.largo("fin")?.minus(inicio)
}

/** Lo que se dice al marcar algo, y que después se puede corregir. */
data class Detalles(
    val clase: Clase,
    val inicio: Long,
    /** En milisegundos y solo en los paseos. Nulo si no se sabe. */
    val duracion: Long? = null,
    val persona: String? = null,
    val pipi: Boolean = false,
    val popo: Boolean = false,
    val nota: String = "",
) {
    constructor(h: Hecho) : this(h.clase, h.inicio, h.duracion, h.persona, h.pipi, h.popo, h.nota ?: "")

    val minutos get() = duracion?.let { ((it + MINUTO / 2) / MINUTO).toInt() }

    /** Escribir los mismos minutos no pierde los segundos. */
    fun conMinutos(n: Int?) = if (n == minutos) this else copy(duracion = n?.times(MINUTO))
    fun conHora(hora: String) = if (hora == inicio.hora()) this else copy(inicio = inicio.dia().a(hora))

    fun datos(): JSONObject {
        val paseo = clase == Clase.PASEO
        return datos(
            "clase" to clase.clave, "inicio" to inicio,
            "fin" to duracion?.takeIf { paseo && it > 0 }?.plus(inicio), "persona" to persona,
            "pipi" to true.takeIf { paseo && pipi }, "popo" to true.takeIf { paseo && popo }, "nota" to nota.oNada())
    }
}

/**
 * Una tarea que ese día no iba. El horario sigue igual los demás días. Su id sale de los dos datos:
 * así dos teléfonos no la quitan dos veces.
 */
class Quitada(r: Registro) : Vista(r) {
    val rutina get() = r.texto("rutina")
    val fecha get() = r.texto("fecha")

    companion object { fun id(rutina: String, fecha: LocalDate) = "no-$rutina-$fecha" }
}

/**
 * Una foto de algo que se hizo. El registro dice de qué; la imagen va aparte, en un archivo con el
 * mismo id. Es un registro por foto para que dos personas puedan sumar a lo mismo sin pisarse.
 */
class FotoHecho(r: Registro) : Vista(r) {
    val hecho get() = r.texto("hecho")
    val persona get() = r.texto("persona")
    /** Ancho dividido en alto, para dejarle su lugar antes de que llegue. */
    val proporcion get() = r.numero("proporcion")
    /** Si se volvió a encuadrar. Si no, vale el que trae la imagen. */
    val recorte get() = Recorte.leer(r.texto("encuadre"))
    /** Cuándo se sumó. Encuadrarla de nuevo no la cambia de lugar. */
    val puesta get() = r.texto("puesta")?.let(Marca::leer) ?: r.marca
    /** Si lo es, la imagen es su portada y el video va en otro archivo, ver [delVideo]. */
    val esVideo get() = r.si("video")

    companion object {
        /** Los videos también cuentan. */
        const val MAXIMAS = 10
        const val SUFIJO = "-video"
        fun delVideo(id: String) = id + SUFIJO
        const val LADO = 1600
        val NOMBRE = Regex("[A-Za-z0-9-]{8,80}")
    }
}

/** Una foto o, si trae [video], la portada de uno. */
class Captura(val jpg: ByteArray, val video: File? = null)

class Salud(r: Registro) : Vista(r) {
    val clase get() = ClaseSalud.leer(r.texto("clase"))
    val titulo get() = r.texto("titulo") ?: clase.nombre
    /** Cuándo se hizo. Nulo si solo está agendado. */
    val fecha get() = r.texto("fecha")
    /** Cuándo toca (de nuevo). */
    val proxima get() = r.texto("proxima")
    /** El registro pendiente que este dejó hecho. */
    val cumple get() = r.texto("cumple")
    val nota get() = r.texto("nota")
    val lugar get() = r.texto("lugar")
    // Lo que trae el carnet de papel, con la etiqueta que se pega del frasco.
    val dosis get() = r.texto("dosis")
    val producto get() = r.texto("producto")
    val serie get() = r.texto("serie")
    val vence get() = r.texto("vence")
    /** «Séxtuple · 2ª dosis». */
    val conDosis get() = listOfNotNull(titulo, dosis).joinToString(" · ")
    /** La dosis anotada es la que ya se puso: sirve para lo que viene solo si aún no se hace. */
    val loQueToca get() = if (fecha == null) conDosis else titulo
    val grupo get() = "${clase.clave}|${titulo.trim().lowercase()}"
    /** La foto va aparte, con id derivado: así dos teléfonos no crean fotos duplicadas. */
    val idFoto get() = "foto-$id"
    /** Lo que pesaba ese día. Es un peso más de su curva, no una copia. */
    val idPeso get() = PESO_DE + id

    companion object { const val PESO_DE = "peso-" }
}

class Veterinario(r: Registro) : Vista(r) {
    val nombre get() = r.texto("nombre") ?: "Veterinario"
    val telefono get() = r.texto("telefono")
    val direccion get() = r.texto("direccion")
    val urgencia get() = r.si("urgencia")
}

class Peso(r: Registro) : Vista(r) {
    val fecha get() = r.texto("fecha") ?: ""
    val kg get() = r.numero("kg") ?: 0.0
}

data class PaseoEnCurso(
    val hogar: String, val inicio: Long, val rutina: String?,
    /** Las que se han sacado en el camino. */
    val fotos: List<String> = emptyList(),
) {
    fun json(): JSONObject =
        datos("hogar" to hogar, "inicio" to inicio, "rutina" to rutina, "fotos" to JSONArray(fotos))

    companion object {
        fun leer(j: JSONObject?) = j?.let {
            PaseoEnCurso(
                it.optString("hogar"), it.optLong("inicio"), it.opt("rutina") as? String,
                it.optJSONArray("fotos").textos())
        }
    }
}
