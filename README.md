# Dicta

**Dictado por voz local, simple y bonito para KDE Plasma 6 (Wayland).**
Apretás una tecla, hablás y el texto aparece donde tengas el cursor. Sin GPU, sin nube y sin configurar nada.

<p align="center">
  <img src="docs/img/hud.png" alt="Cápsula de Dicta mientras escucha" width="560">
</p>

## Instalación rápida

Descargá el `.deb` desde [Releases](https://github.com/SupraLINUX/SupraApps-Dicta/releases) e instalalo:

```bash
sudo apt install ./dicta_0.1.4_amd64.deb
```

- **Ya incluye los modelos de español e inglés** (y de yapa italiano, portugués, ruso y ucraniano). No hay que descargar nada para empezar.
- **No hace falta reiniciar ni cerrar sesión.**
- Agregá el widget al panel: clic derecho en el panel → *Añadir componentes gráficos…* → **Dicta** (opcional: el atajo F9 ya funciona igual).
- Más idiomas y ajustes: clic derecho en el icono → **Configurar Dicta…**.

## Cómo se usa

- **Clic izquierdo** en el icono: dictar / detener.
- **F9**: mantenela apretada mientras hablás y soltala para transcribir. La tecla y el modo (mantener / alternar) se cambian en Configuraciones.
- **Clic derecho**: Configurar Dicta…, **Liberar modelo de la memoria** (lo saca de la RAM; un clic en el icono lo vuelve a cargar) y el menú del panel.
- **Temas del icono**: **Aura** (por defecto: círculo con micrófono y halo que aparece con la voz), **Barras** y **Onda**.

<p align="center">
  <img src="docs/img/icon-themes.png" alt="Temas del icono: Aura, Barras y Onda" width="380">
</p>

- **Cápsula opcional** (Configuraciones → *Cápsula en pantalla*): muestra el texto en vivo, toma del tema de Plasma el color, la transparencia, la sombra y el desenfoque, esquiva los paneles de cualquier borde y se ubica donde elijas (esquinas, bordes o centro).

<p align="center">
  <img src="docs/img/hud.png" alt="Cápsula de Dicta mientras escucha" width="560">
</p>

- **Idiomas**: en Configuraciones cambiás entre los packs instalados, descargás otros con barra de progreso y borrás los que no uses.
- **Modelo en memoria**: *Siempre listo* (carga al arrancar, ~55 MiB en reposo) o *Al dictar* (carga al dictar y libera al terminar).
- **Escritura**: en el cursor con teclado virtual `uinput` (respeta el layout de KDE y los acentos) o pegando desde el portapapeles al terminar.

## Datos técnicos

- **Core**: Rust (`src/`). Motor ASR con [tinyasr](https://github.com/dkaraush/tinyasr) vendorizado en `vendor/tinyasr/` (Apache-2.0, modelos INT4 Zipformer + Silero VAD), captura con `pw-record`, teclado virtual `uinput` + `xkbcommon`.
- **Frontend**: plasmoid QML de KDE Plasma 6 (`plasmoid/package/`): icono del panel, cápsula HUD y página de Configuraciones.
- **Modelos**: packs TinyASR en `~/.local/share/dicta/models/` (usuario) o `/usr/share/dicta/models/` (sistema; los `en-es-it-pt` + `en-ru-uk` + VAD vienen en el `.deb`). El catálogo y las URLs están en `src/catalog.rs`.
- **Configuración y estado**: `~/.config/dicta/config.json`; estado en vivo en `/dev/shm/dicta-state.json`; socket de control en `$XDG_RUNTIME_DIR/dicta.sock`.
- **Servicios**: `dicta.service` (systemd de usuario, en `/usr/lib/systemd/user/`), regla udev `/usr/lib/udev/rules.d/99-dicta-uinput.rules`. El `postinst` agrega el usuario al grupo `input`; si la sesión aún no lo tiene, el daemon se re-ejecuta solo con `sg input`.
- **CLI**:
  ```bash
  dicta daemon|toggle|start|stop|cancel|unload|state
  dicta transcribe archivo.wav [--lang es]
  dicta download <idioma>   dicta remove <idioma>   dicta models [--json]
  dicta config get|set|show|shell|path
  dicta sources   dicta panel-edges   dicta type "texto"
  ```
- **Requisitos**: KDE Plasma 6 + Wayland (probado en SupraLINUX Aurora / Plasma 6.6), PipeWire (`pipewire-bin`), `pulseaudio-utils` (`pactl`), `qdbus-qt6`, `curl`, `libxkbcommon0`. AVX2 recomendado en CPU.
- **Compilar**: `cargo build --release`; pruebas: `cargo test`.
- **Paquete `.deb`**: `./scripts/build-deb.sh` genera `dist/dicta_<versión>_amd64.deb` (incluye modelos; ver `packaging/deb/` y `scripts/build-deb.sh`). `scripts/install.sh` es la instalación de desarrollo en el home del usuario.
- **Estructura**:
  ```
  src/            core Rust (ASR, modelos, audio, PTT, teclado virtual, daemon)
  plasmoid/       widget KDE Plasma 6 (icono, HUD, configuraciones)
  packaging/deb/  control, postinst y postrm del .deb
  scripts/        build-deb.sh, install.sh, uninstall.sh
  data/           unidad systemd y regla udev
  vendor/tinyasr/ motor TinyASR (Apache-2.0)
  docs/img/       capturas del README
  ```

## Licencia

Dicta se distribuye bajo la **Apache License 2.0** (ver [LICENSE](LICENSE) y [NOTICE](NOTICE)).
Créditos: [tinyasr](https://github.com/dkaraush/tinyasr) por dkaraush (Apache-2.0), modelos [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) de TelegramMessenger (Apache-2.0) y [Silero VAD](https://github.com/snakers4/silero-vad) (MIT).
