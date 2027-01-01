#!/usr/bin/env bash
# Desinstala Dicta (binario, plasmoid y servicio). No borra config ni modelos.
set -euo pipefail

PLASMOID_ID="org.dicta.plasmoid"
say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

say "Deteniendo y quitando servicio dicta.service"
systemctl --user disable --now dicta.service 2>/dev/null || true
rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/dicta.service"
systemctl --user daemon-reload 2>/dev/null || true

say "Quitando plasmoid $PLASMOID_ID"
kpackagetool6 --type Plasma/Applet --remove "$PLASMOID_ID" 2>/dev/null || true

for BIN in /usr/local/bin/dicta "$HOME/.local/bin/dicta"; do
    if [ -e "$BIN" ]; then
        say "Quitando $BIN"
        if [ -w "$(dirname "$BIN")" ]; then rm -f "$BIN"; else sudo rm -f "$BIN" 2>/dev/null || true; fi
    fi
done

say "Listo. Se conservan ~/.config/dicta y ~/.local/share/dicta (borralos a mano si querés)."
