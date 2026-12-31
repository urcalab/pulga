package cl.urcalab.pulga

import java.io.DataInputStream
import java.io.File
import java.io.IOException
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
    /** Fotos borradas que falta borrar del servidor. */
    var fotosPorBorrar: List<String> = emptyList(),
    /** Persona → rol nuevo que falta contarle al servidor. */
    var porRol: Map<String, String> = emptyMap(),
    /** Las personas que ya entraron con su teléfono. */
    var dentro: List<String> = emptyList(),
) {
    fun json(): JSONObject = datos(
        "version" to VERSION, "token" to token, "clave" to clave, "creada" to creada, "hasta" to hasta,
        "porSacar" to JSONArray(porSacar), "fuera" to fuera,
        "push" to push, "fotosPorBorrar" to JSONArray(fotosPorBorrar),
        "porRol" to JSONObject(porRol), "dentro" to JSONArray(dentro))

    companion object {
        /** Sube al agregar un tipo de registro que un cuidador puede escribir. */
        private const val VERSION = 3

        fun leer(j: JSONObject?) = j?.let {
            Enlace(
                it.getString("token"), it.getString("clave"), it.optBoolean("creada"),
                // Las versiones anteriores no entendían las fotos de lo que se hace ni las de las
                // personas, y dejaron pasar las que subió un cuidador: se vuelve a recibir todo una vez.
                if (it.optInt("version") == VERSION) it.optLong("hasta") else 0,
                it.optJSONArray("porSacar").textos(), it.optBoolean("fuera"),
                it.opt("push") as? String, it.optJSONArray("fotosPorBorrar").textos(),
                it.optJSONObject("porRol")?.let { r -> r.keys().asSequence().associateWith(r::getString) } ?: emptyMap(),
                it.optJSONArray("dentro").textos())
        }
    }
}

object Secreto {
    /** 32 bytes al azar en base64url. */
    fun nuevo(): String =
        Base64.getUrlEncoder().withoutPadding()
            .encodeToString(ByteArray(32).also { SecureRandom().nextBytes(it) })
}

/** Lo que pesa cada trozo de un video antes de cifrarlo. */
private const val TROZO = 1 shl 20

/**
 * AES-256-GCM. El hogar y el id van autenticados: el servidor no puede hacer pasar un registro por
 * otro. El iPhone hace lo mismo; ver ejemplos/cifrado.json.
 */
class Cifrado(clave: String, private val hogar: String) {
    private val clave = SecretKeySpec(Base64.getUrlDecoder().decode(clave), "AES")

    private fun cifra(modo: Int, iv: ByteArray, nombre: String) =
        Cipher.getInstance("AES/GCM/NoPadding").also {
            it.init(modo, clave, GCMParameterSpec(128, iv))
            it.updateAAD("$hogar/$nombre".toByteArray())
        }

    private fun cerrar(datos: ByteArray, nombre: String): ByteArray {
        val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }
        return iv + cifra(Cipher.ENCRYPT_MODE, iv, nombre).doFinal(datos)
    }

    private fun abrir(b: ByteArray, nombre: String): ByteArray =
        cifra(Cipher.DECRYPT_MODE, b.copyOf(12), nombre).doFinal(b, 12, b.size - 12)

    /** Una foto va como bytes, sin base64. Su nombre no puede ser el de un registro. */
    fun cerrarFoto(jpg: ByteArray, id: String) = cerrar(jpg, "$id.jpg")
    fun abrirFoto(contenido: ByteArray, id: String): ByteArray? =
        try { abrir(contenido, "$id.jpg") } catch (_: Exception) { null }

    /**
     * Un video no cabe entero en la memoria: va por trozos, cada uno con su número y cuántos son, para
     * que no se puedan cortar ni cambiar de orden.
     */
    fun cerrarVideo(de: File, en: File, id: String) =
        porTrozos(de, en, TROZO) { b, i, n -> cerrar(b, "$id.mp4/$i/$n") }

    /** Falla si viene cambiado o incompleto. */
    fun abrirVideo(de: File, en: File, id: String) =
        porTrozos(de, en, TROZO + 28) { b, i, n -> abrir(b, "$id.mp4/$i/$n") }

    private fun porTrozos(de: File, en: File, lado: Int, cambiar: (ByteArray, Long, Long) -> ByteArray) {
        val largo = de.length()
        if (largo == 0L) throw IOException("vacío")
        val trozos = (largo + lado - 1) / lado
        DataInputStream(de.inputStream()).use { entrada ->
            en.outputStream().use { salida ->
                for (i in 0 until trozos) {
                    val b = ByteArray(minOf(lado.toLong(), largo - i * lado).toInt())
                    entrada.readFully(b)
                    salida.write(cambiar(b, i, trozos))
                }
            }
        }
    }

    fun cerrar(r: Registro): String =
        Base64.getEncoder().encodeToString(cerrar(r.json().toString().toByteArray(), r.id))

    /** Nulo si no se puede leer o viene cambiado. */
    fun abrir(contenido: String, id: String): Registro? = try {
        Registro.leer(JSONObject(String(abrir(Base64.getDecoder().decode(contenido), id))))?.takeIf { it.id == id }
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
