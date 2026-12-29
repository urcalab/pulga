// El código y la clave van después del «#», que el navegador nunca manda al servidor.
export const INVITACION = `<!doctype html>
<html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>Pulga</title>
<style>
body{font:18px/1.5 system-ui,sans-serif;color:#12131a;background:#fff;max-width:26rem;margin:15vh auto;padding:0 24px}
h1{font-size:56px;font-weight:900;letter-spacing:-.04em;line-height:1;margin:0 0 16px}
a{display:block;background:#ea9230;color:#12131a;font-weight:700;text-align:center;text-decoration:none;padding:14px;border-radius:16px;margin:28px 0 12px}
p{margin:0 0 12px}.g{color:#5b5a63;font-size:16px}
.g a{display:inline;background:none;padding:0;margin:0;color:#a85a06;text-decoration:underline}
</style>
<img src="/icono-192.png" width="96" height="96" alt="">
<h1>Pulga</h1>
<p id="t">Comidas, paseos y salud de tu mascota, entre todos los que la cuidan.</p>
<div id="i" hidden><a id="b">Abrir en Pulga</a>
<p class="g">Si no pasa nada, <span id="n">instala Pulga</span> y vuelve a tocar el botón. La invitación sirve una sola vez y vence en siete días.</p></div>
<script>
if(location.hash.length>1){
document.getElementById('t').textContent='Te invitaron a cuidar a una mascota.'
document.getElementById('b').href='pulga://i'+location.hash
document.getElementById('i').hidden=false
if(/Android/.test(navigator.userAgent))document.getElementById('n').innerHTML='<a href="https://play.google.com/store/apps/details?id=cl.urcalab.pulga">instala Pulga</a>'}
</script></html>`
