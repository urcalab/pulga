package cl.urcalab.pulga

import java.security.SecureRandom
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import org.json.JSONArray
import org.json.JSONObject

/**
 * Lo que este teléfono necesita para sincronizar un hogar. Se crea al invitar a alguien: antes de
 * eso nada sale del teléfono.
 */
class Enlace(
    /** Identifica a este teléfono ante el servidor, que solo guarda su huella. */
    val token: String = Secreto.nuevo(),
    /** Cifra los datos. El servidor nunca la recibe. */
    val clave: String = Secreto.nuevo(),
    var creada: Boolean = false,
    /** Hasta dónde se ha recibido. */
    var hasta: Long = 0,
    /** Personas borradas a las que falta cortarles el acceso. */
    var porSacar: List<String> = emptyList(),
    /** Alguien sacó a este teléfono de la manada. */
    var fuera: Boolean = false,
    /** A dónde el servidor sabe que tiene que mandarle notificaciones. */
    var push: String? = null,
) {
    fun json(): JSONObject = datos(
        "token" to token, "clave" to clave, "creada" to creada, "hasta" to hasta,
        "porSacar" to JSONArray(porSacar), "fuera" to fuera,
        "push" to push)

    companion object {
        fun leer(j: JSONObject?) = j?.let {
            Enlace(
                it.getString("token"), it.getString("clave"), it.optBoolean("creada"),
                it.optLong("hasta"), it.optJSONArray("porSacar").textos(), it.optBoolean("fuera"),
                it.opt("push") as? String)
        }
    }
}

object Secreto {
    /** 32 bytes al azar en base64url. */
    fun nuevo(): String =
        Base64.getUrlEncoder().withoutPadding()
            .encodeToString(ByteArray(32).also { SecureRandom().nextBytes(it) })
}

/**
 * AES-256-GCM. El hogar y el id van autenticados: el servidor no puede hacer pasar un registro por
 * otro. El iPhone hace lo mismo; ver ejemplos/cifrado.json.
 */
class Cifrado(clave: String, private val hogar: String) {
    private val clave = SecretKeySpec(Base64.getUrlDecoder().decode(clave), "AES")

    private fun cifra(modo: Int, iv: ByteArray, id: String) =
        Cipher.getInstance("AES/GCM/NoPadding").also {
            it.init(modo, clave, GCMParameterSpec(128, iv))
            it.updateAAD("$hogar/$id".toByteArray())
        }

    fun cerrar(r: Registro): String {
        val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }
        val cerrado = cifra(Cipher.ENCRYPT_MODE, iv, r.id).doFinal(r.json().toString().toByteArray())
        return Base64.getEncoder().encodeToString(iv + cerrado)
    }

    /** Nulo si no se puede leer o viene cambiado. */
    fun abrir(contenido: String, id: String): Registro? = try {
        val b = Base64.getDecoder().decode(contenido)
        val abierto = cifra(Cipher.DECRYPT_MODE, b.copyOf(12), id).doFinal(b, 12, b.size - 12)
        Registro.leer(JSONObject(String(abierto)))?.takeIf { it.id == id }
    } catch (_: Exception) {
        null
    }
}

/** Todo va después del «#», que el navegador no le manda al servidor. */
data class Invitacion(val hogar: String, val codigo: String, val clave: String) {
    val url get() = "https://pulga.urcalab.com/i#$hogar.$codigo.$clave"

    companion object {
        private const val SECRETO = "([A-Za-z0-9_-]{43})"
        private val FORMA = Regex(
            "(?:https://pulga\\.urcalab\\.com/i|pulga://i/?)#([A-Za-z0-9-]{8,64})\\.$SECRETO\\.$SECRETO(?![A-Za-z0-9_-])")

        /** Acepta el enlace solo o dentro de un mensaje pegado entero. */
        fun leer(texto: String?): Invitacion? {
            val (hogar, codigo, clave) = FORMA.find(texto ?: "")?.destructured ?: return null
            return Invitacion(hogar, codigo, clave)
        }
    }
}
