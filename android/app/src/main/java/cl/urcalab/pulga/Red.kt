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
fun interface Red {
    /** [ruta] parte después de /v1/. Lanza [IOException] solo si no hubo respuesta. */
    fun pedir(metodo: String, ruta: String, token: String, cuerpo: JSONObject?): Respuesta
}

class RedPulga(private val espera: Int = 20_000) : Red {
    override fun pedir(metodo: String, ruta: String, token: String, cuerpo: JSONObject?): Respuesta {
        val c = URL("https://pulga.urcalab.com/v1/$ruta").openConnection() as HttpURLConnection
        try {
            c.requestMethod = metodo
            c.connectTimeout = espera
            c.readTimeout = espera
            c.useCaches = false
            c.setRequestProperty("Authorization", "Bearer $token")
            if (cuerpo != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(cuerpo.toString().toByteArray()) }
            }
            val estado = c.responseCode
            val texto = (if (estado < 400) c.inputStream else c.errorStream)
                ?.use { it.readBytes().decodeToString() } ?: ""
            return Respuesta(estado, JSONObject(texto))
        } catch (e: JSONException) {
            // Una respuesta que no es JSON viene de otro lado, como el wifi de un hotel.
            throw IOException(e)
        } finally {
            c.disconnect()
        }
    }
}
