//! The C interface, called the way the Swift app calls it (on the Mac, for the test).

use std::ffi::{c_char, c_void, CStr, CString};
use std::sync::mpsc;

use dialog_watch_core::{dialog_invoke, dialog_qr, dialog_start, dialog_string_free};

extern "C" fn on_event(_json: *const c_char) {}

extern "C" fn on_reply(ctx: *mut c_void, ok: bool, text: *const c_char) {
    // SAFETY: `ctx` is the sender boxed by `invoke`, and `text` lives for this call.
    let tx = unsafe { Box::from_raw(ctx as *mut mpsc::Sender<(bool, String)>) };
    let text = unsafe { CStr::from_ptr(text) }.to_string_lossy().into_owned();
    let _ = tx.send((ok, text));
}

fn invoke(cmd: &str, req: Option<&str>) -> (bool, String) {
    let (tx, rx) = mpsc::channel();
    let cmd = CString::new(cmd).unwrap();
    let req = req.map(|r| CString::new(r).unwrap());
    let ctx = Box::into_raw(Box::new(tx)) as *mut c_void;
    dialog_invoke(cmd.as_ptr(), req.as_ref().map_or(std::ptr::null(), |r| r.as_ptr()), ctx, on_reply);
    rx.recv_timeout(std::time::Duration::from_secs(20)).expect("an answer")
}

#[test]
fn starts_answers_and_draws_a_code() {
    // Before the start every command is refused.
    let (ok, text) = invoke("get_state", None);
    assert!(!ok && text.starts_with("internal"), "{text}");

    let dir = std::env::temp_dir().join(format!("dialog-watch-test-{}", std::process::id()));
    let c_dir = CString::new(dir.to_str().unwrap()).unwrap();
    let url = CString::new("https://example.invalid").unwrap();
    assert_eq!(dialog_start(c_dir.as_ptr(), url.as_ptr(), on_event), 0);
    assert_eq!(dialog_start(c_dir.as_ptr(), url.as_ptr(), on_event), 0, "a second start changes nothing");

    let (ok, text) = invoke("get_state", None);
    assert!(ok, "{text}");
    let state: serde_json::Value = serde_json::from_str(&text).unwrap();
    assert_eq!(state["status"], "no_account");
    assert!(state["account"].is_null());

    let (ok, text) = invoke("no_such_command", None);
    assert!(!ok, "{text}");
    let (ok, text) = invoke("get_state", Some("{not json"));
    assert!(!ok && text.starts_with("invalid_input"), "{text}");

    // A QR code: square, only 0 and 1, with the finder pattern's dark corner.
    let content = CString::new("https://example.invalid/link#abcdefghijklmnopqrstuvwxyz0123456789").unwrap();
    let raw = dialog_qr(content.as_ptr());
    assert!(!raw.is_null());
    let code = unsafe { CStr::from_ptr(raw) }.to_str().unwrap().to_string();
    dialog_string_free(raw);
    let rows: Vec<&str> = code.lines().collect();
    assert!(rows.len() >= 21);
    assert!(rows.iter().all(|r| r.len() == rows.len() && r.bytes().all(|b| b == b'0' || b == b'1')));
    assert!(rows[0].starts_with("1111111"));

    let _ = std::fs::remove_dir_all(dir);
}
