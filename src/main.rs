use clap::{Parser, Subcommand};
use std::io::Write;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, RecvTimeoutError};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

#[derive(Parser)]
#[command(
    name = "dicta",
    version,
    about = "Dictado por voz local, simple y bonito para KDE Plasma 6 (Wayland) con TinyASR",
    long_about = None
)]
struct Cli {
    #[command(subcommand)]
    cmd: Option<Cmd>,
}

#[derive(Subcommand)]
enum Cmd {
    /// Corre el servicio residente (PTT, modelo, socket de control)
    Daemon,
    /// Dispara o detiene el dictado en el daemon (como el clic del widget)
    Toggle,
    /// Empieza a dictar (si no está grabando)
    Start,
    /// Termina de dictar y transcribe lo grabado
    Stop,
    /// Cancela el dictado en curso
    Cancel,
    /// Libera el modelo de la RAM (el dictado queda desactivado hasta recargarlo)
    Unload,
    /// Muestra el estado actual (JSON)
    State,
    /// Prueba en primer plano: graba hasta Enter y muestra el texto
    Listen {
        /// Cuántos segundos grabar (si no se pasa, hasta Enter)
        #[arg(long)]
        seconds: Option<u64>,
    },
    /// Transcribe un archivo WAV
    Transcribe {
        file: PathBuf,
        /// Idioma (por defecto, el configurado)
        #[arg(long)]
        lang: Option<String>,
        /// Beam de decodificación (0 = por defecto)
        #[arg(long)]
        beam: Option<u32>,
    },
    /// Descarga el pack de un idioma (y el VAD si falta) con progreso
    Download { lang: String },
    /// Borra el pack de un idioma
    Remove { lang: String },
    /// Lista los packs de idioma disponibles e instalados
    Models {
        #[arg(long)]
        json: bool,
    },
    /// Lee o cambia la configuración
    Config {
        #[command(subcommand)]
        cmd: ConfigCmd,
    },
    /// Lista los micrófonos disponibles (JSON)
    Sources,
    /// Grosor de los paneles de Plasma en cada borde: "arriba,abajo,izquierda,derecha"
    PanelEdges,
    /// (Diagnóstico) Escribe texto en la ventana enfocada con el teclado virtual
    Type {
        text: String,
        /// Después de escribir, envía Ctrl+S (para probar en Kate, por ejemplo)
        #[arg(long)]
        ctrl_s: bool,
    },
}

#[derive(Subcommand)]
enum ConfigCmd {
    /// Muestra una clave
    Get { key: String },
    /// Cambia una clave
    Set {
        key: String,
        #[arg(allow_hyphen_values = true)]
        value: String,
    },
    /// Muestra toda la configuración (JSON)
    Show,
    /// Muestra la configuración como líneas clave=valor (para la UI)
    Shell,
    /// Muestra la ruta del archivo de configuración
    Path,
}

fn main() {
    let cli = Cli::parse();
    let cmd = cli.cmd.unwrap_or(Cmd::Daemon);
    if let Err(e) = run(cmd) {
        eprintln!("dicta: {e}");
        std::process::exit(1);
    }
}

fn run(cmd: Cmd) -> Result<(), String> {
    match cmd {
        Cmd::Daemon => dicta::daemon::run(),
        Cmd::Toggle => send("toggle"),
        Cmd::Start => send("start"),
        Cmd::Stop => send("stop"),
        Cmd::Cancel => send("cancel"),
        Cmd::Unload => send("unload"),
        Cmd::State => {
            let st = dicta::state::read_state();
            println!("{}", serde_json::to_string_pretty(&st).map_err(|e| e.to_string())?);
            Ok(())
        }
        Cmd::Listen { seconds } => cmd_listen(seconds),
        Cmd::Transcribe { file, lang, beam } => cmd_transcribe(&file, lang.as_deref(), beam),
        Cmd::Download { lang } => cmd_download(&lang),
        Cmd::Remove { lang } => cmd_remove(&lang),
        Cmd::Models { json } => cmd_models(json),
        Cmd::Config { cmd } => cmd_config(cmd),
        Cmd::Sources => {
            println!("{}", serde_json::to_string_pretty(&dicta::audio::list_sources_json()).map_err(|e| e.to_string())?);
            Ok(())
        }
        Cmd::Type { text, ctrl_s } => cmd_type(&text, ctrl_s),
        Cmd::PanelEdges => cmd_panel_edges(),
    }
}

