// Bearing for Windows and Linux: the web app in the system web view, so it stays a few MB and uses little memory.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]
use std::{io::{Read, Write}, net::TcpListener, sync::Mutex, thread, time::{Duration, SystemTime, UNIX_EPOCH}};

/// The running focus session: when it ends (Unix milliseconds, 0 for none) and the sites to block.
static FOCUS: Mutex<(u64, Vec<String>)> = Mutex::new((0, Vec::new()));

#[tauri::command]
fn focus(until: f64, sites: Vec<String>) { *FOCUS.lock().unwrap() = (until as u64, sites); }

fn body(now: u64) -> String {
    let (until, sites) = &*FOCUS.lock().unwrap();
    serde_json::json!({ "active": *until > now, "until": until, "sites": sites }).to_string()
}

/// Answers the browser extension at http://127.0.0.1:47321/focus, as the Mac app does. Only this computer can reach it.
fn serve() {
    let Ok(listener) = TcpListener::bind(("127.0.0.1", 47321)) else { return };
    for mut s in listener.incoming().flatten() {
        let _ = s.set_read_timeout(Some(Duration::from_secs(2)));
        let mut buf = [0; 2048];
        let n = s.read(&mut buf).unwrap_or(0);
        let head = String::from_utf8_lossy(&buf[..n]).to_lowercase();
        // The host check stops a web page that points its own name at this address.
        let ok = head.starts_with("get /focus ") && head.contains("host: 127.0.0.1:47321");
        let now = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as u64);
        let (status, body) = if ok { ("200 OK", body(now)) } else { ("404 Not Found", String::new()) };
        let _ = write!(s, "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
    }
}

fn main() {
    thread::spawn(serve);
    let app = tauri::Builder::default().invoke_handler(tauri::generate_handler![focus]);
    // Windows asks about location by itself; the Linux web view refuses unless the app answers.
    #[cfg(target_os = "linux")]
    let app = app.setup(|app| {
        use tauri::Manager;
        use webkit2gtk::{glib::prelude::ObjectExt, GeolocationPermissionRequest, PermissionRequestExt, WebViewExt};
        if let Some(w) = app.get_webview_window("main") {
            w.with_webview(|v| {
                v.inner().connect_permission_request(|_, r| {
                    let place = r.is::<GeolocationPermissionRequest>();
                    if place { r.allow(); }
                    place
                });
            })?;
        }
        Ok(())
    });
    app.run(tauri::generate_context!()).expect("Bearing failed to start");
}

#[test]
fn reports_focus() {
    focus(2000.0, vec!["x.com".into()]);
    assert_eq!(body(1000), r#"{"active":true,"sites":["x.com"],"until":2000}"#);
    assert!(body(3000).contains(r#""active":false"#));
}
