// Sincroniza los teléfonos de una manada. Guarda contenido cifrado que no puede leer.
// Las fichas de mascotas, que sí se leen, van aparte: ver fichas.js.

import { limpiar } from './fichas.js'
import { INVITACION } from './invitacion.js'

export { Fichas } from './fichas.js'
export { Mensajero } from './push.js'

const FIRMAS_ANDROID = [
  '11:E9:18:FE:6B:FA:27:3E:16:C5:CF:5A:BC:51:A2:C1:49:CA:AA:75:BF:89:2B:46:D3:31:64:15:05:4E:1A:1A',
  '7D:C9:90:29:BB:D3:C2:F7:DC:6B:34:13:CA:C4:48:26:0E:7B:24:3E:2F:DD:B2:0C:C2:C1:74:91:C4:90:71:BD',
  'D3:EE:04:DC:BF:D9:4E:D1:44:9A:C6:0D:80:67:65:D3:A3:C4:DC:0A:90:51:8F:4B:66:E0:66:23:0F:B3:EF:F9',
  '94:AE:90:58:57:3E:C2:A5:A9:EA:E0:DB:7E:72:4D:E9:58:80:ED:E6:86:0E:50:71:06:7A:AD:B6:02:6F:0C:B7',
]
const ROLES = ['dueno', 'cuidador', 'veterinaria']
const esId = (v) => typeof v === 'string' && /^[A-Za-z0-9-]{8,80}$/.test(v)
// 32 bytes en base64url
const esSecreto = (v) => typeof v === 'string' && /^[A-Za-z0-9_-]{43}$/.test(v)
const SEMANA = 7 * 24 * 3600 * 1000
const MAX_CONTENIDO = 1_500_000
const MAX_PEDIDO = 4_000_000
const MAX_MANADA = 50_000_000
const MAX_CAMBIOS = 100
const PAGINA = 200
const MAX_AVISOS = 20
const PAGINA_BYTES = 3_000_000
const MAX_FOTO = 3_000_000
// Unas mil fotos por manada.
const MAX_FOTOS = 500_000_000
// Un minuto pesa unos 16 MB.
const MAX_VIDEO = 25_000_000
// Unas dos horas por manada. Se cuentan aparte: los videos no dejan sin lugar a las fotos.
const MAX_VIDEOS = 2_000_000_000
// El video va en un archivo aparte de su portada, que es una foto como cualquiera.
const VIDEO = '-video'
const MINUTO = 60_000

class Falla extends Error {
  constructor(estado, codigo) {
    super(codigo)
    this.estado = estado
  }
}
const exigir = (ok, estado, codigo) => {
  if (!ok) throw new Falla(estado, codigo)
}
const responder = (cuerpo, status = 200) =>
  Response.json(cuerpo, { status, headers: { 'cache-control': 'no-store' } })

async function huella(texto) {
  const h = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(texto))
  return Array.from(new Uint8Array(h), (b) => b.toString(16).padStart(2, '0')).join('')
}

async function leer(pedido) {
  const texto = await pedido.text()
  exigir(texto.length <= MAX_PEDIDO, 413, 'muy-grande')
  let json
  try {
    json = JSON.parse(texto)
  } catch {}
  exigir(json && typeof json === 'object' && !Array.isArray(json), 400, 'invalido')
  return json
}

const ESQUEMA = `
  CREATE TABLE miembros (
    token TEXT PRIMARY KEY,         -- SHA-256 del token del teléfono
    persona TEXT NOT NULL,
    rol TEXT NOT NULL
  );
  CREATE TABLE invitaciones (
    codigo TEXT PRIMARY KEY,        -- SHA-256 del código del enlace
    persona TEXT NOT NULL,
    rol TEXT NOT NULL,
    vence INTEGER NOT NULL
  );
  -- Una versión por autor. Así lo que mande un cuidador nunca pisa lo de un dueño:
  -- cada teléfono junta las versiones y decide según el rol de quien escribió.
  CREATE TABLE registros (
    id TEXT NOT NULL,
    autor TEXT NOT NULL,
    rol TEXT NOT NULL,
    privado INTEGER NOT NULL,       -- 1: no se le entrega a un cuidador
    seq INTEGER NOT NULL,
    contenido TEXT NOT NULL,        -- cifrado con una clave que aquí nunca llega
    PRIMARY KEY (id, autor)
  );
  CREATE UNIQUE INDEX registros_seq ON registros (seq);`

