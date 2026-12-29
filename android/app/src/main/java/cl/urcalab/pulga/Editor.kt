package cl.urcalab.pulga

import android.app.AlertDialog
import android.app.DatePickerDialog
import android.app.TimePickerDialog
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.Switch
import java.time.LocalDate

/** Formulario: el título, los campos y un solo botón para guardar. */
class Editor(
    act: MainActivity, titulo: String, boton: String = "Guardar", private val listo: () -> Boolean,
    private val guardar: () -> Unit,
    private val aceptar: View = act.enlace(boton) {},
) : Hoja(act, titulo, "Cancelar", aceptar) {
    private var tocado = false

    init {
        aceptar.setOnClickListener {
            guardar()
            dismiss()
        }
    }

    fun cambio() {
        tocado = true
        revisar()
    }

    fun revisar() {
        aceptar.isEnabled = listo()
        aceptar.alpha = if (aceptar.isEnabled) 1f else 0.35f
    }

    /** Un gesto sin querer no puede perder lo escrito. */
    override fun salir() =
        if (!tocado) dismiss()
        else act.preguntar("¿Salir sin guardar?", "Se pierde lo que cambiaste.", "Salir") { dismiss() }

    fun mostrar() {
        revisar()
        abrir()
    }

    fun grupo(t: String) = cuerpo.poner(act.texto(t, 15f, GRIS, NEGRITA), arriba = 24)
    fun pie(t: String) = cuerpo.poner(act.texto(t, 14f, GRIS), arriba = 6)

    fun campo(
        nombre: String, valor: String?, tipo: Int = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES,
        varias: Boolean = false, alEscribir: (String) -> Unit,
    ): EditText {
        val nombrado = cuerpo.poner(act.texto(nombre, 14f, GRIS), arriba = 14)
        return cuerpo.poner(EditText(act).apply {
            inputType = if (varias) tipo or InputType.TYPE_TEXT_FLAG_MULTI_LINE else tipo
            id = View.generateViewId()
            nombrado.labelFor = id
            setText(valor)
            textSize = 17f
            minHeight = act.dp(48)
            background = act.forma(SUAVE, 12)
            margen(14, 10)
            addTextChangedListener(object : TextWatcher {
                override fun afterTextChanged(e: Editable) {
                    alEscribir(e.toString())
                    cambio()
                }
                override fun beforeTextChanged(s: CharSequence, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence, a: Int, b: Int, c: Int) {}
            })
        }, arriba = 4)
    }

    /** Opciones para tocar en vez de escribir. Devuelve cómo volver a dibujarlas. */
    fun ideas(opciones: () -> List<String>, elegir: (String) -> Unit): () -> Unit {
        val fila = act.fila {}
        val caja = cuerpo.poner(HorizontalScrollView(act).apply {
            isHorizontalScrollBarEnabled = false
            addView(fila)
        }, arriba = 8)
        var antes: List<String>? = null
        val pintar = {
            val ahora = opciones()
            if (ahora != antes) {
                antes = ahora
                fila.removeAllViews()
                caja.visibility = if (ahora.isEmpty()) View.GONE else View.VISIBLE
                for (s in ahora) fila.poner(act.secundario(s) { elegir(s) }.apply {
                    textSize = 15f
                    minHeight = act.dp(44)
                }).also { (it.layoutParams as LinearLayout.LayoutParams).rightMargin = act.dp(8) }
            }
        }
        pintar()
        return pintar
    }

    /** Campos que se muestran u ocultan juntos, según lo elegido antes. */
    fun juntos(armar: () -> Unit): (Boolean) -> Unit {
        val desde = cuerpo.childCount
        armar()
        val vistas = (desde until cuerpo.childCount).map(cuerpo::getChildAt)
        return { si -> vistas.forEach { it.visibility = if (si) View.VISIBLE else View.GONE } }
    }

    /** Una fila con el valor a la derecha, que al tocarla deja cambiarlo. */
    private fun dato(en: LinearLayout, nombre: String, valor: () -> String, tocar: (refrescar: () -> Unit) -> Unit): () -> Unit {
        val v = act.texto(valor(), 17f, ACENTO, NEGRITA).apply { gravity = Gravity.END }
        val refrescar = { v.text = valor(); cambio() }
        en.poner(act.fila {
            minimumHeight = act.dp(52)
            poner(act.texto(nombre, 17f), 0, peso = 1f)
            poner(v, 0, peso = 1.2f)
            tocable { tocar(refrescar) }
        })
        return refrescar
    }

    fun <T> elegir(
        nombre: String, opciones: List<Pair<String, T>>, elegido: T, en: LinearLayout = cuerpo,
        alElegir: (T) -> Unit,
    ) {
        var actual = opciones.indexOfFirst { it.second == elegido }.coerceAtLeast(0)
        dato(en, nombre, { opciones[actual].first }) { refrescar ->
            AlertDialog.Builder(act).setTitle(nombre)
                .setSingleChoiceItems(opciones.map { it.first }.toTypedArray(), actual) { d, i ->
                    actual = i
                    alElegir(opciones[i].second)
                    refrescar()
                    d.dismiss()
                }.show()
        }
    }

    fun fecha(
        nombre: String, valor: String?, hastaHoy: Boolean = false, sePuedeQuitar: Boolean = true,
        alElegir: (String?) -> Unit,
    ): (String?) -> Unit {
        var actual = valor
        val pintar = dato(cuerpo, nombre, { fechaCorta(actual).ifEmpty { "Elegir" } }) { refrescar ->
            val d = leerDia(actual) ?: act.pulga.ahora().dia()
            fun poner(iso: String?) {
                actual = iso
                alElegir(iso)
                refrescar()
            }
            DatePickerDialog(
                act, { _, a, m, dia -> poner(LocalDate.of(a, m + 1, dia).toString()) }, d.year,
                d.monthValue - 1, d.dayOfMonth
            ).apply {
                datePicker.firstDayOfWeek = java.util.Calendar.MONDAY
                if (hastaHoy) datePicker.maxDate = act.pulga.ahora()
                if (sePuedeQuitar && actual != null) setButton(AlertDialog.BUTTON_NEUTRAL, "Quitar fecha") { _, _ -> poner(null) }
            }.show()
        }
        return { iso ->
            actual = iso
            alElegir(iso)
            pintar()
        }
    }

    fun hora(nombre: String, valor: String, alElegir: (String) -> Unit) {
        var actual = valor
        dato(cuerpo, nombre, { actual }) { refrescar ->
            val t = leerHora(actual)
            TimePickerDialog(act, { _, h, m ->
                actual = "%02d:%02d".format(h, m)
                alElegir(actual)
                refrescar()
            }, t.hour, t.minute, true).show()
        }
    }

    fun interruptor(nombre: String, valor: Boolean, alCambiar: (Boolean) -> Unit) =
        cuerpo.poner(Switch(act).apply {
            text = nombre
            textSize = 17f
            minHeight = act.dp(52)
            isChecked = valor
            setOnCheckedChangeListener { _, si ->
                alCambiar(si)
                cambio()
            }
        })

    fun borrado(boton: String, titulo: String, texto: String, accion: () -> Unit) =
        borrado(boton, titulo, { texto }, accion)

    fun borrado(boton: String, titulo: String, texto: () -> String, accion: () -> Unit) =
        cuerpo.poner(act.enlace(boton, ROJO) {
            act.preguntar(titulo, texto(), boton) {
                accion()
                dismiss()
            }
        }, arriba = 24)

    /** Una foto que se saca o se elige de la galería. */
    fun foto(maximo: Int, inicial: String?, redonda: Boolean, agregar: String, alCambiar: (String?) -> Unit) {
        var actual = inicial
        val caja = cuerpo.poner(act.columna { gravity = Gravity.CENTER_HORIZONTAL }, arriba = 16)
        fun pintar() {
            caja.removeAllViews()
            if (redonda) {
                caja.addView(act.foto(actual, 104))
            } else {
                imagen(actual)?.let { b ->
                    caja.poner(android.widget.ImageView(act).apply {
                        setImageBitmap(b)
                        scaleType = android.widget.ImageView.ScaleType.CENTER_CROP
                        contentDescription = "Foto guardada"
                    }, alto = 180)
                }
            }
            fun poner(jpg: String?) {
                actual = jpg
                alCambiar(jpg)
                cambio()
                pintar()
            }
            val texto = if (actual == null) agregar else "Cambiar foto"
            caja.poner(act.enlace(act.conIcono(Icono.CAMARA, texto)) {
                val opciones = listOf("Sacar foto", "Elegir de la galería") +
                    listOfNotNull("Quitar foto".takeIf { actual != null })
                AlertDialog.Builder(act).setItems(opciones.toTypedArray()) { _, i ->
                    if (i == 2) poner(null) else act.pedirFotos(camara = i == 0, maximo) {
                        poner(java.util.Base64.getEncoder().encodeToString(it[0]))
                    }
                }.show()
            }, JUSTO)
        }
        pintar()
    }
}
