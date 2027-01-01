//! Lectura de WAV para `dicta transcribe`: cualquier tasa/canales → 16 kHz mono f32.

pub fn read_wav_pcm(path: &std::path::Path) -> Result<Vec<f32>, String> {
    let mut reader = hound::WavReader::open(path).map_err(|e| format!("no se pudo abrir el WAV: {e}"))?;
    let spec = reader.spec();
    let channels = spec.channels.max(1) as usize;
    let raw: Vec<f32> = match spec.sample_format {
        hound::SampleFormat::Float => {
            let mut v = Vec::new();
            for s in reader.samples::<f32>() {
                v.push(s.map_err(|e| format!("WAV inválido: {e}"))?);
            }
            v
        }
        hound::SampleFormat::Int => {
            let bits = spec.bits_per_sample.max(1);
            let scale = (1i64 << (bits - 1)) as f32;
            let mut v = Vec::new();
            for s in reader.samples::<i32>() {
                v.push(s.map_err(|e| format!("WAV inválido: {e}"))? as f32 / scale);
            }
            v
        }
    };
    // mezclar a mono
    let mono: Vec<f32> = if channels == 1 {
        raw
    } else {
        raw.chunks(channels).map(|c| c.iter().sum::<f32>() / channels as f32).collect()
    };
    if spec.sample_rate == 16000 {
        return Ok(mono);
    }
    // remuestreo lineal simple a 16 kHz
    let ratio = 16000.0 / spec.sample_rate as f64;
    let out_len = ((mono.len() as f64) * ratio).round() as usize;
    let mut out = Vec::with_capacity(out_len);
    for i in 0..out_len {
        let pos = i as f64 / ratio;
        let i0 = pos.floor() as usize;
        let frac = (pos - i0 as f64) as f32;
        let a = *mono.get(i0).unwrap_or(&0.0);
        let b = *mono.get(i0 + 1).unwrap_or(&a);
        out.push(a + (b - a) * frac);
    }
    Ok(out)
}