// Aparte del esquema para que llegue también a las manadas que ya existían.
const TELEFONOS = `
  CREATE TABLE IF NOT EXISTS telefonos (
    persona TEXT PRIMARY KEY,
    plataforma TEXT NOT NULL,
    destino TEXT NOT NULL           -- a dónde le mandan notificaciones Apple o Google
  )`

// Las fotos y los videos van a R2, cifrados como todo lo demás. Aquí queda de quién es cada una
// y cuáles falta borrar allá.
const FOTOS = `
  CREATE TABLE IF NOT EXISTS fotos (
    id TEXT PRIMARY KEY,
    autor TEXT NOT NULL,
    bytes INTEGER NOT NULL
  );
  CREATE TABLE IF NOT EXISTS fotos_por_borrar (llave TEXT PRIMARY KEY)`

const esDestino = (plataforma, v) =>
  typeof v === 'string' &&
  (plataforma === 'android' ? /^[\w:-]{20,1000}$/ : /^[0-9a-f]{64,200}$/).test(v) &&
  ['android', 'ios', 'ios-sandbox'].includes(plataforma)

/** Una manada: su propia base, aparte de las demás. Atiende un pedido a la vez. */
export class Manada {
  constructor(ctx, env) {
    this.ctx = ctx
    this.env = env
  }

  sql(consulta, ...valores) {
    return this.ctx.storage.sql.exec(consulta, ...valores).toArray()
  }

  /** Mientras nadie la cree no se escribe nada: probar ids al azar no ocupa espacio. */
  existe() {
    return this.sql("SELECT 1 FROM sqlite_master WHERE name = 'miembros'").length > 0
  }

  async fetch(pedido) {
    return atrapar(async () => {
      const [, , , manada, accion = '', cual] = new URL(pedido.url).pathname.split('/')
      if (accion === 'fotos') return this.foto(pedido, manada, cual)
      const que = `${pedido.method} ${accion}`
      const cuerpo = pedido.method === 'POST' ? await leer(pedido) : {}
      const token = pedido.headers.get('authorization')?.replace(/^Bearer /, '') ?? ''
      // Todas las huellas antes de tocar la base: desde aquí no hay esperas, así
      // que dos teléfonos no pueden mezclarse a medio camino.
      const h = {
        token: esSecreto(token) ? await huella(token) : null,
        codigo: esSecreto(cuerpo.codigo) ? await huella(cuerpo.codigo) : null,
      }
      exigir(h.token, 401, 'fuera')
      const envios = []
      const respuesta = this.ctx.storage.transactionSync(() => {
        if (que === 'POST ') return this.crear(cuerpo, h)
        exigir(this.existe(), que === 'POST entrar' ? 410 : 401, que === 'POST entrar' ? 'invitacion-vencida' : 'fuera')
        this.sql(TELEFONOS)
        if (que === 'POST entrar') return this.entrar(h)
        const [yo] = this.sql('SELECT persona, rol FROM miembros WHERE token = ?', h.token)
        // El teléfono lo entiende como «te sacaron de la manada».
        exigir(yo, 401, 'fuera')
        if (que === 'POST invitaciones') return this.invitar(yo, cuerpo, h)
        if (que === 'POST sync') {
          const r = this.sincronizar(yo, cuerpo)
          envios.push(...this.porAvisar(yo, cuerpo, manada))
          return r
        }
        if (que === 'POST telefono') return this.telefono(yo, cuerpo)
        if (que === 'POST miembros') return this.cambiarRol(yo, cual, cuerpo)
        if (que === 'DELETE miembros') return this.sacar(yo, cual, manada)
        throw new Falla(404, 'no-existe')
      })
      if (que === 'DELETE miembros') this.borrarPronto()
      // La respuesta no espera a Apple ni a Google.
      if (envios.length) this.ctx.waitUntil(this.avisar(envios))
      return respuesta
    })
  }

