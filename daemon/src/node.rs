//! The one way the daemon writes hardware.
//!
//! A write is verified: the node is read back and the caller is told what the
//! kernel actually holds. A node that refuses the value is an error, not a
//! silent success, because the app reports what really happened.

use std::fs;
use std::io::Write;
use std::path::Path;

/// Write `value` to `path` and return what the node reads back.
pub fn write(path: &Path, value: &str) -> Result<String, String> {
    let mut file = fs::OpenOptions::new()
        .write(true)
        .open(path)
        .map_err(|error| format!("{}: {error}", path.display()))?;
    file.write_all(value.as_bytes())
        .map_err(|error| format!("{}: {error}", path.display()))?;
    read(path)
}

/// Read a node as trimmed text.
pub fn read(path: &Path) -> Result<String, String> {
    fs::read_to_string(path)
        .map(|text| text.trim().to_string())
        .map_err(|error| format!("{}: {error}", path.display()))
}

/// Read a numeric node.
pub fn read_number(path: &Path) -> Result<i64, String> {
    read(path)?
        .parse()
        .map_err(|_| format!("{}: not a number", path.display()))
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_write_reads_back_what_the_node_holds() {
        let dir = std::env::temp_dir().join(format!("dash-node-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let node = dir.join("scaling_min_freq");
        std::fs::write(&node, "500000\n").unwrap();
        let readback = super::write(&node, "1000000\n").unwrap();
        assert_eq!(readback, "1000000");
        assert_eq!(super::read_number(&node).unwrap(), 1_000_000);
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_missing_node_is_an_error_naming_the_path() {
        let error = super::write(std::path::Path::new("/nonexistent/dash/node"), "1").unwrap_err();
        assert!(error.contains("/nonexistent/dash/node"), "{error}");
    }
}
