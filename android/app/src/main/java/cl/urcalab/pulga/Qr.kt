package cl.urcalab.pulga

/**
 * Código QR versión 9, corrección M: caben 180 bytes y una invitación usa unos 155. Al ser siempre
 * del mismo tamaño alcanza con esto, sin sumar una librería. `true` es un cuadro negro.
 */
object Qr {
    const val LADO = 53
    private const val DATOS = 182
    private const val CORRECCION = 22
    private val BLOQUES = listOf(36, 36, 36, 37, 37)

    fun crear(texto: String): Array<BooleanArray> {
        val m = Array(LADO) { BooleanArray(LADO) }
        val fijo = Array(LADO) { BooleanArray(LADO) }
        fun fijar(x: Int, y: Int, negro: Boolean) {
            m[y][x] = negro
            fijo[y][x] = true
        }
        for (i in 0 until LADO) {
            fijar(6, i, i % 2 == 0)
            fijar(i, 6, i % 2 == 0)
        }
        for ((cx, cy) in listOf(3 to 3, LADO - 4 to 3, 3 to LADO - 4)) {
            for (dy in -4..4) for (dx in -4..4) {
                val d = maxOf(kotlin.math.abs(dx), kotlin.math.abs(dy))
                if (cx + dx in 0 until LADO && cy + dy in 0 until LADO) fijar(cx + dx, cy + dy, d != 2 && d != 4)
            }
        }
        val alineacion = listOf(6, 26, 46)
        for (cy in alineacion) for (cx in alineacion) {
            if ((cx == 6 && cy == 6) || (cx == 6 && cy == 46) || (cx == 46 && cy == 6)) continue
            for (dy in -2..2) for (dx in -2..2) {
                fijar(cx + dx, cy + dy, maxOf(kotlin.math.abs(dx), kotlin.math.abs(dy)) != 1)
            }
        }
        // Formato: corrección M (00) y máscara 0, ya con su propia corrección.
        val formato = 0x5412
        fun f(i: Int) = formato shr i and 1 == 1
        for (i in 0..5) fijar(8, i, f(i))
        fijar(8, 7, f(6)); fijar(8, 8, f(7)); fijar(7, 8, f(8))
        for (i in 9..14) fijar(14 - i, 8, f(i))
        for (i in 0..7) fijar(LADO - 1 - i, 8, f(i))
        for (i in 8..14) fijar(8, LADO - 15 + i, f(i))
        fijar(8, LADO - 8, true)
        val version = 0x09A99
        for (i in 0..17) {
            val negro = version shr i and 1 == 1
            fijar(LADO - 11 + i % 3, i / 3, negro)
            fijar(i / 3, LADO - 11 + i % 3, negro)
        }

        val bytes = palabras(texto.toByteArray())
        var i = 0
        var x = LADO - 1
        while (x > 0) {
            if (x == 6) x--
            for (v in 0 until LADO) for (j in 0..1) {
                val cx = x - j
                val y = if ((x + 1) and 2 == 0) LADO - 1 - v else v
                if (fijo[y][cx]) continue
                val negro = i < bytes.size * 8 && bytes[i / 8] shr (7 - i % 8) and 1 == 1
                m[y][cx] = negro != ((cx + y) % 2 == 0)
                i++
            }
            x -= 2
        }
        return m
    }

    /** Los datos con su corrección de errores, intercalados como pide la norma. */
    private fun palabras(texto: ByteArray): IntArray {
        require(texto.size <= DATOS - 2) { "muy largo para el QR" }
        val bits = StringBuilder("0100")
        fun poner(v: Int) { bits.append(v.toString(2).padStart(8, '0')) }
        poner(texto.size)
        texto.forEach { poner(it.toInt() and 255) }
        bits.append("0000")
        val datos = IntArray(DATOS) { i ->
            if (i * 8 < bits.length) bits.substring(i * 8, i * 8 + 8).toInt(2)
            else if ((i - bits.length / 8) % 2 == 0) 0xEC else 0x11
        }
        var desde = 0
        val bloques = BLOQUES.map { n -> datos.copyOfRange(desde, desde + n).also { desde += n } }
        val corregidos = bloques.map(::corregir)
        val salida = ArrayList<Int>()
        for (k in 0 until 37) bloques.forEach { if (k < it.size) salida += it[k] }
        for (k in 0 until CORRECCION) corregidos.forEach { salida += it[k] }
        return salida.toIntArray()
    }

    private fun por(a: Int, b: Int): Int {
        var z = 0
        for (i in 7 downTo 0) {
            z = (z shl 1) xor ((z ushr 7) * 0x11D)
            z = z xor ((b ushr i and 1) * a)
        }
        return z
    }

    private val divisor = IntArray(CORRECCION).also { d ->
        d[CORRECCION - 1] = 1
        var raiz = 1
        repeat(CORRECCION) {
            for (j in d.indices) {
                d[j] = por(d[j], raiz)
                if (j + 1 < d.size) d[j] = d[j] xor d[j + 1]
            }
            raiz = por(raiz, 2)
        }
    }

    private fun corregir(datos: IntArray): IntArray {
        val resto = IntArray(CORRECCION)
        for (b in datos) {
            val factor = b xor resto[0]
            resto.copyInto(resto, 0, 1)
            resto[CORRECCION - 1] = 0
            for (i in resto.indices) resto[i] = resto[i] xor por(divisor[i], factor)
        }
        return resto
    }
}
