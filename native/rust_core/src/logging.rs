//! Minimal JSON-lines logging for the pm-audio probe.
//!
//! Every line is one JSON object with an `event` key plus fields. Logs only ever
//! contain file names, never full personal paths.

use std::path::Path;

use serde_json::{Map, Value};

/// File name only (never the directory) for logs and error messages.
pub fn display_name(path: &Path) -> String {
    path.file_name()
        .and_then(|name| name.to_str())
        .map(|name| name.to_string())
        .unwrap_or_else(|| "<unnamed>".to_string())
}

/// Print one JSON object per line: `{"event": event, ...fields}`.
///
/// Stdout is line-buffered by Rust, so each event is flushed on its newline.
pub fn event(event: &str, fields: Value) {
    let mut map = Map::new();
    map.insert("event".to_string(), Value::String(event.to_string()));
    if let Value::Object(fields) = fields {
        for (key, value) in fields {
            map.insert(key, value);
        }
    }
    // Do not panic when stdin/stdout are absent (e.g. a Windows GUI host).
    use std::io::Write as _;
    let line = Value::Object(map).to_string();
    let stdout = std::io::stdout();
    let mut lock = stdout.lock();
    let _ = writeln!(lock, "{line}");
    let _ = lock.flush();
}

/// Round a float to a fixed number of decimals to keep logs stable and readable.
pub fn round(value: f64, decimals: i32) -> f64 {
    let factor = 10f64.powi(decimals);
    (value * factor).round() / factor
}
