//! Escritura de texto en la app enfocada mediante un teclado virtual `uinput`,
//! traduciendo caracteres a teclas con el layout activo vía `xkbcommon`
//! (incluye composición de acentos con teclas muertas).

use evdev::uinput::VirtualDevice;
use evdev::{AttributeSet, EventType, InputEvent, KeyCode};
use std::ffi::OsStr;
use std::fs;
use std::io;
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;
use xkbcommon::xkb::{self, compose, Keysym, Keycode};

const EVDEV_OFFSET: u32 = 8;

const KEY_ENTER: u16 = 28;
const KEY_TAB: u16 = 15;
const KEY_LEFTCTRL: u16 = 29;
const KEY_LEFTSHIFT: u16 = 42;
const KEY_S: u16 = 31;
const KEY_V: u16 = 47;

pub struct Typer {
    dev: VirtualDevice,
    keymap: xkb::Keymap,
    compose: Option<compose::Table>,
    altgr: Option<u16>,
    delay: Duration,
}

// El keymap y la tabla de compose de xkbcommon son punteros crudos que se usan
// solo en lectura después de crearlos. Typer se comparte entre el daemon y el
// hilo de dictado siempre protegido por un Mutex (un solo acceso a la vez).
unsafe impl Send for Typer {}

struct KeymapLayout {
    layout: String,
    variant: String,
    options: Option<String>,
}

fn detect_layout() -> KeymapLayout {
    let mut layout = std::env::var("XKB_DEFAULT_LAYOUT").unwrap_or_else(|_| "us".into());
    let mut variant = std::env::var("XKB_DEFAULT_VARIANT").unwrap_or_default();
    let mut options = std::env::var("XKB_DEFAULT_OPTIONS").ok().filter(|s| !s.is_empty());
    let conf = crate::config::home().join(".config/kxkbrc");
    if let Ok(txt) = fs::read_to_string(&conf) {
        let mut in_layout = false;
        for line in txt.lines() {
            let l = line.trim();
            if l.starts_with('[') {
                in_layout = l.eq_ignore_ascii_case("[Layout]");
                continue;
            }
            if !in_layout {
                continue;
            }
            if let Some(v) = l.strip_prefix("LayoutList=") {
                if let Some(first) = v.split(',').next().map(str::trim).filter(|s| !s.is_empty()) {
                    layout = first.to_string();
                }
            } else if let Some(v) = l.strip_prefix("VariantList=") {
                variant = v.split(',').next().unwrap_or("").trim().to_string();
            } else if let Some(v) = l.strip_prefix("Options=") {
                let v = v.trim();
                options = if v.is_empty() { None } else { Some(v.to_string()) };
            }
        }
    }
    KeymapLayout { layout, variant, options }
}

fn detect_locale() -> String {
    for var in ["LC_ALL", "LC_CTYPE", "LC_MESSAGES", "LANG"] {
        if let Ok(v) = std::env::var(var) {
            if !v.is_empty() && v != "C" && v != "POSIX" {
                return v;
            }
        }
    }
    "C.UTF-8".into()
}

impl Typer {
    pub fn new() -> Result<Typer, String> {
        let ctx = xkb::Context::new(xkb::CONTEXT_NO_FLAGS);
        let l = detect_layout();
        let keymap = xkb::Keymap::new_from_names(
            &ctx,
            "",
            "",
            &l.layout,
            &l.variant,
            l.options.clone(),
            0,
        )
        .or_else(|| {
            xkb::Keymap::new_from_names(&ctx, "", "", "us", "", None, 0)
        })
        .ok_or_else(|| "no se pudo cargar el mapa de teclado (xkbcommon)".to_string())?;

        let compose = {
            let loc = detect_locale();
            compose::Table::new_from_locale(&ctx, OsStr::new(&loc), compose::COMPILE_NO_FLAGS)
                .or_else(|_| compose::Table::new_from_locale(&ctx, OsStr::new("C.UTF-8"), 0))
                .ok()
        };

        let mut keys = AttributeSet::<KeyCode>::new();
        for code in 1u16..=248 {
            keys.insert(KeyCode::new(code));
        }
        let dev = VirtualDevice::builder()
            .map_err(|e| format!("uinput no disponible: {e}"))?
            .name("Dicta Virtual Keyboard")
            .with_keys(&keys)
            .map_err(|e| format!("uinput: {e}"))?
            .build()
            .map_err(|e| format!("no se pudo crear el teclado virtual: {e}"))?;

        let mut t = Typer { dev, keymap, compose, altgr: None, delay: Duration::from_millis(4) };
        let altgr_sym = xkb::keysym_from_name("ISO_Level3_Shift", xkb::KEYSYM_NO_FLAGS);
        if let Some((kc, _)) = t.find_direct(altgr_sym) {
            t.altgr = Some((kc - EVDEV_OFFSET) as u16);
        }
        // KWin/libinput tardan en enumerar el dispositivo uinput recién creado;
        // sin esta espera se pierden las primeras teclas.
        thread::sleep(Duration::from_millis(350));
        Ok(t)
    }

