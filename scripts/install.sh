#!/usr/bin/env bash
# Instala Dicta: binario, plasmoid, servicio de usuario y modelos es + en.
# Uso: ./scripts/install.sh [--no-build] [--no-models]
set -euo pipefail

HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
PLASMOID_ID="org.dicta.plasmoid"
BIN_NAME="dicta"
DO_BUILD=1
DO_MODELS=1
for arg in "$@"; do
    case "$arg" in
        --no-build) DO_BUILD=0 ;;
        --no-models) DO_MODELS=0 ;;
        -h|--help) sed -n '2,4p' "$0" | sed 's/^# \?//'; exit 0 ;;
        *) echo "opción desconocida: $arg" >&2; exit 1 ;;
    esac
done

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }

# ── 1. Compilar ────────────────────────────────────────────────
if [ "$DO_BUILD" = 1 ]; then
    say "Compilando (cargo build --release)…"
    (cd "$HERE" && cargo build --release)
fi
SRC_BIN="$HERE/target/release/$BIN_NAME"
[ -x "$SRC_BIN" ] || { echo "no existe $SRC_BIN (compilá primero)" >&2; exit 1; }

# ── 2. Instalar binario ────────────────────────────────────────
if [ -w /usr/local/bin ]; then
    BIN_PATH="/usr/local/bin/$BIN_NAME"
    say "Instalando binario en $BIN_PATH"
    install -m 755 "$SRC_BIN" "$BIN_PATH"
elif command -v sudo >/dev/null 2>&1; then
    BIN_PATH="/usr/local/bin/$BIN_NAME"
    say "Instalando binario en $BIN_PATH (sudo)"
    sudo install -m 755 "$SRC_BIN" "$BIN_PATH"
else
    mkdir -p "$HOME/.local/bin"
    BIN_PATH="$HOME/.local/bin/$BIN_NAME"
    say "Instalando binario en $BIN_PATH"
    install -m 755 "$SRC_BIN" "$BIN_PATH"
    warn "Asegurate de que $HOME/.local/bin esté en el PATH de tu sesión Plasma."
fi

# ── 3. Plasmoid ────────────────────────────────────────────────
say "Instalando plasmoid $PLASMOID_ID"
if kpackagetool6 --type Plasma/Applet --list 2>/dev/null | grep -q "$PLASMOID_ID"; then
    kpackagetool6 --type Plasma/Applet --upgrade "$HERE/plasmoid/package"
else
    kpackagetool6 --type Plasma/Applet --install "$HERE/plasmoid/package"
fi

# ── 4. Servicio systemd de usuario ─────────────────────────────
say "Instalando servicio dicta.service"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
mkdir -p "$UNIT_DIR"
sed "s|__DICTA_BIN__|$BIN_PATH|g" "$HERE/data/dicta.service" > "$UNIT_DIR/dicta.service"
systemctl --user daemon-reload
systemctl --user enable dicta.service
systemctl --user restart dicta.service

# ── 5. Permisos (uinput / evdev) ───────────────────────────────
RULES_DST="/etc/udev/rules.d/99-dicta-uinput.rules"
if [ -w /etc/udev/rules.d ] || command -v sudo >/dev/null 2>&1; then
    say "Instalando regla udev $RULES_DST"
    SUDO=""; [ -w /etc/udev/rules.d ] || SUDO="sudo"
    $SUDO install -m 644 "$HERE/data/99-dicta-uinput.rules" "$RULES_DST"
    $SUDO udevadm control --reload-rules 2>/dev/null || true
    $SUDO udevadm trigger 2>/dev/null || true
fi
if ! id -nG "$USER" | tr ' ' '\n' | grep -qx input; then
    if command -v sudo >/dev/null 2>&1; then
        say "Agregando a $USER al grupo input (para PTT evdev y /dev/uinput)"
        sudo usermod -aG input "$USER" || true
        warn "Cerrá sesión y volvé a entrar para que el grupo input tome efecto."
    fi
fi

# ── 6. Modelos por defecto: español + inglés ───────────────────
if [ "$DO_MODELS" = 1 ]; then
    MODELS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dicta/models"
    for pair in "es:en-es-it-pt" "en:en-ru-uk"; do
        lang="${pair%%:*}"; pack="${pair##*:}"
        if [ ! -s "$MODELS_DIR/$pack.tzf" ]; then
            say "Descargando modelo de $lang…"
            "$BIN_PATH" download "$lang" || warn "No se pudo descargar el modelo de $lang; podés hacerlo desde Configuraciones."
        fi
    done
fi

say "Listo. Agregá el widget «Dicta» a tu panel (clic derecho en el panel → Añadir componentes gráficos… → Dicta)."
say "Clic derecho en el icono → Configurar Dicta… para idioma, tecla, micrófono y modo de escritura."
