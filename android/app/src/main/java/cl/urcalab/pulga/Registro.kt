package cl.urcalab.pulga

import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

/** Son textos y no un enum para conservar, sin entenderlos, los tipos que agregue una versión nueva. */
object Tipo {
    const val MASCOTA = "mascota"
    const val PERSONA = "persona"
    const val RUTINA = "rutina"
    const val HECHO = "hecho"
    const val SALUD = "salud"
    const val VETERINARIO = "veterinario"
    const val PESO = "peso"
    const val FOTO = "foto"
    /** Partió siendo solo de paseos. */
    const val FOTO_HECHO = "foto-paseo"
    const val QUITADA = "quitada"
    /** La foto de una persona. Aparte de su registro, que solo cambian los dueños. */
    const val CARA = "foto-persona"
    const val MANADA = "foto-manada"
    const val FICHA = "ficha"
}

/**
 * Versión de un registro. Se ordena por hora, después por contador y al final por equipo, así dos
 * teléfonos siempre eligen la misma ganadora.
 */
data class Marca(val ms: Long, val n: Int, val equipo: String) : Comparable<Marca> {
    override fun compareTo(other: Marca) =
        compareValuesBy(this, other, Marca::ms, Marca::n, Marca::equipo)

    override fun toString() = "$ms.$n.$equipo"

    companion object {
        /** Siempre posterior a [previa], aunque la hizo un teléfono con el reloj adelantado. */
        fun nueva(equipo: String, previa: Marca?, ahora: Long) =
            if (previa != null && ahora <= previa.ms) Marca(previa.ms, previa.n + 1, equipo)
            else Marca(ahora, 0, equipo)

        fun leer(texto: String): Marca? {
            val p = texto.split(".")
            if (p.size != 3) return null
            return Marca(p[0].toLongOrNull() ?: return null, p[1].toIntOrNull() ?: return null, p[2])
        }
    }
}

/**
 * La unidad mínima que se guarda y se sincroniza. Cada teléfono tiene su copia completa y funciona
 * solo con ella. Borrar deja una lápida. [datos] no se modifica nunca después de creado.
 */
class Registro(
    val id: String,
    val tipo: String,
    val datos: JSONObject,
    val marca: Marca,
    val borrado: Boolean = false,
) {
    fun json(): JSONObject =
        JSONObject().put("id", id).put("t", tipo).put("m", marca.toString()).put("d", datos).also {
            if (borrado) it.put("x", 1)
        }

    fun texto(campo: String): String? = (datos.opt(campo) as? String)?.takeIf { it.isNotBlank() }
    fun numero(campo: String): Double? = (datos.opt(campo) as? Number)?.toDouble()
    fun largo(campo: String): Long? = (datos.opt(campo) as? Number)?.toLong()
    fun si(campo: String) = datos.opt(campo) == true

    companion object {
        fun leer(j: JSONObject?): Registro? {
            return Registro(
                j?.opt("id") as? String ?: return null,
                j.opt("t") as? String ?: return null,
                j.optJSONObject("d") ?: JSONObject(),
                Marca.leer(j.opt("m") as? String ?: return null) ?: return null,
                j.optInt("x") == 1,
            )
        }
    }
}

fun nuevoId() = UUID.randomUUID().toString()

/** Vacío es lo mismo que no estar: así un campo borrado desaparece del registro. */
fun String?.oNada(): String? = this?.trim()?.ifEmpty { null }

fun datos(vararg campos: Pair<String, Any?>) =
    JSONObject().also { j -> campos.forEach { (k, v) -> j.put(k, v ?: JSONObject.NULL) } }

fun JSONArray?.textos(): List<String> =
    if (this == null) emptyList() else (0 until length()).mapNotNull { opt(it) as? String }

fun JSONArray?.objetos(): List<JSONObject> =
    if (this == null) emptyList() else (0 until length()).mapNotNull { optJSONObject(it) }