/// Consulta a plasmashell el grosor de los paneles en los 4 bordes.
fn cmd_panel_edges() -> Result<(), String> {
    const SCRIPT: &str = r#"(function(){var t=0,b=0,l=0,r=0;var ps=panels();for(var i=0;i<ps.length;i++){var p=ps[i];var h=p.height;var loc=p.location;if(loc=="top")t=Math.max(t,h);else if(loc=="bottom")b=Math.max(b,h);else if(loc=="left")l=Math.max(l,h);else if(loc=="right")r=Math.max(r,h);}print([t,b,l,r].join(","));})()"#;
    let out = std::process::Command::new("qdbus6")
        .args([
            "org.kde.plasmashell",
            "/PlasmaShell",
            "org.kde.PlasmaShell.evaluateScript",
            SCRIPT,
        ])
        .output()
        .map_err(|e| format!("no se pudo ejecutar qdbus6: {e}"))?;
    let txt = String::from_utf8_lossy(&out.stdout);
    let line = txt.lines().next().unwrap_or("").trim();
    let parts: Vec<i32> = line.split(',').filter_map(|s| s.trim().parse().ok()).collect();
    if parts.len() == 4 {
        println!("{},{},{},{}", parts[0], parts[1], parts[2], parts[3]);
    } else {
        println!("0,0,0,0");
    }
    Ok(())
}

fn cmd_type(text: &str, ctrl_s: bool) -> Result<(), String> {
    let mut t = dicta::typer::Typer::new()?;
    let skipped = t.type_text(text)?;
    if !skipped.is_empty() {
        eprintln!("dicta: caracteres salteados por el layout: {:?}", skipped);
    }
    if ctrl_s {
        thread::sleep(Duration::from_millis(300));
        t.send_ctrl_s()?;
    }
    Ok(())
}

fn send(cmd: &str) -> Result<(), String> {
    let reply = dicta::daemon::send_command(cmd)?;
    if reply.starts_with("error") {
        return Err(reply);
    }
    Ok(())
}

fn cmd_transcribe(file: &PathBuf, lang: Option<&str>, beam: Option<u32>) -> Result<(), String> {
    let cfg = dicta::config::Config::load_or_init()?;
    let language = lang.map(dicta::catalog::normalize_lang).unwrap_or(cfg.language.clone());
    let asr = dicta::asr::Asr::load(&language, cfg.threads).map_err(|e| {
        format!("{e}\n  → descargalo con: dicta download {language}")
    })?;
    let pcm = dicta::wav::read_wav_pcm(file)?;
    let text = asr.transcribe_pcm(&pcm, beam.unwrap_or(cfg.beam))?;
    println!("{text}");
    Ok(())
}

fn cmd_listen(seconds: Option<u64>) -> Result<(), String> {
    let cfg = dicta::config::Config::load_or_init()?;
    let asr = dicta::asr::Asr::load(&cfg.language, cfg.threads).map_err(|e| {
        format!("{e}\n  → descargalo con: dicta download {}", cfg.language)
    })?;
    let stop = Arc::new(AtomicBool::new(false));
    if let Some(secs) = seconds {
        let stop = stop.clone();
        thread::spawn(move || {
            thread::sleep(Duration::from_secs(secs));
            stop.store(true, Ordering::Relaxed);
        });
    } else {
        let stop = stop.clone();
        thread::spawn(move || {
            let mut line = String::new();
            let _ = std::io::stdin().read_line(&mut line);
            stop.store(true, Ordering::Relaxed);
        });
    }
    let mut recorder = dicta::audio::spawn_recorder(&cfg.mic)?;
    let mut stdout = recorder.stdout.take().ok_or_else(|| "pw-record no abrió stdout".to_string())?;
    let (tx, rx) = mpsc::channel::<Vec<f32>>();
    thread::spawn(move || {
        let mut pending = Vec::new();
        loop {
            let mut out = Vec::new();
            match dicta::audio::read_samples(&mut stdout, &mut pending, &mut out) {
                Ok(0) => break,
                Ok(_) => {
                    if tx.send(out).is_err() {
                        break;
                    }
                }
                Err(_) => break,
            }
        }
    });
    let mut session = asr.new_session(cfg.beam)?;
    let mut had_words = false;
    let mut last_partial = Instant::now() - Duration::from_secs(1);
    eprintln!("[dicta] grabando… (Enter o {}s para parar)", seconds.map(|s| s.to_string()).unwrap_or_else(|| "∞".into()));
    loop {
        match rx.recv_timeout(Duration::from_millis(50)) {
            Ok(samples) => {
                for ev in session.push(&samples) {
                    match ev {
                        tinyasr::Event::Commit(words) => {
                            if words.is_empty() {
                                continue;
                            }
                            let chunk = dicta::asr::join_words(&words, had_words);
                            had_words = true;
                            print!("{chunk}");
                            let _ = std::io::stdout().flush();
                            eprint!("\r\x1b[K");
                        }
                        tinyasr::Event::Partial { open, tail } => {
                            if last_partial.elapsed() >= Duration::from_millis(120) {
                                let p = dicta::asr::partial_text(&open, &tail);
                                eprint!("\r\x1b[K… {p}");
                                let _ = std::io::stderr().flush();
                                last_partial = Instant::now();
                            }
                        }
                        _ => {}
                    }
                }
            }
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => break,
        }
        if stop.load(Ordering::Relaxed) {
            break;
        }
    }
    let _ = recorder.kill();
    let _ = recorder.wait();
    thread::sleep(Duration::from_millis(120));
    while let Ok(samples) = rx.try_recv() {
        for ev in session.push(&samples) {
            if let tinyasr::Event::Commit(words) = ev {
                if words.is_empty() {
                    continue;
                }
                let chunk = dicta::asr::join_words(&words, had_words);
                had_words = true;
                print!("{chunk}");
            }
        }
    }
    for ev in session.finish() {
        if let tinyasr::Event::Commit(words) = ev {
            if words.is_empty() {
                continue;
            }
            let chunk = dicta::asr::join_words(&words, had_words);
            had_words = true;
            print!("{chunk}");
        }
    }
    eprintln!("\r\x1b[K");
    println!();
    Ok(())
}

