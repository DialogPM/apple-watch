//! The C interface of the Dialog core for the Apple Watch app (include/dialog_core.h).
//!
//! The same contract as the other apps: a command name and a JSON request go in, JSON comes
//! back (chat_core::rpc, documented in app/src/lib/backend.ts), and the core's events arrive
//! as JSON strings `{"event": "<name>", "payload": ...}`.
//!
//! Strings passed to a callback are valid only during the call: the Swift side copies them.
//! Callbacks run on the core's threads, never on the caller's.

use std::ffi::{c_char, c_void, CStr, CString};
use std::sync::{Arc, OnceLock};

use chat_core::profiles::Profiles;
use chat_core::EventSink;

/// Receives one event as a JSON string.
pub type EventCallback = extern "C" fn(event_json: *const c_char);
/// Receives the answer to one command: the JSON result when `ok`, otherwise the error as
/// "<code>: <message>". `ctx` is the pointer given to `dialog_invoke`.
pub type ReplyCallback = extern "C" fn(ctx: *mut c_void, ok: bool, text: *const c_char);

struct State {
    profiles: Profiles,
    runtime: tokio::runtime::Runtime,
}

static STATE: OnceLock<State> = OnceLock::new();

struct WatchEvents(EventCallback);

impl EventSink for WatchEvents {
    fn emit(&self, event: &str, payload: serde_json::Value) {
        let msg = serde_json::json!({ "event": event, "payload": payload }).to_string();
        if let Ok(c) = CString::new(msg) {
            (self.0)(c.as_ptr());
        }
    }
}

/// The caller's context pointer, carried to the thread that answers.
struct Ctx(*mut c_void);
// SAFETY: the pointer is opaque here; it is only handed back to the caller's own callback.
unsafe impl Send for Ctx {}

fn text(p: *const c_char) -> Option<String> {
    if p.is_null() {
        return None;
    }
    // SAFETY: the caller passes a NUL-terminated string that lives for the call.
    unsafe { CStr::from_ptr(p) }.to_str().ok().map(str::to_string)
}

fn c_string(s: String) -> CString {
    CString::new(s.replace('\0', "")).unwrap_or_default()
}

/// Starts the core (once; later calls change nothing). `data_dir` is the app's private
/// directory and `default_server_url` the built-in server. Returns 0 on success, 1 when an
/// argument is not valid UTF-8, 2 when the core cannot start.
#[no_mangle]
pub extern "C" fn dialog_start(data_dir: *const c_char, default_server_url: *const c_char, on_event: EventCallback) -> i32 {
    if STATE.get().is_some() {
        return 0;
    }
    let (Some(dir), Some(url)) = (text(data_dir), text(default_server_url)) else { return 1 };
    let Ok(runtime) = tokio::runtime::Builder::new_multi_thread().worker_threads(2).thread_name("dialog-core").enable_all().build() else { return 2 };
    // The watch has no secret store wired in: the account's data is unlocked with the password.
    // The platform is "ios" for now: servers accept a fixed list of platforms (server-rs
    // validate.rs) and the watch is not on it yet, so "watchos" would be refused at linking.
    let started = {
        let _in_runtime = runtime.enter();
        Profiles::start_with_secrets(dir.into(), url, "ios".into(), Arc::new(WatchEvents(on_event)), None)
    };
    match started {
        Ok(profiles) => {
            let _ = STATE.set(State { profiles, runtime });
            0
        }
        Err(_) => 2,
    }
}

/// Runs one command; `done` is called exactly once with the answer. `req_json` may be null or
/// empty for a command without a request.
#[no_mangle]
pub extern "C" fn dialog_invoke(cmd: *const c_char, req_json: *const c_char, ctx: *mut c_void, done: ReplyCallback) {
    let ctx = Ctx(ctx);
    let fail = |ctx: Ctx, msg: &str| done(ctx.0, false, c_string(msg.to_string()).as_ptr());
    let Some(state) = STATE.get() else { return fail(ctx, "internal: core not started") };
    let Some(cmd) = text(cmd) else { return fail(ctx, "invalid_input: command name") };
    let req = match text(req_json).filter(|s| !s.trim().is_empty()) {
        None => serde_json::Value::Null,
        Some(s) => match serde_json::from_str(&s) {
            Ok(v) => v,
            Err(e) => return fail(ctx, &format!("invalid_input: {e}")),
        },
    };
    state.runtime.spawn(async move {
        let ctx = ctx;
        let (ok, out) = match state.profiles.invoke(&cmd, req).await {
            Ok(v) => (true, v.to_string()),
            Err(e) => (false, e),
        };
        done(ctx.0, ok, c_string(out).as_ptr());
    });
}

/// The QR code of `content` as text: one line per row, '1' for a dark module and '0' for a
/// light one, without the quiet zone. Null when the text does not fit a QR code. The caller
/// frees the result with `dialog_string_free`.
#[no_mangle]
pub extern "C" fn dialog_qr(content: *const c_char) -> *mut c_char {
    let Some(content) = text(content) else { return std::ptr::null_mut() };
    let Ok(code) = qrcode::QrCode::with_error_correction_level(content.as_bytes(), qrcode::EcLevel::L) else { return std::ptr::null_mut() };
    let width = code.width();
    let mut out = String::with_capacity((width + 1) * width);
    for (i, color) in code.to_colors().into_iter().enumerate() {
        if i > 0 && i % width == 0 {
            out.push('\n');
        }
        out.push(if color == qrcode::Color::Dark { '1' } else { '0' });
    }
    c_string(out).into_raw()
}

/// Frees a string returned by this library.
#[no_mangle]
pub extern "C" fn dialog_string_free(s: *mut c_char) {
    if !s.is_null() {
        // SAFETY: the pointer came from `CString::into_raw` in this library.
        drop(unsafe { CString::from_raw(s) });
    }
}
