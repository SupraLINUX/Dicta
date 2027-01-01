//! Gestión de modelos: lista, descarga con progreso, descompresión y borrado.
//! Los archivos viven en `~/.local/share/dicta/models/`.

use crate::catalog::{self, Pack, BASE_URL, PACKS, VAD_FILE, VAD_SIZE};
use crate::state::DownloadStatus;
use flate2::read::GzDecoder;
use serde_json::json;
use std::fs;
use std::io;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

pub fn models_dir() -> PathBuf {
    let d = crate::config::models_dir();
    let _ = fs::create_dir_all(&d);
    d
}

pub fn vad_path() -> PathBuf {
    crate::config::models_dir().join("silero_vad.onnx")
}

pub fn pack_path(pack: &Pack) -> PathBuf {
    crate::config::models_dir().join(format!("{}.tzf", pack.id))
}

/// Modelos que vienen con el paquete del sistema (.deb).
const SYSTEM_MODELS_DIR: &str = "/usr/share/dicta/models";

fn non_empty(p: &std::path::Path) -> bool {
    fs::metadata(p).map(|m| m.len() > 0).unwrap_or(false)
}

/// Ruta del pack: primero en ~/.local/share/dicta/models, si no en /usr/share/dicta/models.
pub fn pack_model_path(pack: &Pack) -> Option<PathBuf> {
    let user = pack_path(pack);
    if non_empty(&user) {
        return Some(user);
    }
    let sys = std::path::Path::new(SYSTEM_MODELS_DIR).join(format!("{}.tzf", pack.id));
    if non_empty(&sys) {
        return Some(sys);
    }
    None
}

/// Ruta del VAD: primero en ~/.local/share/dicta/models, si no en /usr/share/dicta/models.
pub fn vad_model_path() -> Option<PathBuf> {
    let user = vad_path();
    if non_empty(&user) {
        return Some(user);
    }
    let sys = std::path::Path::new(SYSTEM_MODELS_DIR).join("silero_vad.onnx");
    if non_empty(&sys) {
        return Some(sys);
    }
    None
}

pub fn pack_installed(pack: &Pack) -> bool {
    pack_model_path(pack).is_some()
}

pub fn vad_installed() -> bool {
    vad_model_path().is_some()
}

pub fn installed_packs() -> Vec<&'static Pack> {
    PACKS.iter().filter(|p| pack_installed(p)).collect()
}

pub fn installed_for_language(lang: &str) -> bool {
    catalog::pack_for_language(lang).map(|p| pack_installed(p)).unwrap_or(false)
}

/// Descarga un archivo con `curl` mostrando progreso por sondeo del tamaño.
fn curl_download(url: &str, dest: &PathBuf, expected_total: u64, mut progress: impl FnMut(u64, u64)) -> Result<(), String> {
    let part = PathBuf::from(format!("{}.part", dest.display()));
    let _ = fs::remove_file(&part);
    let mut child = Command::new("curl")
        .args(["-sSL", "--fail", "--retry", "2", "-o"])
        .arg(&part)
        .arg(url)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("no se pudo ejecutar curl: {e}"))?;
    loop {
        match child.try_wait() {
            Ok(Some(_)) => break,
            Ok(None) => {
                let got = fs::metadata(&part).map(|m| m.len()).unwrap_or(0);
                progress(got.min(expected_total), expected_total);
                thread::sleep(Duration::from_millis(120));
            }
            Err(e) => {
                let _ = child.kill();
                let _ = fs::remove_file(&part);
                return Err(format!("error esperando a curl: {e}"));
            }
        }
    }
    let status = child.wait().map_err(|e| format!("error esperando a curl: {e}"))?;
    if !status.success() {
        let _ = fs::remove_file(&part);
        return Err(format!("la descarga falló (curl {})", status));
    }
    let got = fs::metadata(&part).map(|m| m.len()).unwrap_or(0);
    if got == 0 {
        let _ = fs::remove_file(&part);
        return Err("la descarga quedó vacía".into());
    }
    fs::rename(&part, dest).map_err(|e| format!("no se pudo guardar {}: {e}", dest.display()))?;
    progress(got.min(expected_total.max(got)), expected_total.max(got));
    Ok(())
}

fn gunzip(src: &PathBuf, dest: &PathBuf) -> Result<(), String> {
    let file = fs::File::open(src).map_err(|e| format!("no se pudo abrir {}: {e}", src.display()))?;
    let mut dec = GzDecoder::new(io::BufReader::new(file));
    let tmp = PathBuf::from(format!("{}.tmp", dest.display()));
    {
        let mut out = fs::File::create(&tmp).map_err(|e| format!("no se pudo crear {}: {e}", tmp.display()))?;
        io::copy(&mut dec, &mut out).map_err(|e| format!("error descomprimiendo {}: {e}", src.display()))?;
        out.sync_all().ok();
    }
    fs::rename(&tmp, dest).map_err(|e| format!("no se pudo instalar {}: {e}", dest.display()))?;
    let _ = fs::remove_file(src);
    Ok(())
}

