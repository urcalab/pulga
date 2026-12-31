package cl.urcalab.pulga

import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONException
import org.json.JSONObject

/** Un mensaje que se le puede mostrar a la persona. */
class Problema(override val message: String) : Exception(message)

const val SIN_CONEXION = "No hay conexión. Revisa internet e intenta de nuevo."

class Respuesta(val estado: Int, val json: JSONObject)

/** El servidor, o uno de mentira en las pruebas. */
interface Red {
    /** [ruta] parte después de /v1/. Lanza [IOException] solo si no hubo respuesta. */
    fun pedir(metodo: String, ruta: String, token: String, cuerpo: JSONObject?): Respuesta
    /** Una foto ya cifrada. */
    fun subir(ruta: String, token: String, datos: ByteArray): Respuesta
    /** Nulo si no está. */
    fun bajar(ruta: String, token: String): ByteArray?
    /** Un video ya cifrado, de archivo a archivo. */
    fun subir(ruta: String, token: String, archivo: File): Respuesta
    /** Falso si no está. */
    fun bajar(ruta: String, token: String, en: File): Boolean
}

class RedPulga(private val espera: Int = 20_000) : Red {
    override fun pedir(metodo: String, ruta: String, token: String, cuerpo: JSONObject?) =
        mandar(metodo, ruta, token, "application/json", cuerpo?.toString()?.toByteArray(), ::respuesta)

    override fun subir(ruta: String, token: String, datos: ByteArray) =
        mandar("PUT", ruta, token, BYTES, datos, ::respuesta)

    override fun bajar(ruta: String, token: String) =
        mandar("GET", ruta, token) { estado, r -> if (estado == 200) r?.readBytes() else null }

    override fun subir(ruta: String, token: String, archivo: File) = archivo.inputStream().use {
        mandar("PUT", ruta, token, BYTES, archivo.length(), it, ::respuesta)
    }

    override fun bajar(ruta: String, token: String, en: File) = mandar("GET", ruta, token) { estado, r ->
        if (estado != 200 || r == null) false
        else {
            en.outputStream().use { r.copyTo(it) }
            true
        }
    }

    private fun respuesta(estado: Int, r: InputStream?) = try {
        Respuesta(estado, JSONObject(r?.readBytes()?.decodeToString().orEmpty()))
    } catch (e: JSONException) {
        // Una respuesta que no es JSON viene de otro lado, como el wifi de un hotel.
        throw IOException(e)
    }

    private fun <T> mandar(
        metodo: String, ruta: String, token: String, tipo: String = "", cuerpo: ByteArray? = null,
        leer: (Int, InputStream?) -> T,
    ) = mandar(metodo, ruta, token, tipo, cuerpo?.size?.toLong() ?: 0, cuerpo?.inputStream(), leer)

    private fun <T> mandar(
        metodo: String, ruta: String, token: String, tipo: String, largo: Long, cuerpo: InputStream?,
        leer: (Int, InputStream?) -> T,
    ): T {
        val c = URL("https://pulga.urcalab.com/v1/$ruta").openConnection() as HttpURLConnection
        try {
            c.requestMethod = metodo
            c.connectTimeout = espera
            c.readTimeout = espera
            c.useCaches = false
            c.setRequestProperty("Authorization", "Bearer $token")
            if (cuerpo != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", tipo)
                c.setFixedLengthStreamingMode(largo)
                c.outputStream.use { cuerpo.copyTo(it) }
            }
            val estado = c.responseCode
            return (if (estado < 400) c.inputStream else c.errorStream).use { leer(estado, it) }
        } finally {
            c.disconnect()
        }
    }

    private companion object { const val BYTES = "application/octet-stream" }
}
