import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
import { generateKeyPairSync, randomBytes, randomUUID } from 'node:crypto'
import { DatabaseSync } from 'node:sqlite'
import { beforeEach, test } from 'node:test'
import servidor, { Fichas, Manada, Mensajero } from '../src/index.js'

/** Lo justo de Durable Objects encima del SQLite de Node: una base por manada. */
function objetos(Clase, env) {
  const todas = new Map()
  return {
    bases: todas,
    idFromName: (n) => n,
    get(n) {
      if (!todas.has(n)) {
        const db = new DatabaseSync(':memory:')
        const exec = (q, ...v) => {
          if (!v.length && q.includes('CREATE TABLE')) { db.exec(q); return { toArray: () => [] } }
          const filas = db.prepare(q).all(...v)
          return { toArray: () => filas }
        }
        const transactionSync = (f) => {
          db.exec('BEGIN')
          try {
            const r = f()
            db.exec('COMMIT')
            return r
          } catch (e) {
            db.exec('ROLLBACK')
            throw e
          }
        }
        const kv = new Map()
        const storage = {
          sql: { exec }, transactionSync, get: async (k) => kv.get(k), put: async (k, v) => kv.set(k, v),
          setAlarm: async (cuando) => { todas.get(n).alarma = cuando },
        }
        todas.set(n, { db, objeto: new Clase({ storage, waitUntil: (p) => enFondo.push(p) }, env) })
      }
      const { objeto } = todas.get(n)
      return { fetch: (p, o) => objeto.fetch(new Request(p, o)) }
    },
  }
}
const base = (m) => env.MANADAS.bases.get(m.manada).db

/** Lo justo de R2. */
class Balde extends Map {
  async put(k, v) {
    this.set(k, Buffer.from(await new Response(v).arrayBuffer()))
    await this.alGuardar?.()
  }
  async get(k) { return super.has(k) ? { body: super.get(k) } : null }
  async delete(ks) {
    if (this.caido) throw new Error('R2 no contesta')
    for (const k of ks) super.delete(k)
  }
}
/** Lo que hace Cloudflare cuando llega la hora. */
async function sonarAlarma(m) {
  const b = env.MANADAS.bases.get(m.manada)
  const { alarma } = b
  b.alarma = null
  if (alarma) await b.objeto.alarm()
  return alarma
}

const secreto = () => randomBytes(32).toString('base64url')
let env
let enFondo = []
beforeEach(() => {
  enFondo = []
  env = {}
  env.MANADAS = objetos(Manada, env)
  env.FICHAS = objetos(Fichas, env)
  env.MENSAJERO = objetos(Mensajero, env)
  env.FOTOS = new Balde()
})

async function pedir(metodo, ruta, cuerpo, token) {
  const r = await servidor.fetch(new Request(`https://x/v1/${ruta}`, {
    method: metodo,
    body: cuerpo && JSON.stringify(cuerpo),
    headers: token ? { authorization: `Bearer ${token}` } : {},
  }), env)
  return { estado: r.status, ...(await r.json()) }
}
const en = (m, metodo, ruta, cuerpo, token = m.token) =>
  pedir(metodo, `manadas/${m.manada}${ruta}`, cuerpo, token)
const crear = (m) => en(m, 'POST', '', { persona: m.persona })
const entrar = (m, codigo, token) => en(m, 'POST', '/entrar', { codigo }, token)
async function dueno() {
  const yo = { manada: randomUUID(), persona: randomUUID(), token: secreto() }
  assert.equal((await crear(yo)).estado, 200)
  return yo
}
async function sumar(quien, rol) {
  const [codigo, persona, token] = [secreto(), randomUUID(), secreto()]
  assert.equal((await en(quien, 'POST', '/invitaciones', { codigo, persona, rol })).estado, 200)
  const r = await entrar(quien, codigo, token)
  assert.deepEqual([r.estado, r.persona, r.rol], [200, persona, rol])
  return { manada: quien.manada, codigo, persona, token }
}
const sync = (m, cambios = [], desde = 0) => en(m, 'POST', '/sync', { desde, cambios })
const reg = (contenido, id = randomUUID(), privado = false) => ({ id, contenido, privado })

