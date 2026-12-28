#!/bin/bash
# Rehace las imágenes de App Store (1320 × 2868) y Google Play (1080 × 1920, banner y ícono). Necesita Chrome, ImageMagick y librsvg.
cd "$(dirname "$0")" || exit 1
mkdir -p appstore play; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
foto() { # hash ancho alto salida
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars --allow-file-access-from-files --user-data-dir="$T/$1" \
    --window-size="$2,$3" --force-device-scale-factor=1 --virtual-time-budget=4000 --screenshot="$T/$1.png" "file://$PWD/imagenes.html#$1" 2>/dev/null
  magick "$T/$1.png" -alpha off -strip PNG24:"$4"
}
for n in 1 2 3 4; do foto $n-i 1320 2868 appstore/$n.png & foto $n-a 1080 1920 play/$n.png & wait; done
foto banner 1024 500 play/banner.png
magick ../sitio/public/icono-512.png -strip PNG32:play/icono.png