/// Descarga el pack de un idioma (y el VAD si falta). Devuelve el id del pack.
/// El progreso queda en `/dev/shm/dicta-download.json` y se reporta por `progress`.
pub fn download_for_language(lang: &str, mut progress: impl FnMut(&DownloadStatus)) -> Result<&'static Pack, String> {
    let pack = catalog::pack_for_language(lang).ok_or_else(|| format!("idioma desconocido: {lang}"))?;
    models_dir();
    let mut st = DownloadStatus {
        active: true,
        state: "downloading".into(),
        lang: catalog::normalize_lang(lang),
        pack: pack.id.into(),
        ..Default::default()
    };
    let res = (|| -> Result<(), String> {
        if !pack_installed(pack) {
            // 1) VAD (si falta)
            if !vad_installed() {
                st.file = VAD_FILE.into();
                st.total = VAD_SIZE;
                st.downloaded = 0;
                st.percent = 0.0;
                st.state = "downloading".into();
                st.save();
                progress(&st);
                let gz = models_dir().join(VAD_FILE);
                curl_download(&format!("{BASE_URL}{VAD_FILE}"), &gz, VAD_SIZE, |got, total| {
                    st.downloaded = got;
                    st.total = total;
                    st.percent = if total > 0 { got as f64 * 100.0 / total as f64 } else { 0.0 };
                    st.save();
                    progress(&st);
                })?;
                st.state = "unpacking".into();
                st.save();
                progress(&st);
                gunzip(&gz, &vad_path())?;
            }
            // 2) Pack de idioma
            st.file = pack.file.into();
            st.total = pack.size;
            st.downloaded = 0;
            st.percent = 0.0;
            st.state = "downloading".into();
            st.save();
            progress(&st);
            let gz = models_dir().join(pack.file);
            let part_dest = PathBuf::from(format!("{}.part", gz.display()));
            // descargamos directo al .gz temporal y luego descomprimimos
            curl_download(&format!("{BASE_URL}{}", pack.file), &part_dest, pack.size, |got, total| {
                st.downloaded = got;
                st.total = total;
                st.percent = if total > 0 { got as f64 * 100.0 / total as f64 } else { 0.0 };
                st.save();
                progress(&st);
            })?;
            st.state = "unpacking".into();
            st.percent = 100.0;
            st.save();
            progress(&st);
            let dest = pack_path(pack);
            let _ = fs::remove_file(&dest);
            gunzip(&part_dest, &dest)?;
        }
        st.state = "done".into();
        st.percent = 100.0;
        st.active = false;
        st.error.clear();
        st.save();
        progress(&st);
        Ok(())
    })();
    if let Err(e) = res {
        st.active = false;
        st.state = "error".into();
        st.error = e.clone();
        st.save();
        progress(&st);
        return Err(e);
    }
    Ok(pack)
}

/// Borra el pack de un idioma (o por id de pack). Devuelve el pack borrado.
pub fn remove_for_language(lang_or_pack: &str) -> Result<Option<&'static Pack>, String> {
    let pack = catalog::pack_for_language(lang_or_pack).or_else(|| catalog::pack_by_id(lang_or_pack));
    let Some(pack) = pack else {
        return Err(format!("idioma o pack desconocido: {lang_or_pack}"));
    };
    let path = pack_path(pack);
    if !path.exists() {
        if pack_model_path(pack).is_some() {
            return Err(format!(
                "el modelo de {} viene instalado con el sistema y no se puede borrar",
                catalog::lang_name(pack.languages.first().copied().unwrap_or(pack.id))
            ));
        }
        return Ok(None);
    }
    fs::remove_file(&path).map_err(|e| format!("no se pudo borrar {}: {e}", path.display()))?;
    Ok(Some(pack))
}

/// JSON con el catálogo completo para la UI.
pub fn models_json() -> serde_json::Value {
    let packs: Vec<serde_json::Value> = PACKS
        .iter()
        .map(|p| {
            let langs: Vec<serde_json::Value> = p
                .languages
                .iter()
                .map(|l| {
                    json!({
                        "code": l,
                        "name": catalog::lang_name(l),
                    })
                })
                .collect();
            json!({
                "id": p.id,
                "file": p.file,
                "size": p.size,
                "size_mib": (p.size as f64 / 1048576.0 * 10.0).round() / 10.0,
                "languages": langs,
                "installed": pack_installed(p),
            })
        })
        .collect();
    json!({
        "dir": crate::config::models_dir(),
        "vad_installed": vad_installed(),
        "packs": packs,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catalog_has_es_and_en() {
        let es = catalog::pack_for_language("es").unwrap();
        assert_eq!(es.id, "en-es-it-pt");
        let en = catalog::pack_for_language("en").unwrap();
        assert_eq!(en.id, "en-ru-uk");
    }
}
