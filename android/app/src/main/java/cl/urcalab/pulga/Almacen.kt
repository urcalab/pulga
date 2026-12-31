package cl.urcalab.pulga

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import org.json.JSONArray
import org.json.JSONObject

/** Lo que es de este teléfono y nunca se comparte. */
class Ajustes(
    var equipo: String = nuevoId().take(8),
    var hogarActivo: String? = null,
    /** Quién es el dueño de este teléfono en cada hogar. */
    val yo: MutableMap<String, String> = HashMap(),
    /** Se guarda para que cerrar la app no corte el paseo. */
    var paseo: PaseoEnCurso? = null,
    /** La última ficha que mandó este teléfono, por hogar. */
    val fichas: MutableMap<String, FichaEnviada> = HashMap(),
    /** Secretos de fichas que hay que borrar del servidor. */
    var fichasPorBorrar: List<String> = emptyList(),
)

/** Para un video a medio hacer. Los que quedan botados se borran al volver a abrir la app, ver [App]. */
fun temporal(): File = File.createTempFile("pulga", ".$TEMPORAL")
const val TEMPORAL = "video"

data class FichaEnviada(val secreto: String, val contenido: String)

/**
 * Guarda todo en archivos JSON dentro de la carpeta privada de la app. En [cache] van las fotos que
 * ya están en el servidor: si falta espacio, el teléfono las borra y se vuelven a bajar.
 */
class Almacen(private val carpeta: File, private val cache: File = File(carpeta, "cache")) {
    private val ajustes = File(carpeta, "ajustes.json")
    private val hogares = File(carpeta, "hogares")
    private fun archivo(id: String) = File(hogares, "$id.json")

    fun leerAjustes(): Ajustes {
        val j = leer(ajustes) ?: return Ajustes()
        val yo = j.optJSONObject("yo") ?: JSONObject()
        val fichas = j.optJSONObject("fichas") ?: JSONObject()
        return Ajustes(
            j.optString("equipo").ifEmpty { nuevoId().take(8) }, j.opt("hogarActivo") as? String,
            yo.keys().asSequence().associateWithTo(HashMap()) { yo.getString(it) },
            PaseoEnCurso.leer(j.optJSONObject("paseo")),
            fichas.keys().asSequence().associateWithTo(HashMap()) {
                fichas.getJSONObject(it).run { FichaEnviada(getString("secreto"), getString("contenido")) }
            },
            j.optJSONArray("fichasPorBorrar").textos())
    }

    fun guardar(a: Ajustes) = escribir(
        ajustes,
        datos(
            "equipo" to a.equipo, "hogarActivo" to a.hogarActivo, "yo" to JSONObject(a.yo as Map<*, *>),
            "paseo" to a.paseo?.json(),
            "fichas" to JSONObject(a.fichas.mapValues { (_, f) ->
                datos("secreto" to f.secreto, "contenido" to f.contenido)
            } as Map<*, *>),
            "fichasPorBorrar" to JSONArray(a.fichasPorBorrar)))

    fun leerHogares(): MutableList<Hogar> =
        hogares.listFiles { f -> f.extension == "json" }.orEmpty().sorted().mapNotNullTo(ArrayList()) { f ->
            val j = leer(f) ?: return@mapNotNullTo null
            Hogar(
                f.nameWithoutExtension, j.optJSONArray("registros").objetos().mapNotNull(Registro::leer),
                Enlace.leer(j.optJSONObject("enlace")), j.optJSONArray("pendientes").textos(),
                j.optJSONArray("novedades").objetos().map(Novedad::leer))
        }

    /** Los datos y lo que falta subir van juntos: nunca quedan desfasados. */
    fun guardar(h: Hogar) = escribir(
        archivo(h.id),
        datos(
            "version" to 1, "registros" to JSONArray(h.todos.map { it.json() }),
            "enlace" to h.enlace?.json(), "pendientes" to JSONArray(h.pendientes),
            "novedades" to JSONArray(h.novedades.map { it.json() })))

    fun borrar(id: String) {
        archivo(id).delete()
        sinSubir(id).deleteRecursively()
        subidas(id).deleteRecursively()
    }

    // Fotos de paseos

    /** Lo que hay en esta carpeta es lo que falta subir. */
    private fun sinSubir(hogar: String) = File(carpeta, "fotos/$hogar")
    private fun subidas(hogar: String) = File(cache, "fotos/$hogar")

    fun foto(id: String, hogar: String): ByteArray? =
        listOf(sinSubir(hogar), subidas(hogar)).firstNotNullOfOrNull { c ->
            runCatching { File(c, id).readBytes() }.getOrNull()
        }

    fun guardarFoto(jpg: ByteArray, id: String, hogar: String, subida: Boolean = false) =
        escribir(File(if (subida) subidas(hogar) else sinSubir(hogar), id), jpg)

    fun fotoSubida(id: String, hogar: String) { File(sinSubir(hogar), id).delete() }

    /** El video de una portada, si está en el teléfono. */
    fun video(id: String, hogar: String): File? =
        listOf(sinSubir(hogar), subidas(hogar)).map { File(it, FotoHecho.delVideo(id)) }.firstOrNull { it.exists() }

    /** Lo mueve desde [origen]: no queda copia allá. */
    fun guardarVideo(origen: File, id: String, hogar: String, subido: Boolean = false) {
        val destino = File(if (subido) subidas(hogar) else sinSubir(hogar), FotoHecho.delVideo(id))
        Files.createDirectories(destino.parentFile!!.toPath())
        Files.move(origen.toPath(), destino.toPath(), StandardCopyOption.REPLACE_EXISTING)
    }

    /** Con su video, si tiene. */
    fun borrarFoto(id: String, hogar: String) {
        for (c in listOf(sinSubir(hogar), subidas(hogar))) {
            File(c, id).delete()
            File(c, FotoHecho.delVideo(id)).delete()
        }
    }

    fun fotosSinSubir(hogar: String) = nombres(sinSubir(hogar)).filter { !it.endsWith(FotoHecho.SUFIJO) }
    /** Los ids de sus portadas. */
    fun videosSinSubir(hogar: String) =
        nombres(sinSubir(hogar)).filter { it.endsWith(FotoHecho.SUFIJO) }.map { it.removeSuffix(FotoHecho.SUFIJO) }
    fun fotosGuardadas(hogar: String) =
        (nombres(sinSubir(hogar)) + nombres(subidas(hogar))).map { it.removeSuffix(FotoHecho.SUFIJO) }.distinct()

    private fun nombres(c: File) = c.list().orEmpty().sorted()

    private fun escribir(destino: File, json: JSONObject) = escribir(destino, json.toString().toByteArray())

    /** Atómico: si el teléfono se apaga a la mitad, queda la versión anterior. */
    private fun escribir(destino: File, contenido: ByteArray) {
        Files.createDirectories(destino.parentFile!!.toPath())
        val nuevo = File(destino.path + ".nuevo")
        nuevo.writeBytes(contenido)
        Files.move(
            nuevo.toPath(), destino.toPath(), StandardCopyOption.ATOMIC_MOVE,
            StandardCopyOption.REPLACE_EXISTING)
    }

    private fun leer(f: File): JSONObject? = runCatching { JSONObject(f.readText()) }.getOrNull()
}