  /** Una foto o un video: subirlo, bajarlo o borrarlo. */
  async foto(pedido, manada, id) {
    exigir(esId(id), 400, 'invalido')
    const token = pedido.headers.get('authorization')?.replace(/^Bearer /, '')
    exigir(esSecreto(token), 401, 'fuera')
    const video = id.endsWith(VIDEO)
    const [maximo, espacio] = video ? [MAX_VIDEO, MAX_VIDEOS] : [MAX_FOTO, MAX_FOTOS]
    const sube = pedido.method === 'PUT'
    const largo = Number(pedido.headers.get('content-length') ?? 0)
    exigir(!sube || largo <= maximo, 413, 'muy-grande')
    exigir(!sube || !video || largo > 0, 400, 'invalido')
    // Un video no cabe holgado en la memoria: pasa de largo hacia R2.
    const [h, bytes] = [await huella(token), sube && !video ? await pedido.arrayBuffer() : null]
    exigir(this.existe(), 401, 'fuera')
    const [yo] = this.sql('SELECT persona, rol FROM miembros WHERE token = ?', h)
    exigir(yo, 401, 'fuera')
    this.sql(FOTOS)
    const buscar = (cual) => this.sql('SELECT autor, bytes FROM fotos WHERE id = ?', cual)[0]
    const previa = buscar(id)
    const llave = `${manada}/${id}`

    if (sube) {
      const pesa = bytes?.byteLength ?? largo
      exigir(pesa > 0, 400, 'invalido')
      exigir(pesa <= maximo, 413, 'muy-grande')
      exigir(!previa || previa.autor === yo.persona, 403, 'ajena')
      const [{ usado }] = this.sql(
        'SELECT COALESCE(SUM(bytes), 0) AS usado FROM fotos WHERE id <> ? AND (id LIKE ?) = ?',
        id, `%${VIDEO}`, video ? 1 : 0)
      exigir(usado + pesa <= espacio, 413, 'lleno')
      // Se anota antes de guardarla: así nunca hay en R2 una foto que nadie sepa borrar.
      this.sql('INSERT OR REPLACE INTO fotos VALUES (?, ?, ?)', id, yo.persona, pesa)
      await this.env.FOTOS.put(llave, bytes ?? deLargo(pedido.body, largo))
      // La quitaron mientras subía: puede que ya se haya borrado allá, y recién terminó de llegar.
      if (!buscar(id)) {
        this.sql('INSERT OR IGNORE INTO fotos_por_borrar VALUES (?)', llave)
        this.borrarPronto()
      }
      return responder({})
    }
    if (pedido.method === 'GET') {
      const foto = previa && (await this.env.FOTOS.get(llave))
      exigir(foto, 404, 'no-existe')
      return new Response(foto.body, {
        headers: { 'content-type': 'application/octet-stream', 'cache-control': 'no-store' },
      })
    }
    exigir(pedido.method === 'DELETE', 404, 'no-existe')
    // Con la portada se va su video.
    const suyas = [id, id + VIDEO].filter((cual) => {
      const f = buscar(cual)
      exigir(!f || f.autor === yo.persona || yo.rol === 'dueno', 403, 'ajena')
      return f
    })
    if (suyas.length) {
      this.ctx.storage.transactionSync(() => {
        for (const cual of suyas) {
          this.sql('INSERT OR IGNORE INTO fotos_por_borrar VALUES (?)', `${manada}/${cual}`)
          this.sql('DELETE FROM fotos WHERE id = ?', cual)
        }
      })
      this.borrarPronto()
    }
    return responder({})
  }

  /** En un minuto, para que alcance a terminar una subida que venía en camino. */
  borrarPronto() {
    this.sql(FOTOS)
    if (this.sql('SELECT 1 FROM fotos_por_borrar LIMIT 1').length) {
      this.ctx.storage.setAlarm(Date.now() + MINUTO)
    }
  }

  /** Si R2 no contesta, Cloudflare vuelve a llamar hasta que resulte. */
  async alarm() {
    // R2 borra hasta mil por pedido.
    const llaves = this.sql('SELECT llave FROM fotos_por_borrar LIMIT 1000').map((f) => f.llave)
    if (!llaves.length) return
    await this.env.FOTOS.delete(llaves)
    for (const llave of llaves) this.sql('DELETE FROM fotos_por_borrar WHERE llave = ?', llave)
    this.borrarPronto()
  }

