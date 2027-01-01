//! Captura de micrófono con `pw-record` (PipeWire) y listado de fuentes.

use serde_json::{json, Value};
use std::io::{self, Read};
use std::process::{Child, Command, Stdio};

/// Arranca `pw-record` a 16 kHz mono f32 por stdout.
pub fn spawn_recorder(mic: &str) -> Result<Child, String> {
    let mut cmd = Command::new("pw-record");
    cmd.args(["--rate", "16000", "--channels", "1", "--format", "f32", "--latency", "50ms"]);
    if !mic.trim().is_empty() {
        cmd.args(["--target", mic.trim()]);
    }
    cmd.arg("-");
    cmd.stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null());
    cmd.spawn().map_err(|e| format!("no se pudo ejecutar pw-record: {e}"))
}

/// Lee bytes del pipe y los convierte en muestras f32 (LE). Devuelve cuántas
/// muestras nuevas se agregaron a `out`. 0 = EOF.
pub fn read_samples(stdout: &mut impl Read, pending: &mut Vec<u8>, out: &mut Vec<f32>) -> io::Result<usize> {
    let mut buf = [0u8; 4096];
    let n = stdout.read(&mut buf)?;
    if n == 0 {
        return Ok(0);
    }
    pending.extend_from_slice(&buf[..n]);
    let mut added = 0;
    let full = pending.len() / 4 * 4;
    for chunk in pending[..full].chunks_exact(4) {
        out.push(f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]));
        added += 1;
    }
    pending.drain(..full);
    Ok(added)
}

/// RMS normalizado (0..1) aproximado para el medidor de la cápsula.
pub fn rms(samples: &[f32]) -> f32 {
    if samples.is_empty() {
        return 0.0;
    }
    let sum: f32 = samples.iter().map(|s| s * s).sum();
    let r = (sum / samples.len() as f32).sqrt();
    (r * 12.0).clamp(0.0, 1.0)
}

/// Lista de fuentes de entrada (micrófonos) para Configuraciones.
pub fn list_sources_json() -> Value {
    let mut items: Vec<Value> = vec![json!({"name": "", "description": "Micrófono predeterminado"})];
    let out = Command::new("pactl")
        .args(["list", "sources"])
        .env("LC_ALL", "C")
        .stderr(Stdio::null())
        .output();
    if let Ok(out) = out {
        let txt = String::from_utf8_lossy(&out.stdout);
        let mut name: Option<String> = None;
        let mut desc: Option<String> = None;
        let mut is_monitor = false;
        let mut flush = |name: &mut Option<String>, desc: &mut Option<String>, is_monitor: &mut bool| {
            if let Some(n) = name.take() {
                if !*is_monitor && !n.contains(".monitor") {
                    let d = desc.take().unwrap_or_else(|| n.clone());
                    items.push(json!({"name": n, "description": d}));
                }
            }
            *desc = None;
            *is_monitor = false;
        };
        for line in txt.lines() {
            let l = line.trim();
            if l.starts_with("Source #") {
                flush(&mut name, &mut desc, &mut is_monitor);
            } else if let Some(v) = l.strip_prefix("Name:") {
                name = Some(v.trim().to_string());
            } else if let Some(v) = l.strip_prefix("Description:") {
                desc = Some(v.trim().to_string());
            } else if l.starts_with("Monitor of Sink:") {
                is_monitor = true;
            }
        }
        flush(&mut name, &mut desc, &mut is_monitor);
    }
    json!(items)
}
