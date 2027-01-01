//! Configuración de Dicta: `~/.config/dicta/config.json`.

use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;

#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum PttMode {
    Hold,
    Toggle,
}

#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum OutputMode {
    Type,
    Paste,
}

#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum ModelLoad {
    Always,
    Ondemand,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(default)]
pub struct Config {
    /// Idioma base de reconocimiento: "es", "en", "it", …
    pub language: String,
    /// Keycode evdev de la tecla de dictado (67 = F9).
    pub ptt_key: u16,
    pub ptt_mode: PttMode,
    pub output_mode: OutputMode,
    /// Nombre de la fuente de PipeWire; vacío = predeterminada.
    pub mic: String,
    /// Mostrar la cápsula flotante (HUD) al dictar. Desactivada por defecto.
    pub hud: bool,
    /// Posición de la cápsula HUD: esquinas, bordes o centro.
    /// Valores: top-left, top, top-right, left, center, right, bottom-left, bottom, bottom-right
    pub hud_anchor: String,
    /// Tema del icono del panel: bars | wave | aura
    pub icon_theme: String,
    pub model_load: ModelLoad,
    /// Hilos para tinyasr; 0 = automático.
    pub threads: u32,
    /// Beam de la pasada de contexto completo; 0 = por defecto (4).
    pub beam: u32,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            language: "es".into(),
            ptt_key: 67,
            ptt_mode: PttMode::Hold,
            output_mode: OutputMode::Type,
            mic: String::new(),
            hud: false,
            hud_anchor: "bottom-right".into(),
            icon_theme: "aura".into(),
            model_load: ModelLoad::Always,
            threads: 0,
            beam: 0,
        }
    }
}

pub fn config_dir() -> PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| home().join(".config"));
    base.join("dicta")
}

pub fn config_path() -> PathBuf {
    config_dir().join("config.json")
}

pub fn home() -> PathBuf {
    std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/tmp"))
}

pub fn data_dir() -> PathBuf {
    let base = std::env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| home().join(".local/share"));
    base.join("dicta")
}

pub fn models_dir() -> PathBuf {
    data_dir().join("models")
}

pub fn runtime_dir() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .filter(|p| p.is_dir())
        .unwrap_or_else(|| PathBuf::from(format!("/tmp/dicta-{}", uid())))
}

pub fn uid() -> u32 {
    unsafe { libc::getuid() }
}

pub fn sock_path() -> PathBuf {
    runtime_dir().join("dicta.sock")
}

/// Estado en vivo para el plasmoid y la cápsula (tmpfs, legible por QML).
pub fn state_file() -> PathBuf {
    PathBuf::from("/dev/shm/dicta-state.json")
}

/// Progreso de descarga para la página de configuración.
pub fn download_file() -> PathBuf {
    PathBuf::from("/dev/shm/dicta-download.json")
}

impl Config {
    /// Carga la configuración. Si no existe, la crea eligiendo el idioma
    /// según el idioma del sistema (solo esta primera vez).
    pub fn load_or_init() -> Result<Config, String> {
        let path = config_path();
        if path.exists() {
            let txt = fs::read_to_string(&path).map_err(|e| format!("no se pudo leer {}: {e}", path.display()))?;
            let cfg: Config = serde_json::from_str(&txt).map_err(|e| format!("configuración inválida: {e}"))?;
            return Ok(cfg);
        }
        let mut cfg = Config::default();
        cfg.language = detect_system_language();
        cfg.save()?;
        Ok(cfg)
    }