  /** Dónde recibe notificaciones esta persona. Sin destino, deja de recibirlas. */
  telefono(yo, { plataforma, destino }) {
    this.sql('DELETE FROM telefonos WHERE persona = ?', yo.persona)
    if (destino != null) {
      exigir(esDestino(plataforma, destino), 400, 'invalido')
      this.sql('INSERT INTO telefonos VALUES (?, ?, ?)', yo.persona, plataforma, destino)
    }
    return responder({})
  }

  /**
   * A los demás les llega la novedad, si les toca. Si no, una señal muda para que su teléfono se
   * ponga al día y no recuerde algo que ya se hizo.
   */
  porAvisar(yo, { cambios = [], avisos = [] }, manada) {
    if (!cambios.length && !avisos.length) return []
    return this.sql(
      `SELECT t.plataforma, t.destino, m.rol FROM telefonos t JOIN miembros m USING (persona)
       WHERE persona <> ?`, yo.persona,
    ).flatMap(({ rol, ...t }) => {
      const suyos = avisos.filter((a) => rol === 'dueno' || (a.para === 'todos' && rol === 'cuidador'))
      return suyos.length
        ? suyos.map(({ id, contenido }) => ({ ...t, manada, aviso: { id, contenido } }))
        : [{ ...t, manada }]
    })
  }

  async avisar(envios) {
    const r = await base(this.env.MENSAJERO, 'unico', new Request('https://pulga/', {
      method: 'POST', body: JSON.stringify(envios),
    }))
    for (const destino of (await r.json()).malos) this.sql('DELETE FROM telefonos WHERE destino = ?', destino)
  }

  crear({ persona }, h) {
    exigir(esId(persona), 400, 'invalido')
    if (!this.existe()) this.ctx.storage.sql.exec(ESQUEMA)
    if (!this.sql('SELECT 1 FROM miembros LIMIT 1').length) {
      this.sql("INSERT INTO miembros VALUES (?, ?, 'dueno')", h.token, persona)
    }
    // Repetir el pedido porque se cortó la señal da el mismo resultado.
    exigir(this.sql('SELECT 1 FROM miembros WHERE token = ?', h.token).length, 409, 'existe')
    return responder({})
  }

  invitar(yo, { persona, rol }, h) {
    exigir(yo.rol === 'dueno', 403, 'solo-duenos')
    exigir(h.codigo && esId(persona) && ROLES.includes(rol), 400, 'invalido')
    const ahora = Date.now()
    // La anterior sigue sirviendo: el enlace que ya se mandó no se pierde por volver a mostrar el QR.
    this.sql('DELETE FROM invitaciones WHERE vence < ?', ahora)
    this.sql('INSERT INTO invitaciones VALUES (?, ?, ?, ?)', h.codigo, persona, rol, ahora + SEMANA)
    return responder({ vence: ahora + SEMANA })
  }

  entrar(h) {
    exigir(h.codigo, 400, 'invalido')
    const [inv] = this.sql(
      'DELETE FROM invitaciones WHERE codigo = ? AND vence >= ? RETURNING persona, rol', h.codigo, Date.now())
    if (inv) {
      this.sql('DELETE FROM invitaciones WHERE persona = ?', inv.persona)
      // Un teléfono por persona: con uno nuevo, el perdido o vendido deja de entrar.
      this.sql('DELETE FROM miembros WHERE persona = ?', inv.persona)
      this.sql('DELETE FROM telefonos WHERE persona = ?', inv.persona)
      this.sql('INSERT OR REPLACE INTO miembros VALUES (?, ?, ?)', h.token, inv.persona, inv.rol)
    }
    const [m] = this.sql('SELECT persona, rol FROM miembros WHERE token = ?', h.token)
    exigir(m, 410, 'invitacion-vencida')
    return responder(m)
  }

