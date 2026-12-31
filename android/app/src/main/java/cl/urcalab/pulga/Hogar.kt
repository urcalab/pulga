package cl.urcalab.pulga

import org.json.JSONObject

class ResumenFusion(var nuevos: Int = 0, var actualizados: Int = 0, var rechazados: Int = 0)

/** Una mascota con su rutina, su salud y las personas que la cuidan. */
class Hogar(
    val id: String = nuevoId(),
    registros: List<Registro> = emptyList(),
    /** Nulo mientras no se haya invitado a nadie. */
    var enlace: Enlace? = null,
    pendientes: Collection<String>? = null,
    /** Lo que falta contarles a los demás. */
    var novedades: List<Novedad> = emptyList(),
) {
    private val registros = registros.associateByTo(HashMap()) { it.id }

    /** Lo que cambió en este teléfono y todavía no se sube. */
    val pendientes: MutableSet<String> = (pendientes ?: registros.map { it.id }).toMutableSet()

    /** Con lápidas incluidas. */
    val todos get() = registros.values.sortedBy { it.id }

    operator fun get(id: String?): Registro? = registros[id]?.takeIf { !it.borrado }

    private fun <V> de(tipo: String, crear: (Registro) -> V) =
        registros.values.filter { it.tipo == tipo && !it.borrado }.map(crear)

    val mascota get() = de(Tipo.MASCOTA, ::Mascota).minByOrNull { it.id }
    val personas
        get() = de(Tipo.PERSONA, ::Persona)
            .sortedWith(compareBy({ it.rol != Rol.DUENO }, { it.nombre.lowercase() }, { it.id }))
    val rutinas get() = de(Tipo.RUTINA, ::Rutina).sortedWith(compareBy({ it.hora }, { it.id }))
    val hechos
        get() = de(Tipo.HECHO, ::Hecho)
            .sortedWith(compareByDescending<Hecho> { it.inicio }.thenByDescending { it.id })
    /** Los de un solo día, sin ordenar toda la historia. */
    fun hechosDe(fecha: String) =
        registros.values.filter { it.tipo == Tipo.HECHO && !it.borrado && it.texto("fecha") == fecha }
            .map(::Hecho).sortedWith(compareByDescending<Hecho> { it.inicio }.thenByDescending { it.id })
    val salud
        get() = de(Tipo.SALUD, ::Salud).sortedWith(
            compareByDescending<Salud> { it.fecha ?: it.proxima ?: "" }.thenByDescending { it.id })
    val veterinarios
        get() = de(Tipo.VETERINARIO, ::Veterinario)
            .sortedWith(compareBy({ !it.urgencia }, { it.nombre.lowercase() }, { it.id }))
    val pesos get() = de(Tipo.PESO, ::Peso).sortedWith(compareBy({ it.fecha }, { it.id }))

    /**
     * En el orden en que se agregaron. El id es el nombre del archivo y puede venir de otro teléfono:
     * uno que no lo parezca no se usa.
     */
    val fotos
        get() = de(Tipo.FOTO_HECHO, ::FotoHecho).filter { FotoHecho.NOMBRE.matches(it.id) }
            .sortedWith(compareBy({ it.r.marca }, { it.id }))
    fun fotosDe(hecho: String) = fotos.filter { it.hecho == hecho }

    val quitadas get() = de(Tipo.QUITADA, ::Quitada)

    /** Las de algo que alguien desmarcó sin poder borrar la foto de otra persona. */
    val fotosSueltas get() = fotos.filter { registros[it.hecho]?.borrado == true }

    fun persona(id: String?) = this[id]?.takeIf { it.tipo == Tipo.PERSONA }?.let(::Persona)

    /**
     * JPEG chico en base64. El registro lo puede escribir cualquiera, pero solo vale la foto que dice
     * ser de esa persona.
     */
    fun cara(p: Persona) =
        this[p.idCara]?.takeIf { it.tipo == Tipo.CARA && it.texto("persona") == p.id }?.texto("jpg")

    val fotoManada get() = this[FOTO_MANADA]?.takeIf { it.tipo == Tipo.MANADA }?.texto("jpg")

    /** Si ya entró a la manada con su teléfono. */
    fun estaDentro(p: Persona) = enlace?.dentro.orEmpty().contains(p.id)

    /** Al editar conserva los campos que no se tocan; un nulo borra el campo. */
    fun guardar(
        tipo: String, cambios: JSONObject, id: String? = null, equipo: String, ahora: Long,
    ): Registro {
        val clave = id ?: nuevoId()
        val nuevos = JSONObject()
        for (fuente in listOfNotNull(this[clave]?.datos, cambios)) {
            for (campo in fuente.keys()) {
                if (fuente.isNull(campo)) nuevos.remove(campo) else nuevos.put(campo, fuente.get(campo))
            }
        }
        val r = Registro(clave, tipo, nuevos, Marca.nueva(equipo, registros[clave]?.marca, ahora))
        registros[clave] = r
        pendientes += clave
        return r
    }

    fun borrar(id: String, equipo: String, ahora: Long) {
        val previo = this[id] ?: return
        // La lápida recuerda de quién era: así un cuidador puede deshacer lo suyo y no lo de otros.
        val quien = JSONObject().put("persona", previo.datos.opt("persona"))
        registros[id] =
            Registro(id, previo.tipo, quien, Marca.nueva(equipo, previo.marca, ahora), borrado = true)
        pendientes += id
    }

    /**
     * Junta registros de otro teléfono: por cada uno queda la versión más nueva, sin importar el
     * orden ni las repeticiones. De un [autor] solo entra lo que su rol le permite cambiar.
     */
    fun fusionar(otros: List<Registro>, autor: String? = null, rol: Rol = Rol.DUENO): ResumenFusion {
        val resumen = ResumenFusion()
        fun permitido(r: Registro) =
            rol.edita(r.tipo) || (r.tipo in PROPIOS && autor != null && r.texto("persona") == autor)
        for (nuevo in otros) {
            val actual = registros[nuevo.id]
            if (actual != null && nuevo.marca <= actual.marca) continue
            if (!permitido(nuevo) || (actual != null && !permitido(actual))) {
                resumen.rechazados++
                continue
            }
            registros[nuevo.id] = nuevo
            if (actual != null) resumen.actualizados++ else if (!nuevo.borrado) resumen.nuevos++
        }
        return resumen
    }

    /** Una por causa: si algo se corrige antes de salir, va solo lo último. */
    fun contar(n: Novedad) { novedades = novedades.filter { it.id != n.id } + n }

    /** Las fotos de documentos, que un cuidador no recibe. */
    fun olvidarPrivados(): Boolean {
        val ids = registros.values.filter { it.tipo == Tipo.FOTO }.map { it.id }.toSet()
        registros -= ids
        pendientes -= ids
        return ids.isNotEmpty()
    }

    fun porSubir() = pendientes.sorted().mapNotNull { registros[it] }

    /** Si algo cambió mientras se subía, sigue pendiente. */
    fun subidos(lote: List<Registro>) {
        for (r in lote) if (registros[r.id]?.marca == r.marca) pendientes -= r.id
    }

    companion object {
        const val FOTO_MANADA = "foto-manada"
        /** Lo que cada quien puede escribir si es suyo, tenga el rol que tenga. */
        private val PROPIOS = setOf(Tipo.HECHO, Tipo.FOTO_HECHO, Tipo.CARA)
    }
}
