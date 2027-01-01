#!/usr/bin/env bash
# Construye el paquete .deb de Dicta en dist/
#   Uso: ./scripts/build-deb.sh [--no-build]
set -euo pipefail

HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
VERSION="${VERSION:-$(grep -m1 '^version' "$HERE/Cargo.toml" | sed -E 's/.*"([^"]+)".*/\1/')}"
ARCH="${ARCH:-$(dpkg --print-architecture)}"
DIST="$HERE/dist"
BUILD="$HERE/target/deb-stage"
ROOT="$BUILD/dicta_${VERSION}_${ARCH}"
DO_BUILD=1
[ "${1:-}" = "--no-build" ] && DO_BUILD=0

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

cd "$HERE"
if [ "$DO_BUILD" = 1 ]; then
    say "Compilando (cargo build --release)…"
    cargo build --release
fi

say "Armando árbol del paquete ($VERSION, $ARCH)…"
rm -rf "$ROOT"
PLASMOID_DIR="$ROOT/usr/share/plasma/plasmoids/org.dicta.plasmoid"
mkdir -p "$ROOT/DEBIAN" \
         "$ROOT/usr/bin" \
         "$ROOT/usr/lib/systemd/user" \
         "$ROOT/usr/lib/udev/rules.d" \
         "$PLASMOID_DIR" \
         "$ROOT/usr/share/doc/dicta"

install -m 755 target/release/dicta "$ROOT/usr/bin/dicta"
cp -a plasmoid/package/. "$PLASMOID_DIR/"
sed "s|__DICTA_BIN__|/usr/bin/dicta|g" data/dicta.service > "$ROOT/usr/lib/systemd/user/dicta.service"
chmod 644 "$ROOT/usr/lib/systemd/user/dicta.service"
install -m 644 data/99-dicta-uinput.rules "$ROOT/usr/lib/udev/rules.d/99-dicta-uinput.rules"

# Modelos de fábrica: español (en-es-it-pt) + inglés (en-ru-uk) + Silero VAD
# Se buscan en MODELS_DIR, en los modelos del usuario y en los del sistema
# (paquete ya instalado); si faltan, se descargan.
USER_MODELS="$HOME/.local/share/dicta/models"
MODELS_SRC="${MODELS_DIR:-$USER_MODELS}"
mkdir -p "$ROOT/usr/share/dicta/models"
for f in en-es-it-pt.tzf en-ru-uk.tzf silero_vad.onnx; do
    src=""
    for d in "$MODELS_SRC" "$USER_MODELS" /usr/share/dicta/models; do
        if [ -s "$d/$f" ]; then
            src="$d/$f"
            break
        fi
    done
    if [ -z "$src" ]; then
        case "$f" in
            en-ru-uk.tzf) lang=en ;;
            *) lang=es ;;
        esac
        say "Descargando modelo faltante: $f…"
        "$HERE/target/release/dicta" download "$lang" || { echo "No se pudo obtener $f" >&2; exit 1; }
        src="$USER_MODELS/$f"
    fi
    install -m 644 "$src" "$ROOT/usr/share/dicta/models/$f"
done
install -m 644 LICENSE "$ROOT/usr/share/doc/dicta/LICENSE"
install -m 644 LICENSE "$ROOT/usr/share/doc/dicta/copyright"
install -m 644 NOTICE "$ROOT/usr/share/doc/dicta/NOTICE"
install -m 644 README.md "$ROOT/usr/share/doc/dicta/README.md"

SIZE="$(du -sk "$ROOT/usr" | cut -f1)"
sed -e "s/@VERSION@/$VERSION/g" -e "s/@ARCH@/$ARCH/g" -e "s/@SIZE@/$SIZE/g" \
    packaging/deb/control.in > "$ROOT/DEBIAN/control"
install -m 755 packaging/deb/postinst "$ROOT/DEBIAN/postinst"
install -m 755 packaging/deb/postrm "$ROOT/DEBIAN/postrm"

mkdir -p "$DIST"
DEB="$DIST/dicta_${VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$ROOT" "$DEB" >/dev/null
say "Paquete generado: $DEB"
dpkg-deb --info "$DEB" | sed -n '1,22p'