test('lo que sube uno le llega al otro una sola vez', async () => {
  const a = await dueno()
  const b = await sumar(a, 'dueno')
  await sync(a, [reg('uno'), reg('dos')])
  const r = await sync(b)
  assert.deepEqual(r.registros.map((x) => x.contenido), ['uno', 'dos'])
  assert.equal(r.registros[0].autor, a.persona)
  assert.deepEqual((await sync(b, [], r.hasta)).registros, [])
})

test('una versión nueva vuelve a llegar aunque el otro ya estuviera al día', async () => {
  const a = await dueno()
  const b = await sumar(a, 'dueno')
  const id = randomUUID()
  await sync(a, [reg('viejo', id)])
  const { hasta } = await sync(b)
  await sync(a, [reg('nuevo', id)])
  assert.deepEqual((await sync(b, [], hasta)).registros.map((x) => x.contenido), ['nuevo'])
})

test('un cuidador no pisa la versión del dueño y queda marcado con su rol', async () => {
  const a = await dueno()
  const c = await sumar(a, 'cuidador')
  const id = randomUUID()
  await sync(a, [reg('del dueño', id)])
  await sync(c, [reg('del cuidador', id)])
  const { registros } = await sync(a)
  assert.deepEqual(registros.map((x) => [x.rol, x.contenido]),
    [['dueno', 'del dueño'], ['cuidador', 'del cuidador']])
})

test('las fotos de documentos no salen hacia un cuidador', async () => {
  const a = await dueno()
  const [c, v] = [await sumar(a, 'cuidador'), await sumar(a, 'veterinaria')]
  await sync(a, [reg('foto', undefined, true), reg('rutina')])
  assert.deepEqual((await sync(c)).registros.map((x) => x.contenido), ['rutina'])
  assert.equal((await sync(v)).registros.length, 2)
})

test('la invitación sirve una vez, y repetir con el mismo teléfono no falla', async () => {
  const a = await dueno()
  const b = await sumar(a, 'cuidador')
  assert.equal((await entrar(a, b.codigo, b.token)).estado, 200)
  assert.equal((await entrar(a, b.codigo, secreto())).estado, 410)
})

test('con un teléfono nuevo, el anterior de esa persona deja de entrar', async () => {
  const a = await dueno()
  const b = await sumar(a, 'dueno')
  const [codigo, token] = [secreto(), secreto()]
  await en(a, 'POST', '/invitaciones', { codigo, persona: b.persona, rol: 'dueno' })
  assert.equal((await sync(b)).estado, 200)
  assert.equal((await entrar(a, codigo, token)).estado, 200)
  assert.equal((await sync(b)).estado, 401)
  assert.equal((await sync({ ...b, token })).estado, 200)
})

test('se sabe quién ya entró, no quién solo tiene una invitación', async () => {
  const a = await dueno()
  const b = await sumar(a, 'cuidador')
  await en(a, 'POST', '/invitaciones', { codigo: secreto(), persona: randomUUID(), rol: 'dueno' })
  for (const m of [a, b]) assert.deepEqual((await sync(m)).dentro, [a.persona, b.persona].sort())
  await en(a, 'DELETE', `/miembros/${b.persona}`)
  assert.deepEqual((await sync(a)).dentro, [a.persona])
})

test('volver a mostrar el QR no anula el anterior, y al entrar se gastan todos', async () => {
  const a = await dueno()
  const [persona, uno, dos] = [randomUUID(), secreto(), secreto()]
  for (const codigo of [uno, dos]) await en(a, 'POST', '/invitaciones', { codigo, persona, rol: 'dueno' })
  assert.equal((await entrar(a, uno, secreto())).estado, 200)
  assert.equal((await entrar(a, dos, secreto())).estado, 410)
})

