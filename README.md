# Pulga

La rutina, la salud y los paseos de una mascota, entre todos los que la cuidan.
Cada teléfono tiene todos los datos y funciona sin conexión. Un servidor mínimo
los pone al día, sin cuentas y sin poder leer lo que pasa por él.

- `iphone/`: Swift y SwiftUI, desde iOS 17.
- `android/`: Kotlin con las vistas del sistema, desde Android 8. Su única librería es la de notificaciones de Firebase.
- `servidor/`: Cloudflare Workers en `pulga.urcalab.com`, con una base por manada. También sirve
  lo que sale de `sitio/`.
- `sitio/`: Astro, sin JavaScript ni cookies: la página, los términos y la política de privacidad.
- `assets/`: el logo (`logo.svg`) y `logo.sh`, que rehace los íconos. El dibujo completo es `pulga.png`.
- `comun/`: el catálogo de razas, vacunas y condiciones que usan los tres.
- `ejemplos/`: archivos que leen las pruebas de las dos apps, para que sigan entendiéndose.

## Cómo se juntan los datos

Cada cambio lleva la marca de cuándo y en qué teléfono se hizo, y gana el último.
Lo borrado deja una marca para que no vuelva a aparecer. Los datos de la manada
no salen del teléfono hasta invitar a alguien; la ficha sin nombres sale aparte.

La invitación es un enlace, o su QR, con tres partes: la manada, un código de un
solo uso que vence en siete días y la clave que descifra los datos. La clave va
después del `#`, así que el navegador nunca la manda al servidor.

| Rol | Ve | Cambia |
| --- | --- | --- |
| Dueño/a | Todo | Todo, e invita |
| Cuidador/a | Todo menos fotos de documentos | Marca lo que hace, le suma fotos y videos y pone la suya |
| Veterinaria/o | Todo | La ficha, la salud, el peso y los veterinarios, y pone su foto |

Cada persona usa un solo teléfono: al entrar con otro, el anterior se desconecta. Se puede invitar
varias veces a la misma persona y sirven todos los enlaces, hasta que entra con uno. Cada `sync`
devuelve en `dentro` quiénes ya entraron; a los demás la app ofrece invitarlos.

Un dueño le cambia el rol a cualquiera menos a sí mismo, así siempre queda uno. El rol está en
la ficha de la persona y en el servidor, que marca con él lo que cada quien escribe; por eso el
teléfono avisa primero al servidor (`POST /miembros/<persona>`) y después manda la ficha.
Al irse la última persona se borra todo lo del servidor.

## El inicio

Arriba va lo que falta hoy y debajo lo que ya se hizo, por día y lo último primero. Aparecen siete días
más cada vez que se llega al final. Lo que quedó sin marcar se ofrece hasta siete días después. Si la
misma comida o remedio se marcó más de una vez, lo dice la última.

El círculo marca una tarea de una vez, salvo en un paseo: ahí lo empieza. «Salir a pasear» cumple el
paseo más cercano de hoy que siga sin marcar, hasta dos horas antes o después; si no hay, queda
aparte de la rutina.

## Corregir lo marcado

Tocar algo abre sus datos: la hora, la nota, las fotos y videos y, en un paseo, los minutos, el pipí y el popó.
Si aún no está marcado, sirve para marcarlo con esos datos, como un paseo que ya se dio. Cada quien corrige lo suyo y un dueño, lo de todos y también quién lo hizo. Se guarda el
mismo `hecho` con su id, y solo si algo cambió.

## Lo que hoy no va

Un dueño desliza una tarea a la izquierda y sale solo de ese día. Es un registro `quitada`
(`rutina`, `fecha` y `persona`) con id `no-<rutina>-<fecha>`, para que dos teléfonos no la quiten dos
veces. La rutina no cambia, y si alguien igual la hizo, se ve.

## Las fotos y los videos

Antes de guardarse, las fotos pasan por «Encuadrar»: se mueven, se acercan y se giran dentro del marco en
que se van a ver. Es un círculo para la mascota y las personas, 1,6 a 1 para la manada, y en el resto
lo elige quien la sube: completa, cuadrada, horizontal o vertical.

La foto se guarda entera y el encuadre aparte, así que se puede cambiar cuando se quiera. Va escrito
en un comentario al principio del mismo JPEG: `pulga`, los cuartos de vuelta y la zona que se ve, en
diezmilésimos (`pulga 0 0 2500 10000 5000`). Una versión que no lo conoce muestra la foto entera.

