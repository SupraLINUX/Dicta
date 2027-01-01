//! Daemon de Dicta: escucha la tecla de PTT y el socket de control, mantiene
//! el modelo (siempre listo o al dictar), graba con `pw-record`, transcribe en
//! vivo con TinyASR, escribe en la app enfocada y publica el estado para el
//! plasmoid y la cápsula HUD.

use crate::asr::{self, Asr};
use crate::audio;
use crate::catalog;
use crate::config::{self, Config, ModelLoad, OutputMode, PttMode};
use crate::models;
use crate::ptt;
use crate::state::{self, RuntimeState};
use crate::typer;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::io::AsRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU16, Ordering};
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

enum Incoming {
    Control { cmd: String, reply: UnixStream },
    Ptt(bool),
    WorkerDone(Result<(), String>),
}

struct Worker {
    stop: Arc<AtomicBool>,
    cancel: Arc<AtomicBool>,
    handle: Option<JoinHandle<()>>,
}

/// Teclado virtual compartido entre dictadas: se crea una sola vez (la espera
/// de 350 ms para que KWin lo enumere se paga una vez, no en cada dictada).
type SharedTyper = Arc<Mutex<Option<typer::Typer>>>;

/// Suelta el modelo y devuelve al SO la memoria que el allocator retiene.
fn drop_model(asr_loaded: &mut Option<Arc<Asr>>) {
    *asr_loaded = None;
    unsafe {
        libc::malloc_trim(0);
    }
}

fn type_with_shared(shared: &SharedTyper, text: &str) -> Result<(), String> {
    let mut guard = shared.lock().map_err(|_| "teclado virtual bloqueado".to_string())?;
    if guard.is_none() {
        *guard = Some(typer::Typer::new()?);
    }
    if let Some(t) = guard.as_mut() {
        t.type_text(text)?;
    }
    Ok(())
}