fn cmd_download(lang: &str) -> Result<(), String> {
    let _cfg = dicta::config::Config::load_or_init()?;
    let mut last_line_len = 0usize;
    let pack = dicta::models::download_for_language(lang, |st| {
        let line = match st.state.as_str() {
            "downloading" => {
                let got = st.downloaded as f64 / 1_048_576.0;
                let tot = st.total as f64 / 1_048_576.0;
                format!(
                    "Descargando {}: {:5.1}%  ({:.1}/{:.1} MiB)",
                    st.file, st.percent, got, tot
                )
            }
            "unpacking" => format!("Descomprimiendo {}…", st.file),
            "done" => format!("Listo: pack {} instalado", st.pack),
            "error" => format!("Error: {}", st.error),
            _ => String::new(),
        };
        if !line.is_empty() {
            eprint!("\r{:<70}", line);
            last_line_len = line.len();
            let _ = std::io::stderr().flush();
        }
    })?;
    let _ = last_line_len;
    eprintln!();
    eprintln!(
        "Pack '{}' instalado para: {}",
        pack.id,
        pack.languages
            .iter()
            .map(|l| dicta::catalog::lang_name(l))
            .collect::<Vec<_>>()
            .join(", ")
    );
    Ok(())
}

fn cmd_remove(lang: &str) -> Result<(), String> {
    let mut cfg = dicta::config::Config::load_or_init()?;
    let removed = dicta::models::remove_for_language(lang)?;
    let Some(pack) = removed else {
        eprintln!("No estaba instalado: {lang}");
        return Ok(());
    };
    // Si el idioma activo se quedó sin pack, pasamos al primer pack instalado
    let active_pack = dicta::catalog::pack_for_language(&cfg.language);
    if active_pack.map(|p| p.id == pack.id).unwrap_or(false) {
        if let Some(first) = dicta::models::installed_packs().first() {
            if let Some(l) = first.languages.first() {
                cfg.language = dicta::catalog::normalize_lang(l);
                cfg.save()?;
                eprintln!("Idioma activo cambiado a {}", cfg.language);
            }
        }
    }
    println!("Pack '{}' borrado", pack.id);
    Ok(())
}

fn cmd_models(json: bool) -> Result<(), String> {
    if json {
        println!(
            "{}",
            serde_json::to_string_pretty(&dicta::models::models_json()).map_err(|e| e.to_string())?
        );
        return Ok(());
    }
    let cfg = dicta::config::Config::load_or_init()?;
    println!("Modelos en {}", dicta::config::models_dir().display());
    println!("VAD: {}", if dicta::models::vad_installed() { "instalado" } else { "FALTA" });
    println!();
    for p in dicta::catalog::PACKS {
        let installed = dicta::models::pack_installed(p);
        let langs: Vec<String> = p
            .languages
            .iter()
            .map(|l| format!("{} ({})", dicta::catalog::lang_name(l), l))
            .collect();
        let mark = if dicta::catalog::pack_for_language(&cfg.language).map(|x| x.id == p.id).unwrap_or(false) {
            "*"
        } else {
            " "
        };
        println!(
            "{mark} {:<22} {:>5.1} MiB  {:<10} {}",
            p.id,
            p.size as f64 / 1_048_576.0,
            if installed { "instalado" } else { "-" },
            langs.join(", ")
        );
    }
    Ok(())
}

fn cmd_config(cmd: ConfigCmd) -> Result<(), String> {
    match cmd {
        ConfigCmd::Path => {
            println!("{}", dicta::config::config_path().display());
            Ok(())
        }
        ConfigCmd::Show => {
            let cfg = dicta::config::Config::load_or_init()?;
            println!("{}", serde_json::to_string_pretty(&cfg).map_err(|e| e.to_string())?);
            Ok(())
        }
        ConfigCmd::Shell => {
            let cfg = dicta::config::Config::load_or_init()?;
            for key in ["language", "ptt_key", "ptt_mode", "output_mode", "mic", "hud", "hud_anchor", "icon_theme", "model_load", "threads", "beam"] {
                println!("{key}={}", cfg.get(key)?);
            }
            Ok(())
        }
        ConfigCmd::Get { key } => {
            let cfg = dicta::config::Config::load_or_init()?;
            println!("{}", cfg.get(&key)?);
            Ok(())
        }
        ConfigCmd::Set { key, value } => {
            let mut cfg = dicta::config::Config::load_or_init()?;
            cfg.set(&key, &value)?;
            cfg.save()?;
            Ok(())
        }
    }
}
