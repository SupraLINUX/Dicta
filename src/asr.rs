//! Envoltorio de TinyASR: carga del modelo del idioma configurado y utilidades
//! de texto para la transcripción en vivo y de archivos.

use crate::catalog;
use crate::models;
use tinyasr::{Event, Models, Options, Session, Transcription, Word};

pub struct Asr {
    pub models: Models,
    /// Código de idioma tal como lo entiende el modelo (p. ej. "es").
    pub lang: String,
    pub pack_id: String,
}

pub fn auto_threads() -> u32 {
    std::thread::available_parallelism().map(|n| n.get() as u32).unwrap_or(1).clamp(1, 8)
}

impl Asr {
    pub fn load(language: &str, threads: u32) -> Result<Asr, String> {
        let pack = catalog::pack_for_language(language)
            .ok_or_else(|| format!("idioma no soportado: {language}"))?;
        if !models::pack_installed(pack) {
            return Err(format!("falta el modelo de {}", catalog::lang_name(language)));
        }
        if !models::vad_installed() {
            return Err("falta el VAD (silero_vad.onnx)".into());
        }
        let pack_file = models::pack_model_path(pack)
            .ok_or_else(|| format!("falta el modelo de {}", catalog::lang_name(language)))?;
        let vad_file = models::vad_model_path().ok_or_else(|| "falta el VAD (silero_vad.onnx)".to_string())?;
        let mut m = Models::load_file(pack_file, vad_file)
            .map_err(|e| format!("no se pudo cargar el modelo: {e}"))?;
        let n = if threads == 0 { auto_threads() } else { threads.clamp(1, 32) };
        m.set_threads(n as usize);
        Ok(Asr {
            models: m,
            lang: language.to_ascii_lowercase(),
            pack_id: pack.id.to_string(),
        })
    }

    pub fn new_session(&self, beam: u32) -> Result<Session<'_>, String> {
        let mut opt = Options::default();
        if beam > 0 {
            opt.beam = beam as usize;
        }
        Session::new(&self.models, &self.lang, opt)
    }

    /// Transcribe un PCM completo (16 kHz mono f32) con la pasada de contexto
    /// completo (más precisa que la de streaming).
    pub fn transcribe_pcm(&self, pcm: &[f32], beam: u32) -> Result<String, String> {
        let b = if beam == 0 { tinyasr::DEFAULT_BEAM } else { beam as usize };
        let mut t = Transcription::new(&self.models, &self.lang, b)?;
        t.push(pcm);
        t.finish();
        let mut out = String::new();
        let mut had = false;
        for piece in t {
            let chunk = join_words(&piece, had);
            out.push_str(&chunk);
            had = had || !piece.is_empty();
        }
        Ok(out)
    }
}

/// Une palabras respetando `join` (sin espacio antes) y agregando un espacio
/// delante si ya había texto antes (`leading_space`).
pub fn join_words(words: &[Word], leading_space: bool) -> String {
    let mut s = String::new();
    let mut any = leading_space;
    for w in words {
        if w.join && !s.is_empty() {
            s.push_str(&w.text);
            continue;
        }
        if any || !s.is_empty() {
            s.push(' ');
        }
        s.push_str(&w.text);
        any = true;
    }
    s
}

/// Texto de un evento `Partial` (open + tail) para la cápsula.
pub fn partial_text(open: &[Word], tail: &[Word]) -> String {
    let mut s = join_words(open, false);
    let t = join_words(tail, !open.is_empty());
    if !s.is_empty() && !t.is_empty() {
        // t ya empieza con espacio si corresponde
        s.push_str(&t);
    } else if s.is_empty() {
        s = t;
    }
    s
}

/// Texto de una lista de eventos (para tests o usos simples).
pub fn events_partial(events: &[Event]) -> Option<String> {
    let mut last = None;
    for e in events {
        if let Event::Partial { open, tail } = e {
            last = Some(partial_text(open, tail));
        }
    }
    last
}

#[cfg(test)]
mod tests {
    use super::*;

    fn w(text: &str, join: bool) -> Word {
        Word { text: text.into(), start: 0.0, end: 0.0, join }
    }

    #[test]
    fn join_respects_space_and_join() {
        let ws = vec![w("Hola,", false), w("mundo", false), w("!", true)];
        assert_eq!(join_words(&ws, false), "Hola, mundo!");
        assert_eq!(join_words(&ws, true), " Hola, mundo!");
    }
}
