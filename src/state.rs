//! Archivos de estado en `/dev/shm` que leen el plasmoid y la cápsula HUD.

use serde::{Deserialize, Serialize};
use std::fs;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(default)]
pub struct RuntimeState {
    /// idle | recording | transcribing | no-model | error
    pub state: String,
    pub language: String,
    /// Frase abierta (provisional) que se muestra en la cápsula.
    pub partial: String,
    /// Texto ya confirmado de esta dictada (cola para la cápsula).
    pub committed: String,
    /// Nivel de micrófono 0..1
    pub level: f32,
    pub model_loaded: bool,
    /// Si está activada la cápsula flotante (HUD) al dictar.
    pub hud: bool,
    /// Posición guardada de la cápsula HUD (-1 = automática).
    pub hud_x: i32,
    pub hud_y: i32,
    /// Tema del icono del panel: bars | wave | aura
    pub icon_theme: String,
    pub message: String,
    pub updated_ms: u64,
}

impl Default for RuntimeState {
    fn default() -> Self {
        RuntimeState {
            state: "offline".into(),
            language: String::new(),
            partial: String::new(),
            committed: String::new(),
            level: 0.0,
            model_loaded: false,
            hud: false,
            hud_x: -1,
            hud_y: -1,
            icon_theme: "aura".into(),
            message: String::new(),
            updated_ms: 0,
        }
    }
}

pub fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

pub fn write_state(s: &RuntimeState) {
    let mut s = s.clone();
    s.updated_ms = now_ms();
    if let Ok(txt) = serde_json::to_string(&s) {
        let _ = atomic_write(&crate::config::state_file(), txt.as_bytes());
    }
}

pub fn read_state() -> RuntimeState {
    fs::read_to_string(crate::config::state_file())
        .ok()
        .and_then(|t| serde_json::from_str(&t).ok())
        .unwrap_or_default()
}

pub fn atomic_write(path: &Path, data: &[u8]) -> std::io::Result<()> {
    let tmp = path.with_extension("tmp");
    fs::write(&tmp, data)?;
    // /dev/shm es world-readable; el estado no tiene nada sensible pero lo dejamos 0644
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&tmp, fs::Permissions::from_mode(0o644));
    }
    fs::rename(&tmp, path)
}

/// Estado de descarga para la UI (barra de progreso).
#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
pub struct DownloadStatus {
    pub active: bool,
    /// downloading | unpacking | done | error
    pub state: String,
    pub lang: String,
    pub pack: String,
    pub file: String,
    pub downloaded: u64,
    pub total: u64,
    pub percent: f64,
    pub error: String,
    pub updated_ms: u64,
}

impl DownloadStatus {
    pub fn save(&self) {
        let mut s = self.clone();
        s.updated_ms = now_ms();
        if let Ok(txt) = serde_json::to_string(&s) {
            let _ = atomic_write(&crate::config::download_file(), txt.as_bytes());
        }
    }
}