test('una invitación vencida no entra', async () => {
  const a = await dueno()
  const codigo = secreto()
  await en(a, 'POST', '/invitaciones', { codigo, persona: randomUUID(), rol: 'dueno' })
  base(a).exec('UPDATE invitaciones SET vence = 1')
  assert.equal((await entrar(a, codigo, secreto())).estado, 410)
})

test('solo un dueño invita y saca; al que sacan deja de recibir', async () => {
  const a = await dueno()
  const [c, v] = [await sumar(a, 'cuidador'), await sumar(a, 'veterinaria')]
  for (const m of [c, v]) {
    const cuerpo = { codigo: secreto(), persona: randomUUID(), rol: 'dueno' }
    assert.equal((await en(m, 'POST', '/invitaciones', cuerpo)).estado, 403)
    assert.equal((await en(m, 'DELETE', `/miembros/${a.persona}`)).estado, 403)
  }
  assert.equal((await en(a, 'DELETE', `/miembros/${c.persona}`)).estado, 200)
  assert.equal((await sync(c)).estado, 401)
  assert.equal((await sync(v)).estado, 200)
})

test('un dueño cambia el rol de los demás, y lo ya escrito conserva el que tenía', async () => {
  const a = await dueno()
  const [b, c] = [await sumar(a, 'dueno'), await sumar(a, 'cuidador')]
  const rol = (quien, a_quien, rol) => en(quien, 'POST', `/miembros/${a_quien.persona}`, { rol })
  await sync(a, [reg('carnet', undefined, true), reg('rutina')])
  await sync(c, [reg('de antes')])
  const { hasta } = await sync(c)

  assert.equal((await rol(c, c, 'dueno')).estado, 403)
  assert.equal((await rol(a, c, 'dueno')).estado, 200)
  // Ahora sí le llega la foto que no podía ver, aunque estuviera al día.
  const r = await sync(c, [reg('de ahora')], hasta)
  assert.equal(r.rol, 'dueno')
  assert.deepEqual(r.registros.map((x) => x.contenido).sort(), ['carnet', 'de ahora'])
  const roles = Object.fromEntries((await sync(b)).registros.map((x) => [x.contenido, x.rol]))
  assert.deepEqual(roles, { carnet: 'dueno', rutina: 'dueno', 'de antes': 'cuidador', 'de ahora': 'dueno' })

  // Nadie cambia el suyo, así que siempre queda un dueño.
  assert.equal((await rol(a, a, 'cuidador')).estado, 400)
  assert.equal((await rol(a, c, 'jefe')).estado, 400)
  assert.equal((await rol(c, a, 'cuidador')).estado, 200)
  assert.equal((await rol(a, c, 'cuidador')).estado, 403)
  assert.deepEqual((await sync(a)).registros.map((x) => x.contenido).includes('carnet'), false)
})

test('quien no ha usado su invitación entra con el rol nuevo', async () => {
  const a = await dueno()
  const [codigo, persona, token] = [secreto(), randomUUID(), secreto()]
  await en(a, 'POST', '/invitaciones', { codigo, persona, rol: 'cuidador' })
  assert.equal((await en(a, 'POST', `/miembros/${persona}`, { rol: 'veterinaria' })).estado, 200)
  assert.equal((await entrar(a, codigo, token)).rol, 'veterinaria')
})

test('una manada no se puede leer ni tomar desde otra', async () => {
  const [a, b] = [await dueno(), await dueno()]
  await sync(a, [reg('secreto')])
  assert.equal((await en(a, 'POST', '/sync', {}, b.token)).estado, 401)
  assert.equal((await en(a, 'DELETE', `/miembros/${a.persona}`, null, b.token)).estado, 401)
  assert.equal((await crear({ ...a, token: secreto() })).estado, 409)
  assert.equal((await sync(a)).registros.length, 1)
})

test('crear de nuevo con el mismo teléfono no falla', async () => {
  assert.equal((await crear(await dueno())).estado, 200)
})

