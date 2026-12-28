// Datos de mascotas sin nada que diga de quién son. Van aparte de las manadas y sin
// relación con ellas: los teléfonos los mandan con un secreto propio, y aquí solo queda su
// huella para poder corregirlos o borrarlos.
//
// Se acepta solo lo que está en comun/catalogo.json. Así un texto libre, que podría traer un
// nombre o un teléfono, no se guarda aunque una versión de la app lo mande por error.

import CATALOGO from '../../comun/catalogo.json' with { type: 'json' }

export const codigo = (t) =>
  t.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')
const codigos = (lista) => new Set(lista.map(codigo))

const ESPECIES = codigos(CATALOGO.especies)
const RAZAS = Object.fromEntries(Object.entries(CATALOGO.razas).map(([k, v]) => [k, codigos(v)]))
const CONDICIONES = codigos(CATALOGO.condiciones)
// Vacunas y tratamientos. Controles, exámenes y lo demás no se piden.
const SALUD = Object.fromEntries(
  ['vacuna', 'antiparasitario', 'medicamento', 'cirugia'].map((k) => [k, codigos(CATALOGO.salud[k])]))

const mes = (v) => (typeof v === 'string' && /^(19|20)\d\d-(0[1-9]|1[0-2])$/.test(v) ? v : undefined)
const de = (conjunto, v) => (conjunto?.has(v) ? v : undefined)
const lista = (v, maximo) => (Array.isArray(v) ? v.slice(-maximo).filter((x) => x && typeof x === 'object') : [])

/** Deja solo los campos conocidos, en su formato. Nulo si no dice ni la especie. */
export function limpiar(f) {
  const especie = de(ESPECIES, f.especie)
  if (!especie) return null
  const kg = (v) => (typeof v === 'number' && v > 0 && v < 200 ? Math.round(v * 10) / 10 : undefined)
  const salida = {
    version: 1,
    especie,
    raza: f.raza === 'otra' ? 'otra' : de(RAZAS[especie], f.raza),
    sexo: ['hembra', 'macho'].includes(f.sexo) ? f.sexo : undefined,
    nacimiento: mes(f.nacimiento),
    esterilizada: f.esterilizada === true ? true : undefined,
    condiciones: [...new Set((Array.isArray(f.condiciones) ? f.condiciones : []).filter((c) => CONDICIONES.has(c)))].sort(),
    pesos: lista(f.pesos, 240).map((p) => ({ mes: mes(p.mes), kg: kg(p.kg) })).filter((p) => p.mes && p.kg),
    salud: lista(f.salud, 500)
      .filter((s) => Object.hasOwn(SALUD, s.clase) && (mes(s.mes) || mes(s.proxima)))
      .map((s) => ({ clase: s.clase, producto: de(SALUD[s.clase], s.producto), mes: mes(s.mes), proxima: mes(s.proxima) })),
  }
  return JSON.parse(JSON.stringify(salida))
}

const MESES_SIN_CAMBIOS = 24
export const mesDe = (ms) => new Date(ms).toISOString().slice(0, 7)

/** Todas juntas en una sola base, para poder consultarlas. */
export class Fichas {
  constructor(ctx) {
    this.ctx = ctx
    this.ctx.storage.sql.exec(`CREATE TABLE IF NOT EXISTS fichas (
      id TEXT PRIMARY KEY,           -- SHA-256 del secreto del teléfono
      especie TEXT NOT NULL,
      raza TEXT,
      creada TEXT NOT NULL,          -- año y mes
      actualizada TEXT NOT NULL,
      datos TEXT NOT NULL            -- JSON; ver limpiar()
    )`)
  }

  sql(consulta, ...valores) {
    return this.ctx.storage.sql.exec(consulta, ...valores).toArray()
  }

  async fetch(pedido) {
    const { id, ficha } = await pedido.json()
    if (!ficha) {
      this.sql('DELETE FROM fichas WHERE id = ?', id)
      return Response.json({})
    }
    const limite = new Date()
    limite.setUTCMonth(limite.getUTCMonth() - MESES_SIN_CAMBIOS)
    this.sql('DELETE FROM fichas WHERE actualizada < ?', mesDe(limite))
    const hoy = mesDe(Date.now())
    this.sql(
      `INSERT INTO fichas VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (id) DO UPDATE SET
       especie = excluded.especie, raza = excluded.raza, actualizada = excluded.actualizada, datos = excluded.datos`,
      id, ficha.especie, ficha.raza ?? null, hoy, hoy, JSON.stringify(ficha))
    return Response.json({})
  }
}