  sincronizar(yo, { desde = 0, cambios = [], avisos = [] }) {
    exigir(Number.isSafeInteger(desde) && desde >= 0, 400, 'invalido')
    exigir(Array.isArray(cambios) && cambios.length <= MAX_CAMBIOS, 400, 'invalido')
    for (const c of cambios) {
      exigir(esId(c?.id) && typeof c.contenido === 'string' && c.contenido.length > 0, 400, 'invalido')
      exigir(c.contenido.length <= MAX_CONTENIDO, 413, 'muy-grande')
    }
    exigir(Array.isArray(avisos) && avisos.length <= MAX_AVISOS, 400, 'invalido')
    for (const a of avisos) {
      // Apple y Google aceptan 4 KB por notificación.
      exigir(esId(a?.id) && a.id.length <= 64 && typeof a.contenido === 'string' && a.contenido.length <= 3000, 400, 'invalido')
    }
    if (cambios.length) {
      let [{ seq, usado }] = this.sql(
        'SELECT COALESCE(MAX(seq), 0) AS seq, COALESCE(SUM(LENGTH(contenido)), 0) AS usado FROM registros')
      exigir(usado + cambios.reduce((n, c) => n + c.contenido.length, 0) <= MAX_MANADA, 413, 'lleno')
      for (const c of cambios) {
        this.sql('INSERT OR REPLACE INTO registros (id, autor, rol, privado, seq, contenido) VALUES (?, ?, ?, ?, ?, ?)',
          c.id, yo.persona, yo.rol, c.privado ? 1 : 0, ++seq, c.contenido)
      }
    }
    const visible = "(privado = 0 OR ? <> 'cuidador')"
    // Primero los tamaños, para no traer a memoria una página llena de fotos.
    const pagina = this.sql(
      `SELECT seq, LENGTH(contenido) AS largo FROM registros WHERE seq > ? AND ${visible} ORDER BY seq LIMIT ?`,
      desde, yo.rol, PAGINA + 1)
    let [hasta, bytes, n] = [desde, 0, 0]
    for (const f of pagina) {
      bytes += f.largo
      if (n === PAGINA || (n > 0 && bytes > PAGINA_BYTES)) break
      hasta = f.seq
      n++
    }
    const registros = this.sql(
      `SELECT id, autor, rol, contenido FROM registros WHERE seq > ? AND seq <= ? AND ${visible} ORDER BY seq`,
      desde, hasta, yo.rol)
    // Quiénes ya entraron, para no ofrecer invitarlos otra vez.
    const dentro = this.sql('SELECT persona FROM miembros ORDER BY persona').map((m) => m.persona)
    return responder({ registros, hasta, mas: n < pagina.length, rol: yo.rol, dentro })
  }

  /** Lo que esa persona ya escribió conserva el rol que tenía entonces. */
  cambiarRol(yo, persona, { rol }) {
    exigir(yo.rol === 'dueno', 403, 'solo-duenos')
    // Nadie cambia el suyo: así una manada nunca se queda sin dueños.
    exigir(esId(persona) && persona !== yo.persona && ROLES.includes(rol), 400, 'invalido')
    const [antes] = this.sql('SELECT rol FROM miembros WHERE persona = ?', persona)
    this.sql('UPDATE miembros SET rol = ? WHERE persona = ?', rol, persona)
    // Puede que todavía no haya usado su invitación.
    this.sql('UPDATE invitaciones SET rol = ? WHERE persona = ?', rol, persona)
    if (antes?.rol === 'cuidador' && rol !== 'cuidador') {
      // Lo que no podía ver quedó atrás de lo que ya recibió: vuelve a la fila para que le llegue.
      for (const { id, autor } of this.sql('SELECT id, autor FROM registros WHERE privado = 1 ORDER BY seq')) {
        this.sql('UPDATE registros SET seq = (SELECT MAX(seq) + 1 FROM registros) WHERE id = ? AND autor = ?', id, autor)
      }
    }
    return responder({})
  }

  /** Un dueño saca a cualquiera; los demás solo pueden irse. */
  sacar(yo, persona, manada) {
    exigir(yo.rol === 'dueno' || persona === yo.persona, 403, 'solo-duenos')
    this.sql('DELETE FROM miembros WHERE persona = ?', persona)
    this.sql('DELETE FROM invitaciones WHERE persona = ?', persona)
    this.sql('DELETE FROM telefonos WHERE persona = ?', persona)
    // Cuando se va el último no queda nada guardado.
    if (!this.sql('SELECT 1 FROM miembros LIMIT 1').length) {
      this.sql('DELETE FROM registros')
      this.sql('DELETE FROM invitaciones')
      this.sql(FOTOS)
      this.sql("INSERT OR IGNORE INTO fotos_por_borrar SELECT ? || '/' || id FROM fotos", manada)
      this.sql('DELETE FROM fotos')
    }
    return responder({})
  }
}

