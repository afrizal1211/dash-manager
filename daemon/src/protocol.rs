//! The line protocol between the app and the daemon.
//!
//! One request per line, one answer per line. A request is a verb and a
//! target, exactly like the ones the app sends:
//!
//! ```text
//! GET gpu
//! SET dwell 3
//! SET cpu.range 7 1000000 2500000
//! SET app.profile {"user":0,"package":"com.game","profile":...}}
//! ACTION service.disable
//! ```
//!
//! An answer is `OK <json>` or `ERR <message>`.

use serde_json::Value;

/// Protocol revision. The app refuses a daemon it does not speak to.
pub const VERSION: &str = "1";

/// Control socket: an abstract Unix socket (`@dash-manager-dashd`).
///
/// An abstract name has no filesystem entry, so the app's UID does not need
/// permission on a directory; the daemon's SO_PEERCRED check is the only gate.
pub const SOCKET_NAME: &str = "dash-manager-dashd";

/// Reverse socket the daemon opens back to the app.
pub const REVERSE_SOCKET_NAME: &str = "dashd-reverse";

/// Parse one request line into a verb and its arguments.
pub fn parse(line: &str) -> Result<(&str, &str), String> {
    let line = line.trim();
    let (verb, rest) = line.split_once(' ').unwrap_or((line, ""));
    let verb = match verb {
        "GET" | "SET" | "ACTION" => verb,
        "" => return Err("empty request".into()),
        other => return Err(format!("unknown verb {other}")),
    };
    Ok((verb, rest.trim()))
}

/// Render a successful answer.
pub fn ok(value: Value) -> String {
    format!("OK {value}")
}

/// Render a failed answer.
pub fn err(message: &str) -> String {
    format!("ERR {message}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn splits_a_request_into_verb_and_arguments() {
        assert_eq!(parse("GET gpu").unwrap(), ("GET", "gpu"));
        assert_eq!(parse("  SET dwell 3 ").unwrap(), ("SET", "dwell 3"));
        assert_eq!(
            parse("ACTION service.disable").unwrap(),
            ("ACTION", "service.disable")
        );
    }

    #[test]
    fn rejects_an_unknown_verb_or_an_empty_line() {
        assert!(parse("PUT gpu").is_err());
        assert!(parse("   ").is_err());
    }

    #[test]
    fn answers_are_prefixed() {
        assert_eq!(ok(serde_json::json!({"hz": 1612})), r#"OK {"hz":1612}"#);
        assert_eq!(err("bad range"), "ERR bad range");
    }
}
