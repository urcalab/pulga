#!/bin/sh
# Rehace public/compartir.jpg (1200 × 630) desde og.html. Necesita Chrome e ImageMagick.
cd "$(dirname "$0")" || exit 1
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars --allow-file-access-from-files \
  --user-data-dir="$(mktemp -d)" --window-size=1200,630 --force-device-scale-factor=2 --virtual-time-budget=3000 \
  --screenshot=/tmp/pulga-og.png "file://$PWD/og.html" 2>/dev/null
magick /tmp/pulga-og.png -resize 1200x630 -strip -quality 88 ../public/compartir.jpg && rm /tmp/pulga-og.png