/** R2 pide saber de antemano cuánto va a llegar. */
function deLargo(cuerpo, largo) {
  if (!globalThis.FixedLengthStream) return cuerpo
  const { readable, writable } = new FixedLengthStream(largo)
  // Si se corta, falla también la lectura, y con ella el guardado.
  cuerpo.pipeTo(writable).catch(() => {})
  return readable
}

async function atrapar(accion) {
  try {
    return await accion()
  } catch (e) {
    if (e instanceof Falla) return responder({ error: e.message }, e.estado)
    console.error(e.message)
    return responder({ error: 'servidor' }, 500)
  }
}

/**
 * Cloudflare reinicia las bases cada cierto tiempo, y siempre al publicar: el pedido que justo venía
 * en camino falla. Todos se pueden repetir sin que nada quede dos veces.
 */
async function base(bases, nombre, pedido) {
  // Un video no se guarda en memoria para repetirlo: el teléfono lo manda de nuevo.
  const otra = pedido.method === 'PUT' && pedido.url.endsWith(VIDEO) ? null : pedido.clone()
  const pedir = (p) => bases.get(bases.idFromName(nombre)).fetch(p)
  try {
    return await pedir(pedido)
  } catch (e) {
    if (!otra) throw e
    console.error('reintento:', e.message)
    return pedir(otra)
  }
}

/** Para lo que está abierto a cualquiera. La IP solo se cuenta, no se guarda. */
async function limitar(pedido, env, que = '') {
  const ip = pedido.headers.get('cf-connecting-ip') ?? ''
  const { success } = (await env.LIMITE?.limit({ key: que + ip })) ?? { success: true }
  exigir(success, 429, 'muy-seguido')
}

async function guardarFicha(pedido, env) {
  exigir(['PUT', 'DELETE'].includes(pedido.method), 404, 'no-existe')
  const secreto = pedido.headers.get('authorization')?.replace(/^Bearer /, '')
  exigir(esSecreto(secreto), 401, 'fuera')
  await limitar(pedido, env)
  const ficha = pedido.method === 'PUT' ? limpiar(await leer(pedido)) : null
  exigir(ficha || pedido.method === 'DELETE', 400, 'invalido')
  return base(env.FICHAS, 'todas', new Request('https://pulga/', {
    method: 'POST', body: JSON.stringify({ id: await huella(secreto), ficha }),
  }))
}

async function atender(pedido, env) {
  const ruta = new URL(pedido.url).pathname
  const que = `${pedido.method} ${ruta}`
  if (que === 'GET /i') {
    return new Response(INVITACION, {
      headers: {
        'content-type': 'text/html; charset=utf-8',
        'content-security-policy':
          "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src 'self'; frame-ancestors 'none'",
        'referrer-policy': 'no-referrer',
      },
    })
  }
  // Para que iPhone abra la app directo al escanear la invitación.
  if (que === 'GET /.well-known/apple-app-site-association') {
    return Response.json({
      applinks: { details: [{ appIDs: ['37AKWW8NZ2.cl.urcalab.pulga'], components: [{ '/': '/i' }] }] },
    })
  }
  // Lo mismo para Android. Son las llaves con que Google Play firma la app y, la última, la de
  // subida, para las que se instalan sin pasar por la tienda.
  if (que === 'GET /.well-known/assetlinks.json') {
    return Response.json([{
      relation: ['delegate_permission/common.handle_all_urls'],
      target: { namespace: 'android_app', package_name: 'cl.urcalab.pulga', sha256_cert_fingerprints: FIRMAS_ANDROID },
    }])
  }
  if (ruta === '/v1/fichas') return guardarFicha(pedido, env)
  // /v1/manadas/<id>[/entrar | /invitaciones | /sync | /telefono | /miembros/<persona> | /fotos/<foto>]
  const manada = ruta.match(/^\/v1\/manadas\/([A-Za-z0-9-]{8,80})(\/entrar)?/)
  exigir(manada, 404, 'no-existe')
  if (pedido.method === 'POST' && (manada[2] || ruta.endsWith(manada[1]))) {
    await limitar(pedido, env)
  }
  if (pedido.method === 'PUT') await limitar(pedido, env, 'fotos:')
  return base(env.MANADAS, manada[1], pedido)
}

export default {
  fetch: (pedido, env) => atrapar(() => atender(pedido, env)),
}
