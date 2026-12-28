#!/bin/sh
# Rehace los íconos de iPhone y del sitio desde logo.svg. Necesita librsvg e ImageMagick.
# Los de Android están dibujados aparte, en android/app/src/main/res/drawable/ic_launcher_*.xml.
cd "$(dirname "$0")" || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
sed -e 's|<!--|<rect width="1024" height="1024" fill="#fff"/><g transform="translate(0 29)"><!--|' -e 's|</svg>|</g></svg>|' logo.svg > "$T/icono.svg"
icono() { rsvg-convert -w "$1" "$T/icono.svg" | magick - -alpha off -strip -colors 128 -define png:compression-level=9 "$2"; }
S=../sitio/public
rsvg-convert -w 1024 "$T/icono.svg" | magick - -alpha off -strip PNG24:../iphone/Pulga/Assets.xcassets/AppIcon.appiconset/icon-1024.png
rsvg-convert -w 1024 logo.svg | magick - -trim +repage -resize 510x -strip "../iphone/Comun/Comun.xcassets/Pulga.imageset/pulga@3x.png"
icono 180 $S/apple-touch-icon.png; icono 192 $S/icono-192.png; icono 512 $S/icono-512.png; icono 48 $S/icono-48.png
# En la pestaña del navegador va más grande y sin fondo.
for t in 48 32 16; do rsvg-convert -w 1024 logo.svg | magick - -trim +repage -resize "${t}x${t}" -background none -gravity center -extent "${t}x${t}" "$T/f$t.png"; done
magick "$T/f48.png" "$T/f32.png" "$T/f16.png" $S/favicon.ico