pub fn notify(title: &str, body: &str) {
    let _ = Command::new("notify-send")
        .args(["-a", "Dicta", "-i", "audio-input-microphone", title, body])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

fn tail_chars(s: &str, n: usize) -> String {
    let count = s.chars().count();
    if count <= n {
        return s.to_string();
    }
    s.chars().skip(count - n).collect()
}

fn handle_events(
    events: Vec<tinyasr::Event>,
    st: &mut RuntimeState,
    committed: &mut String,
    had_words: &mut bool,
    shared_typer: &SharedTyper,
    type_failed: &mut bool,
    typed_any: &mut bool,
    cfg: &Config,
) {
    for ev in events {
        match ev {
            tinyasr::Event::Commit(words) => {
                if words.is_empty() {
                    continue;
                }
                let chunk = asr::join_words(&words, *had_words);
                *had_words = true;
                committed.push_str(&chunk);
                if cfg.output_mode == OutputMode::Type && !*type_failed {
                    match type_with_shared(shared_typer, &chunk) {
                        Ok(()) => *typed_any = true,
                        Err(e) => {
                            eprintln!("[dicta] teclado virtual: {e}");
                            *type_failed = true;
                        }
                    }
                }
                st.partial.clear();
            }
            tinyasr::Event::Partial { open, tail } => {
                st.partial = asr::partial_text(&open, &tail);
            }
            _ => {}
        }
    }
    st.committed = tail_chars(committed, 160);
}

fn worker_main(
    asr: Arc<Asr>,
    cfg: Config,
    stop: Arc<AtomicBool>,
    cancel: Arc<AtomicBool>,
    shared_typer: SharedTyper,
) -> Result<(), String> {
    let mut st = RuntimeState {
        state: "recording".into(),
        language: cfg.language.clone(),
        model_loaded: true,
        hud: cfg.hud,
        hud_anchor: cfg.hud_anchor.clone(),
        icon_theme: cfg.icon_theme.clone(),
        ..Default::default()
    };
    state::write_state(&st);

    let mut recorder = audio::spawn_recorder(&cfg.mic)?;
    let stdout = recorder.stdout.take().ok_or_else(|| "pw-record no abrió stdout".to_string())?;
    let (chunk_tx, chunk_rx) = mpsc::channel::<Vec<f32>>();
    let reader = thread::spawn(move || {
        let mut stdout = stdout;
        let mut pending = Vec::new();
        loop {
            let mut out = Vec::new();
            match audio::read_samples(&mut stdout, &mut pending, &mut out) {
                Ok(0) => break,
                Ok(_) => {
                    if chunk_tx.send(out).is_err() {
                        break;
                    }
                }
                Err(_) => break,
            }
        }
    });

    let mut session = asr.new_session(cfg.beam)?;
    let mut type_failed = false;
    let mut typed_any = false;
    let mut committed = String::new();
    let mut had_words = false;
    let mut last_write = Instant::now() - Duration::from_secs(1);

    loop {
        match chunk_rx.recv_timeout(Duration::from_millis(40)) {
            Ok(samples) => {
                if samples.is_empty() {
                    continue;
                }
                st.level = audio::rms(&samples).max(st.level * 0.5);
                let evs = session.push(&samples);
                handle_events(
                    evs,
                    &mut st,
                    &mut committed,
                    &mut had_words,
                    &shared_typer,
                    &mut type_failed,
                    &mut typed_any,
                    &cfg,
                );
                if last_write.elapsed() >= Duration::from_millis(35) {
                    state::write_state(&st);
                    last_write = Instant::now();
                }
            }
            Err(RecvTimeoutError::Timeout) => {
                st.level *= 0.8;
            }
            Err(RecvTimeoutError::Disconnected) => break,
        }
        if stop.load(Ordering::Relaxed) {
            break;
        }
    }

    st.state = "transcribing".into();
    st.partial.clear();
    st.level = 0.0;
    state::write_state(&st);

    // cortar pw-record y drenar el audio que quedó en el pipe
    let _ = recorder.kill();
    let _ = recorder.wait();
    let _ = reader.join();
    while let Ok(samples) = chunk_rx.try_recv() {
        if samples.is_empty() {
            continue;
        }
        let evs = session.push(&samples);
        handle_events(
            evs,
            &mut st,
            &mut committed,
            &mut had_words,
            &shared_typer,
            &mut type_failed,
            &mut typed_any,
            &cfg,
        );
    }
    let evs = session.finish();
    handle_events(
        evs,
        &mut st,
        &mut committed,
        &mut had_words,
        &shared_typer,
        &mut type_failed,
        &mut typed_any,
        &cfg,
    );

    if cancel.load(Ordering::Relaxed) {
        return Ok(());
    }
    if cfg.output_mode == OutputMode::Paste {
        if !committed.is_empty() {
            typer::paste_text(&committed)?;
        }
    } else if type_failed && !typed_any && !committed.is_empty() {
        // sin uinput: caemos a pegar, así el texto no se pierde
        typer::paste_text(&committed)?;
    }
    Ok(())
}

fn begin_dictation(
    cfg: &Config,
    asr_loaded: &mut Option<Arc<Asr>>,
    state: &mut RuntimeState,
    shared_typer: &SharedTyper,
    tx: &Sender<Incoming>,
) -> Option<Worker> {
    let pack_ok = catalog::pack_for_language(&cfg.language)
        .map(models::pack_installed)
        .unwrap_or(false)
        && models::vad_installed();
    if !pack_ok {
        state.state = "no-model".into();
        state.language = cfg.language.clone();
        state.partial.clear();
        state.committed.clear();
        state.level = 0.0;
        state.message = format!(
            "No hay modelo de voz para {}. Descargalo desde Configuraciones.",
            catalog::lang_name(&cfg.language)
        );
        state::write_state(state);
        notify("Dicta", &state.message);
        return None;
    }
    if asr_loaded.is_none() {
        match Asr::load(&cfg.language, cfg.threads) {
            Ok(a) => {
                *asr_loaded = Some(Arc::new(a));
                unsafe { libc::malloc_trim(0); }
                state.model_loaded = true;
            }
            Err(e) => {
                state.state = "error".into();
                state.message = e.clone();
                state::write_state(state);
                notify("Dicta", &e);
                return None;
            }
        }
    }
    let asr = asr_loaded.as_ref().unwrap().clone();
    state.state = "recording".into();
    state.language = cfg.language.clone();
    state.hud = cfg.hud;
    state.hud_anchor = cfg.hud_anchor.clone();
    state.icon_theme = cfg.icon_theme.clone();
    state.partial.clear();
    state.committed.clear();
    state.level = 0.0;
    state.message.clear();
    state.model_loaded = true;
    state::write_state(state);

    let stop = Arc::new(AtomicBool::new(false));
    let cancel = Arc::new(AtomicBool::new(false));
    let stop2 = stop.clone();
    let cancel2 = cancel.clone();
    let cfg2 = cfg.clone();
    let tx2 = tx.clone();
    let shared = shared_typer.clone();
    let handle = thread::spawn(move || {
        let res = worker_main(asr, cfg2, stop2, cancel2, shared);
        let _ = tx2.send(Incoming::WorkerDone(res));
    });
    Some(Worker { stop, cancel, handle: Some(handle) })
}

fn apply_cfg_to_state(cfg: &Config, state: &mut RuntimeState) {
    state.hud = cfg.hud;
    state.hud_anchor = cfg.hud_anchor.clone();
    state.icon_theme = cfg.icon_theme.clone();
}

fn sync_model(cfg: &Config, asr_loaded: &mut Option<Arc<Asr>>, state: &mut RuntimeState) {
    apply_cfg_to_state(cfg, state);
    if cfg.model_load == ModelLoad::Ondemand {
        if asr_loaded.is_some() {
            drop_model(asr_loaded);
        }
        state.model_loaded = false;
        state.message.clear();
        return;
    }
    let want = catalog::pack_for_language(&cfg.language);
    let need_reload = match (asr_loaded.as_ref(), want) {
        (None, _) => true,
        (Some(a), Some(p)) => a.pack_id != p.id || a.lang != cfg.language,
        (Some(_), None) => true,
    };
    if need_reload {
        match Asr::load(&cfg.language, cfg.threads) {
            Ok(a) => {
                *asr_loaded = Some(Arc::new(a));
                state.model_loaded = true;
                if state.state == "no-model" || state.state == "error" {
                    state.state = "idle".into();
                }
                state.message.clear();
            }
            Err(e) => {
                drop_model(asr_loaded);
                state.model_loaded = false;
                // si solo falta el pack, es un aviso de "sin modelo", no un error grave
                if e.starts_with("falta") {
                    state.message = e;
                } else {
                    state.state = "error".into();
                    state.message = e;
                }
            }
        }
    }
    state.language = cfg.language.clone();
}

fn input_gid() -> Option<u32> {
    let txt = fs::read_to_string("/etc/group").ok()?;
    for line in txt.lines() {
        if let Some(rest) = line.strip_prefix("input:") {
            return rest.split(':').nth(1)?.trim().parse().ok();
        }
    }
    None
}

fn effective_groups() -> Vec<u32> {
    let Ok(txt) = fs::read_to_string("/proc/self/status") else { return Vec::new() };
    for line in txt.lines() {
        if let Some(rest) = line.strip_prefix("Groups:") {
            return rest.split_whitespace().filter_map(|s| s.parse().ok()).collect();
        }
    }
    Vec::new()
}

fn user_in_group(user: &str, gid: u32) -> bool {
    if let Ok(txt) = fs::read_to_string("/etc/group") {
        for line in txt.lines() {
            let f: Vec<&str> = line.split(':').collect();
            if f.len() >= 4 && f[2].parse::<u32>().ok() == Some(gid) && f[3].split(',').any(|m| m.trim() == user) {
                return true;
            }
        }
    }
    if let Ok(txt) = fs::read_to_string("/etc/passwd") {
        for line in txt.lines() {
            let f: Vec<&str> = line.split(':').collect();
            if f.len() >= 4 && f[0] == user && f[3].parse::<u32>().ok() == Some(gid) {
                return true;
            }
        }
    }
    false
}

/// Si el proceso aún no tiene el grupo `input` efectivo (sesión abierta antes
/// de instalar el paquete) pero el usuario ya está en ese grupo, se re-ejecuta
/// vía `sg input` para poder abrir los teclados sin necesidad de re-login.
fn maybe_reexec_in_input_group() {
    use std::os::unix::process::CommandExt;
    if std::env::var_os("DICTA_PTT_GROUP_BRIDGE").is_some() {
        return;
    }
    let Some(gid) = input_gid() else { return };
    if effective_groups().contains(&gid) {
        return;
    }
    let user = std::env::var("USER").or_else(|_| std::env::var("LOGNAME")).unwrap_or_default();
    if user.is_empty() || !user_in_group(&user, gid) {
        return;
    }
    let Ok(exe) = std::env::current_exe() else { return };
    let path = exe.to_string_lossy().replace('\'', "'\\''");
    let cmd = format!("exec '{}' daemon", path);
    let err = std::process::Command::new("sg")
        .arg("input")
        .arg("-c")
        .arg(&cmd)
        .env("DICTA_PTT_GROUP_BRIDGE", "1")
        .exec();
    eprintln!("[dicta] sg input falló ({err}); probando newgrp");
    let _ = std::process::Command::new("newgrp")
        .arg("input")
        .arg("-c")
        .arg(&cmd)
        .env("DICTA_PTT_GROUP_BRIDGE", "1")
        .exec();
}

pub fn run() -> Result<(), String> {
    maybe_reexec_in_input_group();
    // --- instancia única ---
    let runtime = config::runtime_dir();
    let _ = fs::create_dir_all(&runtime);
    let lock_path = runtime.join("dicta-daemon.lock");
    let lock = fs::OpenOptions::new()
        .create(true)
        .write(true)
        .open(&lock_path)
        .map_err(|e| format!("no se pudo abrir el lock: {e}"))?;
    if unsafe { libc::flock(lock.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
        return Err("ya hay un dicta daemon corriendo".into());
    }

    let (tx, rx) = mpsc::channel::<Incoming>();

    // --- socket de control ---
    let sock = config::sock_path();
    let _ = fs::remove_file(&sock);
    let listener = UnixListener::bind(&sock).map_err(|e| format!("no se pudo crear el socket {}: {e}", sock.display()))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&sock, fs::Permissions::from_mode(0o600));
    }
    {
        let tx = tx.clone();
        thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(stream) = stream else { continue };
                let Ok(reader_stream) = stream.try_clone() else { continue };
                let mut line = String::new();
                let mut reader = BufReader::new(reader_stream);
                if reader.read_line(&mut line).is_ok() {
                    let cmd = line.trim().to_string();
                    if tx.send(Incoming::Control { cmd, reply: stream }).is_err() {
                        break;
                    }
                }
            }
        });
    }

    // --- configuración y modelo ---
    let mut cfg = Config::load_or_init()?;
    let mut cfg_mtime = fs::metadata(config::config_path()).and_then(|m| m.modified()).ok();
    let current_key = Arc::new(AtomicU16::new(cfg.ptt_key));
    {
        let tx = tx.clone();
        ptt::spawn_listener(current_key.clone(), move |pressed| {
            let _ = tx.send(Incoming::Ptt(pressed));
        });
    }

    let mut state = RuntimeState {
        state: "idle".into(),
        language: cfg.language.clone(),
        hud: cfg.hud,
        hud_anchor: cfg.hud_anchor.clone(),
        icon_theme: cfg.icon_theme.clone(),
        ..Default::default()
    };
    let mut asr_loaded: Option<Arc<Asr>> = None;
    sync_model(&cfg, &mut asr_loaded, &mut state);
    state::write_state(&state);

    // Teclado virtual persistente: se crea una vez (con su espera de enumeración)
    // y se reutiliza en todas las dictadas.
    let shared_typer: SharedTyper = Arc::new(Mutex::new(None));
    if cfg.output_mode == OutputMode::Type {
        match typer::Typer::new() {
            Ok(t) => {
                if let Ok(mut g) = shared_typer.lock() {
                    *g = Some(t);
                }
            }
            Err(e) => eprintln!("[dicta] teclado virtual no disponible: {e}"),
        }
    }

    let mut worker: Option<Worker> = None;
    eprintln!("[dicta] daemon listo (idioma={}, modelo_cargado={})", cfg.language, state.model_loaded);

    loop {
        let incoming = rx.recv_timeout(Duration::from_millis(400));
        match incoming {
            Ok(Incoming::Ptt(pressed)) => {
                let active = state.state == "recording";
                if pressed && state.state == "unloaded" {
                    notify("Dicta", "El modelo está liberado. Hacé clic en el icono para cargarlo.");
                } else {
                    match cfg.ptt_mode {
                        PttMode::Hold => {
                            if pressed && worker.is_none() {
                                if let Some(w) = begin_dictation(&cfg, &mut asr_loaded, &mut state, &shared_typer, &tx) {
                                    worker = Some(w);
                                }
                            } else if !pressed && active {
                                if let Some(w) = worker.as_ref() {
                                    w.stop.store(true, Ordering::Relaxed);
                                }
                            }
                        }
                        PttMode::Toggle => {
                            if pressed {
                                toggle(&cfg, &mut asr_loaded, &mut state, &mut worker, &shared_typer, &tx);
                            }
                        }
                    }
                }
            }
            Ok(Incoming::WorkerDone(res)) => {
                if let Some(w) = worker.take() {
                    if let Some(h) = w.handle {
                        let _ = h.join();
                    }
                }
                match res {
                    Ok(()) => {
                        state.state = "idle".into();
                        state.partial.clear();
                        state.committed.clear();
                        state.level = 0.0;
                        state.message.clear();
                    }
                    Err(e) => {
                        state.state = "error".into();
                        state.partial.clear();
                        state.committed.clear();
                        state.level = 0.0;
                        state.message = e.clone();
                        notify("Dicta", &e);
                    }
                }
                state.hud = cfg.hud;
                state.hud_anchor = cfg.hud_anchor.clone();
                state.icon_theme = cfg.icon_theme.clone();
                if cfg.model_load == ModelLoad::Ondemand {
                    drop_model(&mut asr_loaded);
                    state.model_loaded = false;
                } else {
                    sync_model(&cfg, &mut asr_loaded, &mut state);
                }
                state::write_state(&state);
            }
            Ok(Incoming::Control { cmd, mut reply }) => {
                let mut quit = false;
                let response: String = match cmd.as_str() {
                    "toggle" | "click" => {
                        toggle(&cfg, &mut asr_loaded, &mut state, &mut worker, &shared_typer, &tx);
                        "ok".into()
                    }
                    "unload" => {
                        if worker.is_none() && state.state == "idle" && state.model_loaded {
                            drop_model(&mut asr_loaded);
                            state.model_loaded = false;
                            state.state = "unloaded".into();
                            state.message.clear();
                            state.partial.clear();
                            state.committed.clear();
                            state.level = 0.0;
                            state::write_state(&state);
                            "ok".into()
                        } else {
                            "error: no se puede liberar el modelo ahora".into()
                        }
                    }
                    "start" => {
                        if worker.is_none() {
                            if state.state == "unloaded" {
                                toggle(&cfg, &mut asr_loaded, &mut state, &mut worker, &shared_typer, &tx);
                            } else if let Some(w) = begin_dictation(&cfg, &mut asr_loaded, &mut state, &shared_typer, &tx) {
                                worker = Some(w);
                            }
                        }
                        "ok".into()
                    }
                    "stop" => {
                        if state.state == "recording" {
                            if let Some(w) = worker.as_ref() {
                                w.stop.store(true, Ordering::Relaxed);
                            }
                        }
                        "ok".into()
                    }
                    "cancel" => {
                        if let Some(w) = worker.as_ref() {
                            w.cancel.store(true, Ordering::Relaxed);
                            w.stop.store(true, Ordering::Relaxed);
                        }
                        "ok".into()
                    }
                    "status" => serde_json::to_string(&state).unwrap_or_else(|_| "{}".into()),
                    "reload" => {
                        cfg_mtime = None; // fuerza recarga en la próxima vuelta
                        "ok".into()
                    }
                    "quit" => {
                        quit = true;
                        "ok".into()
                    }
                    other => format!("error: comando desconocido: {other}"),
                };
                let _ = reply.write_all(response.as_bytes());
                let _ = reply.write_all(b"\n");
                let _ = reply.flush();
                if quit {
                    break;
                }
            }
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => break,
        }

        // ¿cambió la configuración?
        let mtime = fs::metadata(config::config_path()).and_then(|m| m.modified()).ok();
        if mtime != cfg_mtime {
            cfg_mtime = mtime;
            match Config::load_or_init() {
                Ok(new_cfg) => {
                    cfg = new_cfg;
                    current_key.store(cfg.ptt_key, Ordering::Relaxed);
                    if worker.is_none() {
                        if state.state == "unloaded" {
                            apply_cfg_to_state(&cfg, &mut state);
                            if cfg.model_load == ModelLoad::Ondemand {
                                state.state = "idle".into();
                            }
                        } else {
                            sync_model(&cfg, &mut asr_loaded, &mut state);
                        }
                        state.language = cfg.language.clone();
                        state::write_state(&state);
                    }
                }
                Err(e) => eprintln!("[dicta] configuración inválida, se ignora: {e}"),
            }
        }
    }

    // limpieza al salir
    if let Some(w) = worker.take() {
        w.stop.store(true, Ordering::Relaxed);
        if let Some(h) = w.handle {
            let _ = h.join();
        }
    }
    let mut offline = RuntimeState { state: "offline".into(), ..Default::default() };
    offline.language = cfg.language.clone();
    state::write_state(&offline);
    let _ = fs::remove_file(&sock);
    Ok(())
}

