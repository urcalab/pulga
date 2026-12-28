#!/bin/bash
# Arma app/build/outputs/bundle/release/app-release.aab firmado para Google Play.
# La llave sale de 1Password y se borra al terminar. Antes, sube versionCode en app/build.gradle.kts.
set -euo pipefail
cd "$(dirname "$0")"
I="op://Urcalab/Android Keystore - urcalab"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; umask 077
op read --force "$I/urcalab-upload.jks" --out-file "$T/subida.jks" >/dev/null
SUBIDA_CLAVE="$(op read "$I/storePassword")"; SUBIDA_ALIAS="$(op read "$I/keyAlias")"; SUBIDA_CLAVE_ALIAS="$(op read "$I/keyPassword")"
export SUBIDA_JKS="$T/subida.jks" SUBIDA_CLAVE SUBIDA_ALIAS SUBIDA_CLAVE_ALIAS
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
# Sin demonio: así la clave no queda en la memoria de un proceso que sigue vivo.
./gradlew -q --no-daemon --no-configuration-cache bundleRelease
"$JAVA_HOME/bin/keytool" -printcert -jarfile app/build/outputs/bundle/release/app-release.aab | grep -E "SHA256:" | head -1
ls -l app/build/outputs/bundle/release/app-release.aab
