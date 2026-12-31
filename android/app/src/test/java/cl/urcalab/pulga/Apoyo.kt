package cl.urcalab.pulga

import java.io.File
import java.io.IOException
import java.time.LocalDateTime
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject

fun hora(h: Int, m: Int = 0, dia: Int = 28, mes: Int = 12, ano: Int = 2026): Long =
    LocalDateTime.of(ano, mes, dia, h, m).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()

fun Hogar.poner(
    tipo: String, id: String?, cambios: JSONObject, equipo: String = "A", ahora: Long = hora(8),
) = guardar(tipo, cambios, id, equipo, ahora)

/** Para comparar dos teléfonos: mismos registros, mismas versiones. */
val Hogar.foto get() = todos.map { "${it.id} ${it.marca} ${it.borrado}" }

fun ejemplo(nombre: String) =
    JSONObject(Hogar::class.java.getResource("/$nombre")!!.readText())

@JvmName("soloFotos") fun Pulga.agregarFotos(jpgs: List<ByteArray>) = agregarFotos(jpgs.map { Captura(it) })
@JvmName("soloFotos") fun Pulga.agregarFotos(jpgs: List<ByteArray>, h: Hecho) = agregarFotos(jpgs.map { Captura(it) }, h)

/** Un archivo temporal con eso adentro. */
fun archivo(datos: ByteArray): File = temporal().apply { writeBytes(datos) }

/** Lo mismo que hace servidor/src/index.js, en memoria. */
class ServidorDeMentira : Red {
    class Fila(val id: String, val autor: String, val rol: String, val contenido: String, val privado: Boolean, val seq: Long)
    val miembros = HashMap<String, Pair<String, String>>()
    val invitaciones = HashMap<String, Pair<String, String>>()
    val filas = ArrayList<Fila>()
    var sinSenal = false
    /** Atiende el pedido pero la respuesta no llega. */
    var cortarRespuesta = false
    var alSincronizar: (() -> Unit)? = null
    var pedidos = 0
    /** Secreto → ficha. */
    val fichas = HashMap<String, JSONObject>()
    val telefonos = HashMap<String, String>()
    /** Cifrados, como los ve el servidor. */
    var avisos = emptyList<JSONObject>()

    /** Cifradas, como las guarda el servidor. */
    val fotos = HashMap<String, Pair<String, ByteArray>>()
    var sinEspacio = false
    var alSubir: (() -> Unit)? = null

    override fun subir(ruta: String, token: String, datos: ByteArray): Respuesta {
        if (sinSenal) throw IOException()
        val yo = miembros[token] ?: return Respuesta(401, JSONObject())
        if (sinEspacio) return Respuesta(413, JSONObject())
        fotos[ruta.substringAfterLast("/")] = yo.first to datos
        alSubir?.let { alSubir = null; it() }
        return Respuesta(200, JSONObject())
    }

    override fun bajar(ruta: String, token: String): ByteArray? {
        if (sinSenal) throw IOException()
        return if (token in miembros) fotos[ruta.substringAfterLast("/")]?.second else null
    }

    override fun subir(ruta: String, token: String, archivo: File) = subir(ruta, token, archivo.readBytes())

    override fun bajar(ruta: String, token: String, en: File): Boolean {
        en.writeBytes(bajar(ruta, token) ?: return false)
        return true
    }

    override fun pedir(metodo: String, ruta: String, token: String, cuerpo: JSONObject?): Respuesta {
        if (sinSenal) throw IOException()
        pedidos++
        if (ruta == "fichas") {
            if (metodo == "PUT") fichas[token] = JSONObject("$cuerpo") else fichas.remove(token)
            return Respuesta(200, JSONObject())
        }
        val r = atender(metodo, ruta.split("/").drop(1), token, cuerpo ?: JSONObject())
        if (ruta.endsWith("/sync")) alSincronizar?.let { alSincronizar = null; it() }
        if (cortarRespuesta) {
            cortarRespuesta = false
            throw IOException()
        }
        // Ida y vuelta por texto, como en la red.
        return Respuesta(r.first, JSONObject(r.second.toString()))
    }

    private fun atender(metodo: String, p: List<String>, token: String, c: JSONObject): Pair<Int, JSONObject> {
        fun no(e: Int) = e to JSONObject()
        if (p.size == 1) {
            if (miembros.isEmpty()) miembros[token] = c.getString("persona") to "dueno"
            return no(if (token in miembros) 200 else 409)
        }
        if (p[1] == "entrar") {
            invitaciones.remove(c.getString("codigo"))?.let { i ->
                miembros.values.removeIf { it.first == i.first }
                miembros[token] = i
            }
            val m = miembros[token] ?: return no(410)
            return 200 to datos("persona" to m.first, "rol" to m.second)
        }
        val yo = miembros[token] ?: return no(401)
        if (p[1] == "invitaciones") {
            if (yo.second != "dueno") return no(403)
            invitaciones[c.getString("codigo")] = c.getString("persona") to c.getString("rol")
            return no(200)
        }
        if (p[1] == "miembros" && metodo == "POST") {
            if (yo.second != "dueno") return no(403)
            val rol = c.getString("rol")
            val antes = miembros.values.find { it.first == p[2] }?.second
            for (m in listOf(miembros, invitaciones)) m.replaceAll { _, v -> if (v.first == p[2]) v.first to rol else v }
            if (antes == "cuidador" && rol != "cuidador") filas.filter { it.privado }.forEach { f ->
                filas -= f
                filas += Fila(f.id, f.autor, f.rol, f.contenido, true, maxOf(f.seq, filas.maxOfOrNull { it.seq } ?: 0) + 1)
            }
            return no(200)
        }
        if (p[1] == "miembros") {
            miembros.values.removeIf { it.first == p[2] }
            return no(200)
        }
        if (p[1] == "fotos") {
            val f = fotos[p[2]]
            if (f != null && f.first != yo.first && yo.second != "dueno") return no(403)
            fotos.remove(p[2])
            fotos.remove(p[2] + "-video")
            return no(200)
        }
        if (p[1] == "telefono") {
            telefonos[yo.first] = c.getString("destino")
            return no(200)
        }
        avisos = avisos + c.getJSONArray("avisos").objetos()
        for (x in c.getJSONArray("cambios").objetos()) {
            // Antes de reemplazar: si era la última, su número no se repite.
            val seq = (filas.maxOfOrNull { it.seq } ?: 0) + 1
            filas.removeIf { it.id == x.getString("id") && it.autor == yo.first }
            filas += Fila(
                x.getString("id"), yo.first, yo.second, x.getString("contenido"), x.getBoolean("privado"),
                seq)
        }
        val nuevas = filas.filter { it.seq > c.getLong("desde") && (!it.privado || yo.second != "cuidador") }
        // Páginas chicas a propósito.
        val pagina = nuevas.take(3)
        return 200 to datos(
            "registros" to JSONArray(pagina.map {
                datos("id" to it.id, "autor" to it.autor, "rol" to it.rol, "contenido" to it.contenido)
            }),
            "hasta" to (pagina.lastOrNull()?.seq ?: c.getLong("desde")), "mas" to (nuevas.size > 3),
            "rol" to yo.second, "dentro" to JSONArray(miembros.values.map { it.first }.sorted()))
    }
}