test('probar una manada que no existe no crea nada', async () => {
  const m = { manada: randomUUID(), token: secreto() }
  assert.equal((await sync(m)).estado, 401)
  assert.equal((await entrar(m, secreto(), secreto())).estado, 410)
  assert.equal(base(m).prepare('SELECT COUNT(*) AS n FROM sqlite_master').get().n, 0)
})

test('cuando se va el último no queda nada', async () => {
  const a = await dueno()
  await sync(a, [reg('algo')])
  await en(a, 'DELETE', `/miembros/${a.persona}`)
  for (const t of ['miembros', 'registros', 'invitaciones'])
    assert.equal(base(a).prepare(`SELECT COUNT(*) AS n FROM ${t}`).get().n, 0)
})

test('las páginas no pierden ni repiten, por cantidad y por peso', async () => {
  const a = await dueno()
  for (let i = 0; i < 5; i++) await sync(a, Array.from({ length: 90 }, () => reg('x')), 1e9)
  for (let i = 0; i < 4; i++) await sync(a, [reg('y'.repeat(1_200_000))], 1e9)
  const vistos = []
  let r = { hasta: 0, mas: true }
  while (r.mas) {
    r = await sync(a, [], r.hasta)
    assert.ok(r.registros.length <= 200)
    vistos.push(...r.registros.map((x) => x.id))
  }
  assert.equal(vistos.length, 454)
  assert.equal(new Set(vistos).size, 454)
})

test('no guarda tokens ni códigos, solo sus huellas', async () => {
  const a = await dueno()
  const codigo = secreto()
  await en(a, 'POST', '/invitaciones', { codigo, persona: randomUUID(), rol: 'dueno' })
  const todo = JSON.stringify(['miembros', 'invitaciones'].map((t) => base(a).prepare(`SELECT * FROM ${t}`).all()))
  assert.ok(!todo.includes(a.token) && !todo.includes(codigo))
})

test('un pedido con un registro malo no guarda ninguno', async () => {
  const a = await dueno()
  assert.equal((await sync(a, [reg('bueno'), reg('', 'corto')])).estado, 400)
  assert.deepEqual((await sync(a)).registros, [])
})

test('rechaza lo que no corresponde', async () => {
  const a = await dueno()
  assert.equal((await en(a, 'POST', '/sync', {}, null)).estado, 401)
  assert.equal((await sync(a, [], -1)).estado, 400)
  assert.equal((await sync(a, [null])).estado, 400)
  assert.equal((await sync(a, [reg('z'.repeat(1_500_001))])).estado, 413)
  assert.equal((await en(a, 'POST', '/sync', [])).estado, 400)
  assert.equal((await en(a, 'POST', '', {})).estado, 400)
  assert.equal((await en(a, 'POST', '/otra', {})).estado, 404)
  assert.equal((await pedir('GET', 'otra')).estado, 404)
})

test('la página de invitación no manda el código al servidor', async () => {
  const r = await servidor.fetch(new Request('https://x/i'), env)
  assert.equal(r.status, 200)
  assert.match(r.headers.get('content-security-policy'), /default-src 'none'/)
})

// Fichas de mascotas

const FICHA = {
  especie: 'perro', raza: 'boyero-de-berna', sexo: 'hembra', nacimiento: '2024-05', esterilizada: true,
  condiciones: ['epilepsia'], pesos: [{ mes: '2026-12', kg: 8.44 }],
  salud: [{ clase: 'vacuna', producto: 'octuple', mes: '2026-12', proxima: '2027-12' }],
}
const fichas = () => env.FICHAS.bases.get('todas').db.prepare('SELECT * FROM fichas').all()

test('una ficha se guarda, se corrige y se borra con su secreto', async () => {
  const s = secreto()
  assert.equal((await pedir('PUT', 'fichas', FICHA, s)).estado, 200)
  assert.equal((await pedir('PUT', 'fichas', { ...FICHA, raza: 'beagle' }, s)).estado, 200)
  const [f, ...resto] = fichas()
  assert.equal(resto.length, 0)
  assert.equal(f.raza, 'beagle')
  assert.deepEqual(JSON.parse(f.datos).pesos, [{ mes: '2026-12', kg: 8.4 }])
  assert.ok(!JSON.stringify(f).includes(s))
  await pedir('DELETE', 'fichas', undefined, secreto())
  assert.equal(fichas().length, 1)
  assert.equal((await pedir('DELETE', 'fichas', undefined, s)).estado, 200)
  assert.equal(fichas().length, 0)
})

