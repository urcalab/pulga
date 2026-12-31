package cl.urcalab.pulga

/**
 * Qué parte de una foto se ve. La foto se guarda entera, para poder encuadrarla de nuevo.
 * [giro]: cuartos de vuelta hacia la derecha, antes de recortar.
 */
data class Recorte(val giro: Int, val zona: Zona) {
    val esEntera get() = this == ENTERA

    /** El giro y la zona, en diezmilésimos: «0 2500 0 5000 10000». */
    val texto get() = (listOf(giro) + listOf(zona.x, zona.y, zona.ancho, zona.alto).map { Math.round(it * 10_000) })
        .joinToString(" ")

    companion object {
        val ENTERA = Recorte(0, Zona(0f, 0f, 1f, 1f))

        fun leer(texto: String?): Recorte? {
            val n = texto.orEmpty().split(" ").mapNotNull { it.toIntOrNull() }
            if (n.size != 5 || n[0] !in 0..3 || n[1] < 0 || n[2] < 0 || n[3] < 100 || n[4] < 100 ||
                n[1] + n[3] > 10_001 || n[2] + n[4] > 10_001) return null
            val z = n.map { it / 10_000f }
            return Recorte(n[0], Zona(z[1], z[2], z[3], z[4]))
        }
    }
}

// Va dentro de la misma imagen, como un comentario al principio del JPEG: así la acompaña a todas
// partes, y una versión que no lo conoce la muestra entera.
private const val FIRMA = "pulga "

private fun ByteArray.byte(i: Int) = this[i].toInt() and 255
private fun ByteArray.dos(i: Int) = (byte(i) shl 8) or byte(i + 1)

/** Lo que dice y dónde termina. */
private fun comentario(jpg: ByteArray): Pair<String, Int>? {
    if (jpg.size <= 6 || jpg.dos(2) != 0xFFFE) return null
    val fin = 4 + jpg.dos(4)
    if (fin !in 7..minOf(80, jpg.size)) return null
    val texto = String(jpg, 6, fin - 6)
    return if (texto.startsWith(FIRMA)) texto.removePrefix(FIRMA) to fin else null
}

fun recorteDe(jpg: ByteArray): Recorte? = Recorte.leer(comentario(jpg)?.first)

fun conRecorte(jpg: ByteArray, r: Recorte): ByteArray {
    val inicio = jpg.copyOfRange(0, 2)
    val resto = jpg.copyOfRange(comentario(jpg)?.second ?: 2, jpg.size)
    if (r.esEntera) return inicio + resto
    val texto = (FIRMA + r.texto).toByteArray()
    return inicio + byteArrayOf(0xFF.toByte(), 0xFE.toByte(), 0, (texto.size + 2).toByte()) + texto + resto
}

/** Ancho dividido en alto de lo que se ve de un JPEG, sin abrirlo: está en su encabezado. */
fun proporcionDe(jpg: ByteArray, r: Recorte? = null): Double? {
    var i = 2
    while (i + 9 <= jpg.size && jpg.byte(i) == 0xFF) {
        val marca = jpg.byte(i + 1)
        if (marca in 0xC0..0xCF && marca !in listOf(0xC4, 0xC8, 0xCC)) {
            val (alto, ancho) = jpg.dos(i + 5).toDouble() to jpg.dos(i + 7).toDouble()
            if (ancho == 0.0 || alto == 0.0) return null
            val v = r ?: recorteDe(jpg) ?: Recorte.ENTERA
            val entera = if (v.giro % 2 == 0) ancho / alto else alto / ancho
            return Math.round(entera * v.zona.ancho / v.zona.alto * 100) / 100.0
        }
        i += 2 + jpg.dos(i + 2)
    }
    return null
}