fn toggle(
    cfg: &Config,
    asr_loaded: &mut Option<Arc<Asr>>,
    state: &mut RuntimeState,
    worker: &mut Option<Worker>,
    shared_typer: &SharedTyper,
    tx: &Sender<Incoming>,
) {
    if let Some(w) = worker.as_ref() {
        if state.state == "recording" {
            w.stop.store(true, Ordering::Relaxed);
        }
        return;
    }
    // Con el modelo liberado, el clic lo vuelve a cargar en RAM (no graba).
    if state.state == "unloaded" {
        match Asr::load(&cfg.language, cfg.threads) {
            Ok(a) => {
                *asr_loaded = Some(Arc::new(a));
                state.model_loaded = true;
                state.state = "idle".into();
                state.language = cfg.language.clone();
                state.message.clear();
                state::write_state(state);
            }
            Err(e) => {
                state.state = "error".into();
                state.message = e.clone();
                state::write_state(state);
                notify("Dicta", &e);
            }
        }
        return;
    }
    if let Some(w) = begin_dictation(cfg, asr_loaded, state, shared_typer, tx) {
        *worker = Some(w);
    }
}

/// Envía un comando al daemon por el socket y devuelve la respuesta.
pub fn send_command(cmd: &str) -> Result<String, String> {
    use std::os::unix::net::UnixStream as StdUnixStream;
    let sock = config::sock_path();
    let mut stream = StdUnixStream::connect(&sock)
        .map_err(|e| format!("no se pudo conectar al daemon ({}): {e}", sock.display()))?;
    stream.set_read_timeout(Some(Duration::from_secs(5))).ok();
    stream.write_all(cmd.as_bytes()).map_err(|e| e.to_string())?;
    stream.write_all(b"\n").map_err(|e| e.to_string())?;
    stream.flush().ok();
    let mut buf = String::new();
    let mut reader = BufReader::new(stream);
    reader.read_line(&mut buf).map_err(|e| e.to_string())?;
    Ok(buf.trim().to_string())
}