test('en una ficha nunca queda texto libre', async () => {
  const s = secreto()
  await pedir('PUT', 'fichas', {
    ...FICHA, nombre: 'Luna', chip: '98100', raza: 'la de Leo', nacimiento: '2024-05-13', condiciones: ['llamar a Ema', 'diabetes'],
    salud: [{ clase: 'vacuna', producto: 'Dra. Vale +569', mes: '2026-12', nota: 'Luna' }, { clase: 'constructor', mes: '2026-12' }],
  }, s)
  assert.deepEqual(JSON.parse(fichas()[0].datos), {
    version: 1, especie: 'perro', sexo: 'hembra', esterilizada: true, condiciones: ['diabetes'],
    pesos: [{ mes: '2026-12', kg: 8.4 }], salud: [{ clase: 'vacuna', mes: '2026-12' }],
  })
  assert.equal((await pedir('PUT', 'fichas', { especie: 'Luna' }, s)).estado, 400)
  assert.equal((await pedir('PUT', 'fichas', FICHA, 'corto')).estado, 401)
  assert.equal((await pedir('GET', 'fichas', undefined, s)).estado, 404)
})

// Notificaciones

const der = (k) => k.export({ type: 'pkcs8', format: 'pem' })
async function conPush(accion) {
  env.APNS_KEY = Buffer.from(der(generateKeyPairSync('ec', { namedCurve: 'P-256' }).privateKey)).toString('base64')
  Object.assign(env, {
    APNS_KEY_ID: 'K', APNS_TEAM_ID: 'T', APNS_TOPIC: 'cl.urcalab.pulga',
    FCM_SERVICE_ACCOUNT: JSON.stringify({
      project_id: 'p', client_email: 'a@b', private_key: der(generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey),
    }),
  })
  const real = globalThis.fetch
  const enviados = []
  let falla = null
  globalThis.fetch = async (url, o) => {
    if (url.includes('oauth2')) return Response.json({ access_token: 'g' })
    enviados.push({ url, cabeceras: o.headers, cuerpo: JSON.parse(o.body) })
    return falla ?? Response.json({})
  }
  const listo = async () => {
    while (enFondo.length) await enFondo.shift()
    return enviados.splice(0)
  }
  try {
    await accion(listo, (r) => { falla = r })
  } finally {
    globalThis.fetch = real
  }
}
async function unir(de, rol) {
  const m = { manada: de.manada, persona: randomUUID(), token: secreto() }
  const codigo = secreto()
  await en(de, 'POST', '/invitaciones', { codigo, persona: m.persona, rol })
  assert.equal((await entrar(m, codigo)).estado, 200)
  return m
}
const iphone = () => randomBytes(32).toString('hex')
const cambio = () => [{ id: randomUUID(), contenido: 'x', privado: false }]
const aviso = (para) => [{ id: `aviso-${randomUUID()}`, para, contenido: 'cifrado' }]