    fn find_direct(&self, sym: Keysym) -> Option<(u32, u32)> {
        let min = self.keymap.min_keycode().raw();
        let max = self.keymap.max_keycode().raw();
        for kc in min..=max {
            let code = Keycode::new(kc);
            let levels = self.keymap.num_levels_for_key(code, 0).min(4);
            for level in 0..levels {
                let syms = self.keymap.key_get_syms_by_level(code, 0, level);
                if syms.contains(&sym) {
                    return Some((kc, level));
                }
            }
        }
        None
    }

    fn emit(&mut self, code: u16, value: i32) -> io::Result<()> {
        self.dev.emit(&[
            InputEvent::new(EventType::KEY.0, code, value),
            InputEvent::new(EventType::SYNCHRONIZATION.0, evdev::SynchronizationCode::SYN_REPORT.0, 0),
        ])
    }

    fn press_mods(&mut self, level: u32, down: bool) -> io::Result<()> {
        let val = if down { 1 } else { 0 };
        if level & 1 != 0 {
            self.emit(KEY_LEFTSHIFT, val)?;
        }
        if level & 2 != 0 {
            if let Some(altgr) = self.altgr {
                self.emit(altgr, val)?;
            }
        }
        Ok(())
    }

    fn tap_combo(&mut self, evdev: u16, level: u32) -> io::Result<()> {
        self.press_mods(level, true)?;
        self.emit(evdev, 1)?;
        self.emit(evdev, 0)?;
        self.press_mods(level, false)?;
        Ok(())
    }

    fn tap_code(&mut self, evdev: u16) -> io::Result<()> {
        self.emit(evdev, 1)?;
        self.emit(evdev, 0)?;
        Ok(())
    }

    /// Intenta escribir un carácter con una tecla muerta + letra base.
    fn type_composed(&mut self, ch: char) -> bool {
        let Some((base, dead_name)) = accent_parts(ch) else { return false };
        let dead_sym = xkb::keysym_from_name(dead_name, xkb::KEYSYM_NO_FLAGS);
        let base_sym = xkb::utf32_to_keysym(base as u32);
        let Some((dead_kc, dead_level)) = self.find_direct(dead_sym) else { return false };
        let Some((base_kc, base_level)) = self.find_direct(base_sym) else { return false };
        if let Some(table) = &self.compose {
            let mut st = compose::State::new(table, compose::STATE_NO_FLAGS);
            st.feed(dead_sym);
            st.feed(base_sym);
            if st.status() == compose::Status::Composed {
                if let Some(text) = st.utf8() {
                    let first = text.chars().next();
                    if first != Some(ch) {
                        return false;
                    }
                } else {
                    return false;
                }
            } else {
                return false;
            }
        }
        let _ = self.tap_combo((dead_kc - EVDEV_OFFSET) as u16, dead_level);
        let _ = self.tap_combo((base_kc - EVDEV_OFFSET) as u16, base_level);
        true
    }

    fn type_char(&mut self, ch: char) -> Result<(), String> {
        let sym = xkb::utf32_to_keysym(ch as u32);
        if let Some((kc, level)) = self.find_direct(sym) {
            return self
                .tap_combo((kc - EVDEV_OFFSET) as u16, level)
                .map_err(|e| format!("uinput: {e}"));
        }
        if self.type_composed(ch) {
            return Ok(());
        }
        // Signos tipográficos que el layout no tiene: equivalente ASCII.
        if let Some(fallback) = punctuation_fallback(ch) {
            for c in fallback.chars() {
                self.type_char(c)?;
            }
            return Ok(());
        }
        Err(format!("el layout no puede escribir {ch:?}"))
    }