Van en todo lo que se marca o se anota: comidas, paseos, remedios y notas. Cada una es un registro
`foto-paseo` (`hecho`, `persona`, `proporcion`, `encuadre` y `puesta`), para que dos personas puedan
sumar a lo mismo sin pisarse; el nombre quedó de cuando solo iban en los paseos. `proporcion` es el
ancho dividido en el alto, y sirve para dejarle su lugar a la foto antes de que llegue; las que no la
traen se ven a 1,25.
`encuadre` y `puesta` están solo si se volvió a encuadrar: el primero reemplaza al de la imagen, que
no se sube de nuevo, y la segunda es la marca con que se sumó, para que no cambie de lugar.

La imagen va aparte: el teléfono la achica a 1600 px (hasta 2048 si se ve solo una parte), con lo que
pierde la ubicación, la cifra con la clave de la manada y la sube a R2 (`pulga-fotos`) con el id del
registro como nombre. Son hasta 10 en cada cosa y 500 MB por manada.

En el teléfono, `fotos/<manada>` guarda lo que falta subir; una vez arriba pasa a la caché del
sistema y se vuelve a bajar si hace falta. Sin manada, las fotos no salen del teléfono.

La encuadra o la borra quien la sacó o un dueño. Al borrarla, el servidor la saca de R2 un minuto
después, con una alarma que reintenta si falla.

Un video dura hasta un minuto: de uno más largo se elige desde dónde. El teléfono lo deja en 720p,
H.264 y unos 2 Mbps (16 MB el minuto), sin la ubicación. En Android lo hace `Achicador.kt`, a mano,
porque la biblioteca que lo resuelve pesa más que toda la app.

Se guarda como una foto más: el registro `foto-paseo` lleva `video` en `true`, la imagen es la
portada, y el video va en otro archivo con el mismo id terminado en `-video`. Una versión que no los
conoce muestra la portada. Se cifra por trozos de 1 MB, porque entero no cabe en la memoria de un
teléfono: cada trozo lleva autenticado `<manada>/<id>.mp4/<número>/<cuántos son>`.

Sube aparte de la sincronización, para que lo que se marca no lo espere, y se baja al abrirlo. Lo hace
el sistema (`Subidas.swift` en iPhone, `TareaSync` en Android), así que sigue aunque se cierre la app. Hay
2 GB por manada solo para videos, unas dos horas. Si se llenan, los nuevos quedan en el teléfono que
los grabó hasta que se borre alguno. Borrar la portada borra también el video.

Las fotos de perfil son chicas y van dentro de un registro cifrado, como el resto de los datos:

| Foto | Registro | Quién la pone |
| --- | --- | --- |
| La mascota | `mascota`, en `foto` | Dueños y veterinaria |
| La manada | `foto-manada`, siempre con ese id | Dueños |
| Cada persona | `foto-persona` (`persona` y `jpg`), con id `cara-<persona>` | Ella misma o un dueño |

Al agregar un tipo de registro que un cuidador puede escribir, sube la versión de `Enlace` en las dos
apps: así un teléfono que lo rechazó por no conocerlo recibe todo de nuevo.

## La ficha sin nombres

Encendida al crear una mascota, y cualquier dueño la apaga en Manada. Es lo único
que el servidor puede leer:

    {"especie": "perro", "raza": "boyero-de-berna", "sexo": "hembra", "nacimiento": "2024-05",
     "esterilizada": true, "pesos": [{"mes": "2026-12", "kg": 18.4}], "salud": […], "condiciones": […]}

El ejemplo completo está en `ejemplos/ficha.json`. Solo lleva códigos de
`comun/catalogo.json`: lo que no está ahí no se manda, para que un nombre escrito en
cualquier campo no se escape. Al apagarla se borra, y también tras 24 meses sin cambios.
Si cambia lo que lleva, cambian a la vez la política, los términos y el texto de las apps.

## El carnet

En Salud, las vacunas y la desparasitación van como en el carnet de papel. Un registro
`salud` lleva `clase`, `titulo`, `fecha`, `proxima`, `lugar` y `nota`; si es algo que se
le da, también `dosis` y `producto`; y si es vacuna, `serie` y `vence`, de la etiqueta
del frasco. El peso de un antiparasitario es un registro `peso` con id `peso-<id>`: sale
en su curva y no suena aparte. Nada de eso va en la ficha sin nombres.

## Notificaciones

El teléfono donde pasa algo escribe el aviso y lo cifra; el servidor lo reparte sin
poder leerlo, y el teléfono que lo recibe lo descifra (en iPhone, `PulgaAvisos`).

