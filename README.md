# Dicta

Dictado por voz local, simple y bonito para **KDE Plasma 6 + Wayland**, hecho con
[TinyASR](https://huggingface.co/TelegramMessenger/TinyASR): apretás una tecla, hablás y
el texto aparece donde tenés el cursor.

Es la versión mínima y "estilo macOS" de la idea de
[dictee](https://github.com/rcspam/dictee): sin pipeline de post-proceso, sin traducción,
sin reuniones, sin diarización, sin 7 servicios. Un solo binario Rust + un plasmoid QML.

## Qué hace (v0.1 — esqueleto funcional)

- **Push-to-talk global** por evdev (mantener o toggle; por defecto `F9`).
- **Cápsula HUD flotante opcional** (desactivada por defecto; se activa en Configuraciones o
  con `dicta config set hud true`) con el mismo tema que el icono y texto en vivo. Usa el
  fondo del tema de Plasma (color, transparencia, sombra y desenfoque si el tema lo tiene),
  esquiva los paneles de cualquier borde y se ubica donde elijas (esquinas, bordes o centro;
  por defecto abajo a la derecha).
- **Temas del icono del panel** (Configuraciones → Tema del icono): **Aura** (por defecto:
  círculo del tamaño de los iconos de Plasma con micrófono y halo difuminado que nace, respira
  y crece con la voz), **Barras** (7 barras) y **Onda** (línea de onda continua). Todos:
  inactivo en gris claro del tema, activo más oscuro y animado con el nivel real del micrófono.
- **Escritura en vivo** en la app enfocada con un teclado virtual `uinput`
  (las palabras confirmadas se escriben; la frase abierta se ve en la cápsula).
  Usa el layout activo de KDE (`kxkbrc`) vía `xkbcommon` + compose para acentos;
  modo alternativo: pegar desde portapapeles (Klipper) + Ctrl+V.
- **Modelo TinyASR** (INT4 Zipformer, ~30 MiB por pack): español + inglés instalados
  de entrada (`en-es-it-pt` + `en-ru-uk`), con VAD Silero.
- **Idioma**: la primera vez se elige según el idioma de Plasma; después manda el usuario.
- **Idiomas**: cambiar entre los packs instalados, descargar otros con progreso y
  borrar cualquiera.
- **Carga del modelo**: "Siempre listo" (en RAM, ~55–120 MiB) o "Al dictar".
- **Ajustes** desde clic derecho en el icono → Configurar Dicta…

### Estado del esqueleto y próximos pasos

Verificado en esta máquina (KDE Plasma 6.6 Wayland, SupraLINUX):

- `cargo build --release` y tests OK.
- Descarga real de packs desde Hugging Face con barra de progreso y descompresión.
- `dicta transcribe` con TinyASR (español e inglés, ~0.3 s por frase).
- Daemon con modelo "siempre listo" / "al dictar", socket de control, estado en
  `/dev/shm/dicta-state.json`, `dicta toggle`, servicio systemd de usuario.
- Plasmoid instalado con `kpackagetool6`; QML validado con `qmllint`.
- Escritura con `uinput` probada de punta a punta en Kate (tildes, ñ, ü,
  mayúsculas, ¿¡, «» “” …) con Ctrl+S y verificación del archivo guardado.
  Incluye espera de 350 ms tras crear el dispositivo uinput (si no, KWin
  pierde las primeras teclas) y equivalente ASCII para signos que el layout
  no tiene (— → -, … → ...).

Pendiente para la próxima iteración:

- Grab + re-emisión por uinput en el PTT evdev (hoy escucha sin grab: la tecla
  también llega a la app enfocada) y captura de tecla desde Configuraciones.
- Ver en vivo la cápsula HUD y el popup dentro de plasmashell (falta pulido visual).
- Hotplug de teclados, cancelar descarga, traducción de la UI del plasmoid.

## Instalación desde el .deb

Descargá `dicta_0.1.2_amd64.deb` desde [Releases](https://github.com/SupraLINUX/Dicta/releases) e instalalo con:

```bash
sudo apt install ./dicta_0.1.2_amd64.deb
```

El `postinst` agrega tu usuario al grupo `input` (cerrá sesión y volvé a entrar para el PTT por tecla),
instala la regla udev, el plasmoid y el servicio de usuario `dicta.service`.
Incluye los modelos de fábrica de español e inglés + Silero VAD (en `/usr/share/dicta/models/`); los demás idiomas (~30 MiB por pack) se descargan desde Configuraciones del widget o con `dicta download <idioma>`.

## Construir

```bash
cargo build --release
# binario: target/release/dicta
```

## Uso rápido (CLI)

```bash
dicta config show                 # ver configuración
dicta config set language es      # idioma
dicta models                      # packs disponibles / instalados
dicta download es                 # descarga el pack del idioma (+ VAD) con progreso
dicta transcribe archivo.wav      # transcribir un WAV (16 kHz o se remuestrea)
dicta daemon                      # servicio residente (PTT + socket)
dicta toggle                      # disparar/parar dictado vía socket
dicta unload                      # liberar el modelo de la RAM (clic en el icono lo recarga)
dicta state                       # estado actual de la cápsula/daemon
dicta sources                     # micrófonos disponibles (JSON)
dicta type "texto" [--ctrl-s]     # (diagnóstico) escribe texto en la ventana enfocada
```

## Instalar

```bash
./scripts/install.sh
```

Instala el binario en `~/.local/bin/dicta` (o `/usr/local/bin` si se corre con sudo),
el plasmoid con `kpackagetool6`, el servicio de usuario `dicta.service`, una regla udev
para `/dev/uinput` y descarga los packs de español e inglés.

## Estructura

- `src/` — core Rust: configuración, catálogo/descarga de modelos, ASR TinyASR,
  captura con `pw-record`, teclado virtual `uinput` + `xkbcommon`, PTT `evdev`,
  daemon/socket/estado.
- `vendor/tinyasr/` — copia del crate `tinyasr` de [dkaraush/tinyasr](https://github.com/dkaraush/tinyasr)
  (Apache-2.0, sin los modelos) como dependencia local.
- `plasmoid/package/` — plasmoid KDE Plasma 6: icono en panel, cápsula HUD y
  página de configuración.
- `data/` — unidad systemd de usuario y regla udev.
- `scripts/` — instalación/desinstalación.

## Créditos

- [tinyasr](https://github.com/dkaraush/tinyasr) por dkaraush — Apache-2.0.
- Modelos TinyASR de [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) — Apache-2.0.
- Silero VAD — MIT.

## Licencia

Dicta se distribuye bajo la **Apache License 2.0** (ver [LICENSE](LICENSE) y [NOTICE](NOTICE)).
El código de `tinyasr` incluido en `vendor/tinyasr/` es Apache-2.0; los modelos TinyASR son Apache-2.0 y Silero VAD es MIT.