    /// Escribe texto carácter por carácter. Los caracteres que el layout no
    /// puede producir se saltean (devuelve la lista).
    pub fn type_text(&mut self, text: &str) -> Result<Vec<char>, String> {
        let mut skipped = Vec::new();
        for ch in text.chars() {
            let r = match ch {
                '\n' => self.tap_code(KEY_ENTER).map_err(|e| format!("uinput: {e}")),
                '\t' => self.tap_code(KEY_TAB).map_err(|e| format!("uinput: {e}")),
                '\r' => Ok(()),
                _ => self.type_char(ch),
            };
            match r {
                Ok(()) => {}
                Err(e) => {
                    eprintln!("[dicta] {e} (se saltea)");
                    skipped.push(ch);
                }
            }
            thread::sleep(self.delay);
        }
        Ok(skipped)
    }

    /// Aprieta modificadores + tecla y los suelta (p. ej. Ctrl+V).
    pub fn send_combo(&mut self, mods: &[u16], key: u16) -> Result<(), String> {
        for m in mods {
            self.emit(*m, 1).map_err(|e| format!("uinput: {e}"))?;
        }
        self.emit(key, 1).map_err(|e| format!("uinput: {e}"))?;
        self.emit(key, 0).map_err(|e| format!("uinput: {e}"))?;
        for m in mods.iter().rev() {
            self.emit(*m, 0).map_err(|e| format!("uinput: {e}"))?;
        }
        Ok(())
    }

    pub fn send_ctrl_v(&mut self) -> Result<(), String> {
        thread::sleep(Duration::from_millis(80));
        self.send_combo(&[KEY_LEFTCTRL], KEY_V)
    }

    pub fn send_ctrl_s(&mut self) -> Result<(), String> {
        self.send_combo(&[KEY_LEFTCTRL], KEY_S)
    }
}

/// Pega texto usando el portapapeles de KDE (Klipper) + Ctrl+V.
pub fn paste_text(text: &str) -> Result<(), String> {
    let mut ok = false;
    if Command::new("qdbus6")
        .args([
            "org.kde.klipper",
            "/klipper",
            "org.kde.klipper.klipper.setClipboardContents",
        ])
        .arg(text)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
    {
        ok = true;
    }
    if !ok {
        ok = Command::new("wl-copy")
            .arg(text)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
    }
    if !ok {
        return Err("no se pudo copiar al portapapeles (probá qdbus6/Klipper o wl-copy)".into());
    }
    let mut typer = Typer::new()?;
    typer.send_ctrl_v()
}

/// Equivalente ASCII para signos tipográficos que el layout no puede escribir.
fn punctuation_fallback(ch: char) -> Option<&'static str> {
    Some(match ch {
        '—' | '–' => "-",
        '…' => "...",
        '“' | '”' | '«' | '»' => "\"",
        '‘' | '’' => "'",
        '\u{00a0}' => " ",
        _ => return None,
    })
}

/// (letra base, tecla muerta) para acentos comunes.
fn accent_parts(ch: char) -> Option<(char, &'static str)> {
    let r = match ch {
        'á' => ('a', "dead_acute"),
        'é' => ('e', "dead_acute"),
        'í' => ('i', "dead_acute"),
        'ó' => ('o', "dead_acute"),
        'ú' => ('u', "dead_acute"),
        'Á' => ('A', "dead_acute"),
        'É' => ('E', "dead_acute"),
        'Í' => ('I', "dead_acute"),
        'Ó' => ('O', "dead_acute"),
        'Ú' => ('U', "dead_acute"),
        'ü' => ('u', "dead_diaeresis"),
        'Ü' => ('U', "dead_diaeresis"),
        'ñ' => ('n', "dead_tilde"),
        'Ñ' => ('N', "dead_tilde"),
        'ã' => ('a', "dead_tilde"),
        'õ' => ('o', "dead_tilde"),
        'à' => ('a', "dead_grave"),
        'è' => ('e', "dead_grave"),
        'ì' => ('i', "dead_grave"),
        'ò' => ('o', "dead_grave"),
        'ù' => ('u', "dead_grave"),
        'â' => ('a', "dead_circumflex"),
        'ê' => ('e', "dead_circumflex"),
        'î' => ('i', "dead_circumflex"),
        'ô' => ('o', "dead_circumflex"),
        'û' => ('u', "dead_circumflex"),
        'ç' => ('c', "dead_cedilla"),
        'Ç' => ('C', "dead_cedilla"),
        'ä' => ('a', "dead_diaeresis"),
        'ö' => ('o', "dead_diaeresis"),
        'ë' => ('e', "dead_diaeresis"),
        'ï' => ('i', "dead_diaeresis"),
        'Ä' => ('A', "dead_diaeresis"),
        'Ö' => ('O', "dead_diaeresis"),
        'Ë' => ('E', "dead_diaeresis"),
        'Ï' => ('I', "dead_diaeresis"),
        _ => return None,
    };
    Some(r)
}
