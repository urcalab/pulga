// Notificaciones por Apple y Google. El texto viaja cifrado: ni ellos ni este servidor lo leen,
// lo abre el teléfono.

const texto = new TextEncoder()
const b64 = (v) => {
  const bytes = typeof v === 'string' ? texto.encode(v) : new Uint8Array(v)
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
}
const der = (pem) =>
  Uint8Array.from(atob(pem.replace(/-----[^-]+-----/g, '').replace(/\s/g, '')), (c) => c.charCodeAt(0))

async function jwt(cabecera, datos, pem, algoritmo) {
  const llave = await crypto.subtle.importKey('pkcs8', der(pem), algoritmo, false, ['sign'])
  const cuerpo = `${b64(JSON.stringify(cabecera))}.${b64(JSON.stringify(datos))}`
  return `${cuerpo}.${b64(await crypto.subtle.sign(algoritmo, llave, texto.encode(cuerpo)))}`
}
const segundos = () => Math.floor(Date.now() / 1000)
const DURA = 12 * 3600

/**
 * Uno solo para todas las manadas: Apple rechaza a quien cambia de credencial a cada rato, y así
 * se usa la misma por 40 minutos.
 */
export class Mensajero {
  constructor(ctx, env) {
    this.ctx = ctx
    this.env = env
  }

  async credencial(nombre, crear) {
    const guardada = await this.ctx.storage.get(nombre)
    if (guardada?.hasta > Date.now()) return guardada.token
    const nueva = { token: await crear(), hasta: Date.now() + 40 * 60_000 }
    await this.ctx.storage.put(nombre, nueva)
    return nueva.token
  }

  /** Recibe [{plataforma, destino, manada, aviso?}] y responde los destinos que ya no existen. */
  async fetch(pedido) {
    const envios = await pedido.json()
    const malos = await Promise.all(envios.map(async (e) => {
      try {
        const vive = e.plataforma === 'android' ? await this.google(e) : await this.apple(e)
        return vive ? null : e.destino
      } catch (error) {
        console.error(error.message)
        return null
      }
    }))
    return Response.json({ malos: malos.filter(Boolean) })
  }

  async apple({ plataforma, destino, manada, aviso }) {
    const { APNS_KEY, APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC } = this.env
    if (!APNS_KEY || !APNS_KEY_ID) return true
    // En 1Password la llave está en base64.
    const pem = APNS_KEY.includes('BEGIN') ? APNS_KEY : atob(APNS_KEY)
    const token = await this.credencial('apple', () =>
      jwt({ alg: 'ES256', kid: APNS_KEY_ID }, { iss: APNS_TEAM_ID, iat: segundos() }, pem,
        { name: 'ECDSA', namedCurve: 'P-256', hash: 'SHA-256' }))
    const servidor = plataforma === 'ios-sandbox' ? 'api.sandbox.push.apple.com' : 'api.push.apple.com'
    const r = await fetch(`https://${servidor}/3/device/${destino}`, {
      method: 'POST',
      headers: {
        authorization: `bearer ${token}`,
        'apns-topic': APNS_TOPIC,
        'apns-push-type': aviso ? 'alert' : 'background',
        'apns-priority': aviso ? '10' : '5',
        'apns-expiration': String(segundos() + DURA),
        'apns-collapse-id': aviso ? aviso.id : 'cambios',
      },
      body: JSON.stringify(aviso
        ? {
            aps: {
              alert: { title: 'Pulga', body: 'Hay novedades en la manada.' },
              sound: 'default', 'mutable-content': 1, 'content-available': 1, 'thread-id': manada,
            },
            manada, ...aviso,
          }
        : { aps: { 'content-available': 1 }, manada }),
    })
    if (r.ok) return true
    const { reason } = await r.json().catch(() => ({}))
    if (r.status === 410 || ['BadDeviceToken', 'DeviceTokenNotForTopic', 'Unregistered'].includes(reason)) return false
    throw new Error(`Apple ${r.status} ${reason ?? ''}`)
  }

  async google({ destino, manada, aviso }) {
    if (!this.env.FCM_SERVICE_ACCOUNT) return true
    const cuenta = JSON.parse(this.env.FCM_SERVICE_ACCOUNT)
    const token = await this.credencial('google', async () => {
      const aud = 'https://oauth2.googleapis.com/token'
      const firma = await jwt(
        { alg: 'RS256', typ: 'JWT' },
        { iss: cuenta.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud, iat: segundos(), exp: segundos() + 3600 },
        cuenta.private_key.replace(/\\n/g, '\n'), { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' })
      const r = await fetch(aud, {
        method: 'POST',
        body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: firma }),
      })
      const j = await r.json().catch(() => ({}))
      if (!j.access_token) throw new Error(`Google no dio acceso: ${r.status}`)
      return j.access_token
    })
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${cuenta.project_id}/messages:send`, {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify({
        message: {
          token: destino,
          data: { manada, ...aviso },
          android: { priority: aviso ? 'HIGH' : 'NORMAL', ttl: `${DURA}s`, ...(!aviso && { collapse_key: 'cambios' }) },
        },
      }),
    })
    if (r.ok) return true
    const { error } = await r.json().catch(() => ({}))
    const codigo = error?.details?.find((d) => d.errorCode)?.errorCode
    if (r.status === 404 || codigo === 'UNREGISTERED' || codigo === 'SENDER_ID_MISMATCH') return false
    throw new Error(`Google ${r.status} ${codigo ?? ''}`)
  }
}