test('la novedad llega a los dueños y a los demás una señal muda', () => conPush(async (listo) => {
  const leo = await dueno()
  const [ema, cami, vale] = [await unir(leo, 'dueno'), await unir(leo, 'cuidador'), await unir(leo, 'veterinaria')]
  const destinos = { leo: iphone(), ema: iphone(), cami: 'f'.repeat(40) + ':APA', vale: iphone() }
  await en(leo, 'POST', '/telefono', { plataforma: 'ios', destino: destinos.leo })
  await en(ema, 'POST', '/telefono', { plataforma: 'ios-sandbox', destino: destinos.ema })
  await en(cami, 'POST', '/telefono', { plataforma: 'android', destino: destinos.cami })
  await en(vale, 'POST', '/telefono', { plataforma: 'ios', destino: destinos.vale })
  await en(leo, 'POST', '/sync', { cambios: cambio(), avisos: aviso('duenos') })
  const e = await listo()
  assert.equal(e.length, 3, 'a quien lo hizo no le llega')
  const a = (d) => e.find((x) => x.url.endsWith(d))
  assert.match(a(destinos.ema).url, /sandbox/)
  assert.equal(a(destinos.ema).cuerpo.contenido, 'cifrado')
  assert.equal(a(destinos.ema).cuerpo.manada, leo.manada)
  assert.equal(a(destinos.vale).cabeceras['apns-push-type'], 'background')
  assert.equal(a(destinos.vale).cuerpo.contenido, undefined)
  const android = e.find((x) => x.url.includes('fcm')).cuerpo.message
  assert.deepEqual([android.token, android.android.priority, android.data.contenido], [destinos.cami, 'NORMAL', undefined])

  await en(leo, 'POST', '/sync', { cambios: cambio(), avisos: aviso('todos') })
  assert.equal((await listo()).find((x) => x.url.includes('fcm')).cuerpo.message.data.contenido, 'cifrado')
  await en(leo, 'POST', '/sync', {})
  assert.equal((await listo()).length, 0, 'mirar si hay algo nuevo no despierta a nadie')
}))

test('todas las manadas usan la misma credencial de Apple', () => conPush(async (listo) => {
  const usadas = new Set()
  for (let i = 0; i < 2; i++) {
    const leo = await dueno()
    const ema = await unir(leo, 'dueno')
    await en(ema, 'POST', '/telefono', { plataforma: 'ios', destino: iphone() })
    await en(leo, 'POST', '/sync', { cambios: cambio() })
    for (const e of await listo()) usadas.add(e.cabeceras.authorization)
  }
  assert.equal(usadas.size, 1)
}))

test('se olvida un teléfono que ya no existe, el de quien sale y el de quien los apaga', () => conPush(async (listo, fallar) => {
  const leo = await dueno()
  const ema = await unir(leo, 'dueno')
  const telefonos = () => base(leo).prepare('SELECT * FROM telefonos').all().length
  const registrar = () => en(ema, 'POST', '/telefono', { plataforma: 'ios', destino: iphone() })
  await registrar()
  fallar(Response.json({ reason: 'Unregistered' }, { status: 410 }))
  await en(leo, 'POST', '/sync', { cambios: cambio() })
  await listo()
  assert.equal(telefonos(), 0)
  await registrar()
  await en(ema, 'POST', '/telefono', { destino: null })
  assert.equal(telefonos(), 0)
  await registrar()
  await en(leo, 'DELETE', `/miembros/${ema.persona}`)
  assert.equal(telefonos(), 0)
  assert.equal((await en(leo, 'POST', '/telefono', { plataforma: 'ios', destino: '../x' })).estado, 400)
}))

test('las notificaciones llegan también a una manada de antes', async () => {
  const leo = await dueno()
  base(leo).exec('DROP TABLE IF EXISTS telefonos')
  assert.equal((await en(leo, 'POST', '/telefono', { plataforma: 'ios', destino: iphone() })).estado, 200)
})

test('la ficha de ejemplo de las dos apps entra completa', async () => {
  const { ficha } = JSON.parse(readFileSync(new URL('../../ejemplos/ficha.json', import.meta.url)))
  assert.equal((await pedir('PUT', 'fichas', ficha, secreto())).estado, 200)
  assert.deepEqual(JSON.parse(fichas()[0].datos), { version: 1, ...ficha })
})

test('si la base se reinicia justo en ese momento, se repite el pedido', async () => {
  const leo = await dueno()
  for (const bases of [env.MANADAS, env.FICHAS]) {
    const { get } = bases
    let caidas = 1
    bases.get = (id) => ({ fetch: async (p) => { if (caidas-- > 0) { await p.text(); throw new Error('reset') } return get(id).fetch(p) } })
  }
  assert.equal((await en(leo, 'POST', '/sync', { cambios: cambio() })).estado, 200)
  assert.equal((await pedir('PUT', 'fichas', FICHA, secreto())).estado, 200)
})