    pub fn save(&self) -> Result<(), String> {
        let path = config_path();
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(|e| format!("no se pudo crear {}: {e}", parent.display()))?;
        }
        let txt = serde_json::to_string_pretty(self).map_err(|e| e.to_string())?;
        let tmp = path.with_extension("json.tmp");
        fs::write(&tmp, txt + "\n").map_err(|e| format!("no se pudo escribir {}: {e}", tmp.display()))?;
        fs::rename(&tmp, &path).map_err(|e| format!("no se pudo guardar {}: {e}", path.display()))?;
        Ok(())
    }

    pub fn get(&self, key: &str) -> Result<String, String> {
        Ok(match key {
            "language" => self.language.clone(),
            "ptt_key" => self.ptt_key.to_string(),
            "ptt_mode" => serde_json::to_string(&self.ptt_mode).unwrap_or_default().trim_matches('"').to_string(),
            "output_mode" => serde_json::to_string(&self.output_mode).unwrap_or_default().trim_matches('"').to_string(),
            "mic" => self.mic.clone(),
            "hud" => self.hud.to_string(),
            "hud_anchor" => self.hud_anchor.clone(),
            "icon_theme" => self.icon_theme.clone(),
            "model_load" => serde_json::to_string(&self.model_load).unwrap_or_default().trim_matches('"').to_string(),
            "threads" => self.threads.to_string(),
            "beam" => self.beam.to_string(),
            _ => return Err(format!("clave desconocida: {key}")),
        })
    }

    pub fn set(&mut self, key: &str, value: &str) -> Result<(), String> {
        let v = value.trim();
        match key {
            "language" => {
                let norm = crate::catalog::normalize_lang(v);
                if crate::catalog::pack_for_language(&norm).is_none() {
                    return Err(format!("idioma desconocido: {v}"));
                }
                self.language = norm;
            }
            "ptt_key" => self.ptt_key = v.parse().map_err(|_| format!("tecla inválida: {v}"))?,
            "ptt_mode" => {
                self.ptt_mode = match v.to_ascii_lowercase().as_str() {
                    "hold" | "mantener" => PttMode::Hold,
                    "toggle" => PttMode::Toggle,
                    _ => return Err(format!("modo inválido (hold|toggle): {v}")),
                }
            }
            "output_mode" => {
                self.output_mode = match v.to_ascii_lowercase().as_str() {
                    "type" | "escribir" => OutputMode::Type,
                    "paste" | "pegar" => OutputMode::Paste,
                    _ => return Err(format!("modo de salida inválido (type|paste): {v}")),
                }
            }
            "mic" => self.mic = v.to_string(),
            "hud" => {
                self.hud = match v.to_ascii_lowercase().as_str() {
                    "true" | "1" | "on" | "yes" | "si" | "sí" => true,
                    "false" | "0" | "off" | "no" => false,
                    _ => return Err(format!("valor booleano inválido (true|false): {v}")),
                }
            }
            "hud_anchor" => {
                let a = v.to_ascii_lowercase();
                const VALID: [&str; 9] = [
                    "top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom", "bottom-right",
                ];
                if !VALID.contains(&a.as_str()) {
                    return Err(format!("posición inválida ({}): {v}", VALID.join("|")));
                }
                self.hud_anchor = a;
            }
            "icon_theme" => {
                let t = v.to_ascii_lowercase();
                if !["bars", "wave", "aura"].contains(&t.as_str()) {
                    return Err(format!("tema de icono inválido (bars|wave|aura): {v}"));
                }
                self.icon_theme = t;
            }
            "model_load" => {
                self.model_load = match v.to_ascii_lowercase().as_str() {
                    "always" | "siempre" => ModelLoad::Always,
                    "ondemand" | "al_dictar" => ModelLoad::Ondemand,
                    _ => return Err(format!("modo de carga inválido (always|ondemand): {v}")),
                }
            }
            "threads" => self.threads = v.parse().map_err(|_| format!("hilos inválidos: {v}"))?,
            "beam" => self.beam = v.parse().map_err(|_| format!("beam inválido: {v}"))?,
            _ => return Err(format!("clave desconocida: {key}")),
        }
        Ok(())
    }
}

/// Idioma del sistema → código de pack ("es" o "en"; cualquier otro cae a "es").
/// Se usa únicamente al crear la configuración por primera vez.
pub fn detect_system_language() -> String {
    let mut candidates: Vec<String> = Vec::new();
    for var in ["LC_ALL", "LC_MESSAGES", "LANG", "LANGUAGE"] {
        if let Ok(v) = std::env::var(var) {
            candidates.push(v);
        }
    }
    // Plasma guarda el idioma de la interfaz en plasma-localerc
    let localerc = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| home().join(".config"))
        .join("plasma-localerc");
    if let Ok(txt) = fs::read_to_string(&localerc) {
        for line in txt.lines() {
            let line = line.trim();
            if let Some(rest) = line.strip_prefix("Language=") {
                for part in rest.split(':') {
                    candidates.push(part.to_string());
                }
            }
        }
    }
    for cand in candidates {
        let code = cand.split(['.', '@']).next().unwrap_or("").split(['_', '-']).next().unwrap_or("").to_ascii_lowercase();
        if code == "es" {
            return "es".into();
        }
        if code == "en" {
            return "en".into();
        }
    }
    "es".into()
}
