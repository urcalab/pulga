package cl.urcalab.pulga

/** Letras de assets/iconos.otf: Material Icons recortada a lo que se usa. */
enum class Icono(codigo: Int) {
    COMIDA(0xe532), HUELLA(0xe4a1), REMEDIO(0xe3d9), LISTA(0xe15b), VACUNA(0xf0597), BICHO(0xe115),
    CONTROL(0xf07ac), EXAMEN(0xe0df), CIRUGIA(0xe304), NOTA(0xe605), EMERGENCIA(0xe3d8),
    LLAMAR(0xe126), MAPA(0xe3c8), EDITAR(0xe21a), AGREGAR(0xe047), ATRAS(0xe15e), ADELANTE(0xe15f),
    LISTO(0xe156), EMPEZAR(0xe4cb), CAMARA(0xe4b6), IMAGEN(0xe332), BORRAR(0xe1b9),
    COMPARTIR(0xe593), INVITAR(0xe492), HOY(0xe6d9), RELOJ(0xe556), SALUD(0xe25b), MANADA(0xe2eb),
    ALERTA(0xe6cb), CERRAR(0xe16a), SINCRONIZAR(0xe62f), AL_DIA(0xe159), SIN_SENAL(0xe6eb);

    val letra = String(Character.toChars(codigo))
}