// Fotos

async function foto(m, metodo, id, bytes, token = m.token) {
  const r = await servidor.fetch(new Request(`https://x/v1/manadas/${m.manada}/fotos/${id}`, {
    method: metodo, body: bytes,
    headers: {
      ...(token && { authorization: `Bearer ${token}` }), ...(bytes && { 'content-length': `${bytes.length}` }),
    },
  }), env)
  return { estado: r.status, bytes: Buffer.from(await r.arrayBuffer()) }
}
const jpg = Buffer.from('una foto cifrada')

test('la foto que sube un cuidador la baja toda la manada, tal cual', async () => {
  const a = await dueno()
  const [c, v] = [await sumar(a, 'cuidador'), await sumar(a, 'veterinaria')]
  const id = randomUUID()
  assert.equal((await foto(a, 'GET', id)).estado, 404)
  assert.equal((await foto(c, 'PUT', id, jpg)).estado, 200)
  // Repetir porque se cortó la señal da lo mismo.
  assert.equal((await foto(c, 'PUT', id, jpg)).estado, 200)
  for (const quien of [a, c, v]) {
    const r = await foto(quien, 'GET', id)
    assert.deepEqual([r.estado, r.bytes], [200, jpg])
  }
  assert.deepEqual([...env.FOTOS.keys()], [`${a.manada}/${id}`])
})

test('sin ser de la manada no se sube, ni se baja, ni se borra una foto', async () => {
  const [a, otra] = [await dueno(), await dueno()]
  const id = randomUUID()
  await foto(a, 'PUT', id, jpg)
  for (const token of [otra.token, secreto(), null]) {
    for (const [metodo, bytes] of [['GET'], ['DELETE'], ['PUT', jpg]]) {
      assert.equal((await foto(a, metodo, id, bytes, token)).estado, 401)
    }
  }
  // Ni desde otra manada con el mismo id.
  assert.equal((await foto(otra, 'GET', id)).estado, 404)
  const nadie = { manada: randomUUID(), token: secreto() }
  assert.equal((await foto(nadie, 'PUT', id, jpg)).estado, 401)
  assert.equal(env.FOTOS.size, 1)
})

test('una foto la borra quien la subió o un dueño, y sale de R2', async () => {
  const a = await dueno()
  const [b, c] = [await sumar(a, 'cuidador'), await sumar(a, 'cuidador')]
  const [una, dos] = [randomUUID(), randomUUID()]
  await foto(b, 'PUT', una, jpg)
  await foto(b, 'PUT', dos, jpg)
  assert.equal((await foto(c, 'DELETE', una)).estado, 403)
  assert.equal((await foto(c, 'PUT', una, jpg)).estado, 403)
  assert.equal((await foto(b, 'DELETE', una)).estado, 200)
  assert.equal((await foto(a, 'DELETE', dos)).estado, 200)
  assert.equal((await foto(a, 'DELETE', dos)).estado, 200)
  assert.equal((await foto(a, 'GET', una)).estado, 404)
  // Si R2 falla, no se olvida de lo que falta.
  env.FOTOS.caido = true
  await assert.rejects(sonarAlarma(a))
  env.FOTOS.caido = false
  await env.MANADAS.bases.get(a.manada).objeto.alarm()
  assert.equal(env.FOTOS.size, 0)
  assert.equal(await sonarAlarma(a), null)
})

test('al irse el último se borran también las fotos, sin tocar las de otros', async () => {
  const [a, otra] = [await dueno(), await dueno()]
  const b = await sumar(a, 'cuidador')
  await foto(a, 'PUT', randomUUID(), jpg)
  await foto(b, 'PUT', randomUUID(), jpg)
  await foto(otra, 'PUT', randomUUID(), jpg)
  await en(b, 'DELETE', `/miembros/${b.persona}`)
  assert.equal(await sonarAlarma(a), undefined)
  await en(a, 'DELETE', `/miembros/${a.persona}`)
  await sonarAlarma(a)
  assert.deepEqual([...env.FOTOS.keys()].map((k) => k.split('/')[0]), [otra.manada])
})