| Qué pasó | A quién |
| --- | --- |
| Alguien marcó algo o volvió de un paseo | Los demás dueños |
| Alguien anotó algo con una nota | Los demás dueños |
| Hay algo nuevo en la salud o un peso nuevo | Los demás dueños |
| Alguien entró a la manada | Los demás dueños |
| Dos personas marcaron la misma comida o remedio | Todos menos la veterinaria |

Los horarios, las vacunas y «sin marcar» los avisa cada teléfono solo, sin conexión.

Las reglas están escritas dos veces, en `iphone/Pulga` y en
`android/app/src/main/java/cl/urcalab/pulga`. Un cambio en una va también en la otra.

## iPhone

El proyecto sale de `iphone/project.yml`. Al agregar archivos, `cd iphone && xcodegen`.

    xcodebuild test -project iphone/Pulga.xcodeproj -scheme Pulga -destination 'name=iPhone 18 Pro'

### Subir a TestFlight

Sube `CURRENT_PROJECT_VERSION` en `project.yml` y, dentro de `iphone/`:

    xcodegen
    xcodebuild -project Pulga.xcodeproj -scheme Pulga -configuration Release \
      -destination 'generic/platform=iOS' -archivePath /tmp/Pulga.xcarchive -allowProvisioningUpdates archive
    xcodebuild -exportArchive -archivePath /tmp/Pulga.xcarchive -exportPath /tmp/pulga \
      -exportOptionsPlist subir.plist -allowProvisioningUpdates
    xcrun altool --upload-app -f /tmp/pulga/Pulga.ipa -t ios --apiKey … --apiIssuer …

La llave está en 1Password: «App Store Connect - Wave upload». El grupo «Casa» recibe
cada versión sola. Al grupo «Con el link» hay que agregarle la versión en App Store Connect;
su link es https://testflight.apple.com/join/d6jmf8AE.

## Android

    cd android
    ./gradlew testDebugUnitTest
    ./gradlew assembleRelease

Las notificaciones usan Firebase. Copia `android/firebase.properties.ejemplo` como
`android/firebase.properties` y llénalo con los datos de la app, que están en la consola de
Firebase, en Configuración del proyecto. Sin ese archivo todo funciona menos el push.

Para Google Play, sube `versionCode` en `app/build.gradle.kts` y corre `android/tienda.sh`:
arma el archivo firmado con la llave de subida de Urcalab (1Password, «Android Keystore -
urcalab»). Se sube en Play Console, en Producción. `assembleRelease` a secas firma con la
llave de pruebas.

Google Play firma la app con llaves propias. Sus huellas y la de subida están en
`servidor/src/index.js`, que las publica en `/.well-known/assetlinks.json` para que la
cámara abra la app directo desde el QR. Si Google cambia la llave, hay que agregar la nueva.

## Tiendas

En `tienda/` están los textos (`textos/`) y las imágenes de las dos fichas, que rehace
`hacer.sh` con una mascota inventada. `appstore.rb <build>` deja lista la ficha del App
Store, sin enviarla a revisión. La de Google Play se llena a mano en Play Console; ahí las
imágenes van declaradas como hechas con IA.

Lo que cada tienda dice sobre los datos sale de la política de privacidad: si cambia lo que
la app recoge, cambian a la vez la política y las dos declaraciones. El enlace de Google
para borrar datos es `/privacidad#borrar`.

## Servidor

    cd servidor
    node --test
    npx wrangler@4 deploy

Publicar necesita `CLOUDFLARE_API_TOKEN` y `CLOUDFLARE_ACCOUNT_ID`. La primera vez hay que crear
el lugar de las fotos, con una llave que pueda editar R2: `npx wrangler@4 r2 bucket create pulga-fotos`.

Las notificaciones usan tres secretos, los mismos de las otras apps de Urcalab
(1Password, DevOps Routines): `APNS_KEY`, `APNS_KEY_ID` y `FCM_SERVICE_ACCOUNT`. Se
ponen con `npx wrangler@4 secret put`. Sin ellos todo funciona menos el push.

## Sitio

    cd sitio
    npm install
    npm run deploy

`deploy` compila y publica junto con el servidor; pide `CLOUDFLARE_API_TOKEN` y
`CLOUDFLARE_ACCOUNT_ID`. La imagen que se ve al compartir sale de `og/og.html` con
`og/hacer.sh`. Las pantallas de `src/img` son de la app, con una mascota inventada.
La meta en Lighthouse es 100 en todo, en teléfono y en escritorio.
