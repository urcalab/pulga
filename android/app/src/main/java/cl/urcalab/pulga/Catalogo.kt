package cl.urcalab.pulga

import java.text.Normalizer
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.roundToInt

/**
 * Razas, condiciones y vacunas conocidas. Lo usan las sugerencias al escribir y la ficha: ver
 * comun/catalogo.json, el mismo del iPhone y del servidor.
 */
object Catalogo {
    private val json by lazy {
        JSONObject(Catalogo::class.java.getResourceAsStream("/catalogo.json")!!.use { it.readBytes().decodeToString() })
    }
    val condiciones by lazy { json.getJSONArray("condiciones").textos() }

    fun razas(especie: String?) = json.getJSONObject("razas").optJSONArray(codigo(especie ?: "")).textos()
    fun salud(clase: ClaseSalud) = json.getJSONObject("salud").optJSONArray(clase.clave).textos()

    /** "Óctuple" → "octuple" */
    fun codigo(texto: String) =
        Normalizer.normalize(texto, Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase()
            .replace(Regex("[^a-z0-9]+"), "-").trim('-')

    /** El código, solo si está en la lista. */
    fun buscar(texto: String?, lista: List<String>): String? {
        val c = codigo(texto ?: return null)
        val codigos = lista.map(::codigo)
        return listOf(c, json.getJSONObject("alias").optString(c)).firstOrNull { it in codigos }
    }

    fun especie(texto: String?) = buscar(texto, json.getJSONArray("especies").textos()) ?: "otro"
}

val Hogar.idFicha get() = mascota?.let { "ficha-${it.id}" }

/**
 * Con qué se guarda la ficha en el servidor. Lo comparten los dueños, y si no existe la ficha no se
 * manda.
 */
val Hogar.secretoFicha get() = this[idFicha]?.texto("secreto")

/**
 * Lo único que Urcalab puede leer. Sin nombres, chip, notas ni fotos, con meses en vez de días, y sin
 * nada escrito a mano que no esté en el catálogo.
 */
fun Hogar.ficha(): JSONObject? {
    val m = mascota ?: return null
    fun mes(iso: String?) = leerDia(iso)?.toString()?.take(7)
    val porMes = pesos.filter { it.kg > 0 }
        .mapNotNull { p -> mes(p.fecha)?.let { it to (p.kg * 10).roundToInt() / 10.0 } }.toMap().toSortedMap()
    val tratamientos = listOf(ClaseSalud.VACUNA, ClaseSalud.ANTIPARASITARIO, ClaseSalud.MEDICAMENTO, ClaseSalud.CIRUGIA)
    return JSONObject()
        .put("especie", Catalogo.especie(m.especie))
        .putOpt("raza", m.raza?.let { Catalogo.buscar(it, Catalogo.razas(m.especie)) ?: "otra" })
        .putOpt("sexo", m.sexo?.lowercase()?.takeIf { it in listOf("hembra", "macho") })
        .putOpt("nacimiento", mes(m.nacimiento))
        .putOpt("esterilizada", true.takeIf { m.esterilizada })
        .put("condiciones", JSONArray(
            (m.condiciones ?: "").replace(" y ", ",").split(',', ';', '.', '\n')
                .mapNotNull { Catalogo.buscar(it, Catalogo.condiciones) }.toSortedSet()))
        .put("pesos", JSONArray(porMes.map { JSONObject().put("mes", it.key).put("kg", it.value) }))
        .put("salud", JSONArray(
            salud.reversed().filter { it.clase in tratamientos && (mes(it.fecha) ?: mes(it.proxima)) != null }.map {
                JSONObject().put("clase", it.clase.clave)
                    .putOpt("producto", Catalogo.buscar(it.titulo, Catalogo.salud(it.clase)))
                    .putOpt("mes", mes(it.fecha)).putOpt("proxima", mes(it.proxima))
            }))
}
