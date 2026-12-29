package cl.urcalab.pulga

import org.json.JSONObject

/**
 * Algo que otras personas de la manada tienen que saber ahora. La escribe el teléfono donde pasó y
 * viaja cifrada; el servidor solo sabe a quiénes va: "duenos" o "todos".
 *
 * El id sale de lo que la causó: así, si se repite el envío, no suena dos veces.
 */
data class Novedad(
    val id: String, val para: String, val titulo: String, val cuerpo: String, val cuando: Long,
) {
    /** Se cifra igual que los datos. */
    val registro
        get() = Registro(id, "aviso", datos("titulo" to titulo, "cuerpo" to cuerpo), Marca(cuando, 0, "aviso"))

    fun json(): JSONObject = datos(
        "id" to id, "para" to para, "titulo" to titulo, "cuerpo" to cuerpo, "cuando" to cuando)

    companion object {
        /** Después de esto ya no es noticia, por ejemplo si no había señal. */
        const val DURA = 12 * 60 * MINUTO

        fun leer(j: JSONObject) = Novedad(
            j.getString("id"), j.getString("para"), j.getString("titulo"), j.getString("cuerpo"), j.getLong("cuando"))
    }
}

private val Hogar.nombre get() = mascota?.nombre ?: "tu mascota"

/**
 * Lo que hay que contar de un cambio que [yo] acaba de guardar. También entre dueños: puede que no
 * estén juntos.
 */
fun Hogar.novedad(r: Registro, antes: Registro?, yo: Persona, ahora: Long): Novedad? {
    fun a(titulo: String, cuerpo: String) = Novedad("aviso-${r.id}", "duenos", titulo, cuerpo, ahora)
    return when (r.tipo) {
        Tipo.HECHO -> {
            val h = Hecho(r)
            val detalle = listOfNotNull(
                h.duracion?.let(::duracionTexto), "pipí".takeIf { h.pipi }, "popó".takeIf { h.popo },
                cuantasFotos(h), h.nota)
            when {
                h.nota != null && h.nota != antes?.texto("nota") ->
                    a("${yo.nombre} anotó algo de $nombre", (listOf(h.titulo) + detalle).joinToString(" · "))
                antes != null -> null
                h.clase == Clase.PASEO ->
                    // Puede haberlo marcado otra persona por quien salió.
                    a("${persona(h.persona)?.nombre ?: yo.nombre} paseó a $nombre", detalle.ifEmpty { listOf(h.titulo) }.joinToString(" · "))
                else -> a("${h.titulo} de $nombre", "${yo.nombre} lo marcó a las ${h.inicio.hora()}.")
            }
        }
        Tipo.SALUD -> Salud(r).takeIf { antes == null }
            ?.let { a("${it.clase.nombre} de $nombre", "${it.titulo}. Lo anotó ${yo.nombre}.") }
        // El peso que va con un antiparasitario ya se contó con él.
        Tipo.PESO -> Peso(r).takeIf { antes == null && !r.id.startsWith(Salud.PESO_DE) }
            ?.let { a("$nombre pesa ${kilos(it.kg)}", "Lo anotó ${yo.nombre}.") }
        // También a quien la cuida: puede que le tocara. Corregir otro día no es noticia.
        Tipo.QUITADA -> this[r.texto("rutina")]
            ?.takeIf { antes == null && r.texto("fecha") == ahora.dia().toString() }
            ?.let {
                Novedad("aviso-${r.id}", "todos", "${Rutina(it).titulo} de $nombre: hoy no va", "Lo quitó ${yo.nombre}.", ahora)
            }
        else -> null
    }
}

/**
 * Llegó que alguien más ya había dado la misma comida o el mismo remedio. Avisa solo el teléfono de
 * quien lo hizo después.
 */
fun Hogar.repetida(llego: Registro, yo: Persona, ahora: Long): Novedad? {
    if (llego.tipo != Tipo.HECHO || llego.borrado) return null
    val otro = Hecho(llego)
    val hoy = ahora.dia().toString()
    if (otro.clase != Clase.COMIDA && otro.clase != Clase.MEDICAMENTO) return null
    if (otro.rutina == null || otro.persona == yo.id || otro.fecha != hoy) return null
    val mio = hechos.find {
        it.rutina == otro.rutina && it.fecha == hoy && it.persona == yo.id && it.r.marca > llego.marca
    } ?: return null
    return Novedad(
        "aviso-doble-${mio.id}", "todos", "${mio.titulo} de $nombre, dos veces",
        "${persona(otro.persona)?.nombre ?: "Alguien"} lo marcó a las ${otro.inicio.hora()} y ${yo.nombre} a las ${mio.inicio.hora()}.",
        ahora)
}

fun Hogar.entro(yo: Persona, ahora: Long) =
    Novedad("aviso-entro-${yo.id}", "duenos", "${yo.nombre} entró a la manada de $nombre", yo.rol.nombre, ahora)
