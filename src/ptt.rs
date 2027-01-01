//! Push-to-talk por evdev: escucha los teclados físicos y avisa cuando se
//! aprieta/suelta la tecla configurada (sin grab: la tecla también llega a la app).

use evdev::{Device, EventSummary, KeyCode};
use std::sync::atomic::{AtomicU16, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

pub fn spawn_listener(current_key: Arc<AtomicU16>, on_event: impl Fn(bool) + Send + Sync + 'static) {
    thread::spawn(move || {
        let on_event = Arc::new(on_event);
        let mut found = 0usize;
        for (_path, dev) in evdev::enumerate() {
            let is_keyboard = dev
                .supported_keys()
                .map(|k| k.contains(KeyCode::KEY_A) && k.contains(KeyCode::KEY_SPACE))
                .unwrap_or(false);
            let name = dev.name().unwrap_or("").to_string();
            // ignorar nuestro propio teclado virtual y dispositivos de mentira
            if !is_keyboard || name.contains("Dicta") || name.contains("uinput") && name.contains("Dicta") {
                continue;
            }
            found += 1;
            let cb = on_event.clone();
            let key_ref = current_key.clone();
            thread::spawn(move || read_device(dev, key_ref, cb));
        }
        if found == 0 {
            eprintln!(
                "[dicta] no se pudieron abrir teclados en /dev/input (¿grupo 'input'?); \
                 usá `dicta toggle` o el botón del plasmoid"
            );
        }
    });
}

fn read_device(mut dev: Device, current_key: Arc<AtomicU16>, cb: Arc<dyn Fn(bool) + Send + Sync>) {
    loop {
        let events = match dev.fetch_events() {
            Ok(ev) => ev,
            Err(e) => {
                if e.kind() == std::io::ErrorKind::Interrupted {
                    continue;
                }
                break;
            }
        };
        for ev in events {
            if let EventSummary::Key(_, code, value) = ev.destructure() {
                let wanted = current_key.load(Ordering::Relaxed);
                if code.0 == wanted {
                    match value {
                        1 => cb(true),
                        0 => cb(false),
                        _ => {}
                    }
                }
            }
        }
        thread::sleep(Duration::from_millis(0));
    }
}