test('las fotos tienen un tamaño y un espacio máximos', async () => {
  const a = await dueno()
  assert.equal((await foto(a, 'PUT', randomUUID(), Buffer.alloc(3_000_001))).estado, 413)
  assert.equal((await foto(a, 'PUT', randomUUID(), Buffer.alloc(0))).estado, 400)
  assert.equal((await foto(a, 'PUT', 'x', jpg)).estado, 400)
  const id = randomUUID()
  await foto(a, 'PUT', id, jpg)
  base(a).prepare('INSERT INTO fotos VALUES (?, ?, ?)').run('relleno-1', a.persona, 499_999_980)
  assert.equal((await foto(a, 'PUT', randomUUID(), jpg)).estado, 413)
  // Volver a subir la misma no cuenta dos veces.
  assert.equal((await foto(a, 'PUT', id, jpg)).estado, 200)
})

test('un video pesa más que una foto y no le quita su lugar', async () => {
  const a = await dueno()
  const id = randomUUID()
  const video = randomBytes(5_000_000)
  assert.equal((await foto(a, 'PUT', id, video)).estado, 413)
  assert.equal((await foto(a, 'PUT', `${id}-video`, video)).estado, 200)
  assert.deepEqual((await foto(a, 'GET', `${id}-video`)).bytes, video)
  assert.equal((await foto(a, 'PUT', `${randomUUID()}-video`, Buffer.alloc(25_000_001))).estado, 413)
  assert.equal((await foto(a, 'PUT', `${randomUUID()}-video`, Buffer.alloc(0))).estado, 400)
  base(a).prepare('INSERT INTO fotos VALUES (?, ?, ?)').run('relleno-1-video', a.persona, 1_994_999_990)
  assert.equal((await foto(a, 'PUT', `${randomUUID()}-video`, jpg)).estado, 413)
  assert.equal((await foto(a, 'PUT', id, jpg)).estado, 200)
})

test('al borrar la portada se borra también su video', async () => {
  const a = await dueno()
  const [b, c] = [await sumar(a, 'cuidador'), await sumar(a, 'cuidador')]
  // Las que tienen los dos y la que alcanzó a subir solo el video.
  for (const partes of [['', '-video'], ['-video']]) {
    const id = randomUUID()
    for (const p of partes) await foto(b, 'PUT', id + p, jpg)
    assert.equal((await foto(c, 'DELETE', id)).estado, 403)
    assert.equal(env.FOTOS.size, partes.length)
    assert.equal((await foto(b, 'DELETE', id)).estado, 200)
    assert.equal((await foto(a, 'GET', `${id}-video`)).estado, 404)
    await sonarAlarma(a)
    assert.equal(env.FOTOS.size, 0)
  }
})

test('un video que se borra mientras sube no queda guardado', async () => {
  const a = await dueno()
  const id = randomUUID()
  env.FOTOS.alGuardar = async () => {
    env.FOTOS.alGuardar = null
    await foto(a, 'DELETE', id)
    await sonarAlarma(a)
    // Lo que llegó después de que R2 borrara.
    env.FOTOS.set(`${a.manada}/${id}-video`, jpg)
  }
  await foto(a, 'PUT', `${id}-video`, jpg)
  await sonarAlarma(a)
  assert.equal(env.FOTOS.size, 0)
})

test('un video cortado por un reinicio no se repite: lo manda de nuevo el teléfono', async () => {
  const a = await dueno()
  const { get } = env.MANADAS
  env.MANADAS.get = () => ({ fetch: async () => { throw new Error('reset') } })
  assert.equal((await foto(a, 'PUT', `${randomUUID()}-video`, jpg)).estado, 500)
  env.MANADAS.get = get
  assert.equal((await foto(a, 'PUT', `${randomUUID()}-video`, jpg)).estado, 200)
})
