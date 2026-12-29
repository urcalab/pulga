package cl.urcalab.pulga

import java.io.IOException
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
}

class RedPulga(private val espera: Int = 20_000) : Red {
    override fun pedir(metodo: String, ruta: String, token: String, cuerpo: JSONObject?) =
        respuesta(mandar(metodo, ruta, token, "application/json", cuerpo?.toString()?.toByteArray()))

    override fun subir(ruta: String, token: String, datos: ByteArray) =
        respuesta(mandar("PUT", ruta, token, "application/octet-stream", datos))

    override fun bajar(ruta: String, token: String) =
        mandar("GET", ruta, token).takeIf { it.first == 200 }?.second

    private fun respuesta(r: Pair<Int, ByteArray>) = try {
        Respuesta(r.first, JSONObject(r.second.decodeToString()))
    } catch (e: JSONException) {
        // Una respuesta que no es JSON viene de otro lado, como el wifi de un hotel.
        throw IOException(e)
    }

    private fun mandar(
        metodo: String, ruta: String, token: String, tipo: String = "", cuerpo: ByteArray? = null,
    ): Pair<Int, ByteArray> {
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
                c.setFixedLengthStreamingMode(cuerpo.size)
                c.outputStream.use { it.write(cuerpo) }
            }
            val estado = c.responseCode
            return estado to
                ((if (estado < 400) c.inputStream else c.errorStream)?.use { it.readBytes() } ?: ByteArray(0))
        } finally {
            c.disconnect()
        }
    }
}
