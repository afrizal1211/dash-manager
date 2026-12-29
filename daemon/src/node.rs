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

/// Read the leading number of a node.
///
/// The GED nodes answer with a number followed by driver bookkeeping
/// (`51 43436548023389:pid:1426 ori:51 value:51 ...`), so only the first
/// token is the value.
pub fn read_first_number(path: &Path) -> Result<i64, String> {
    let text = read(path)?;
    text.split_whitespace()
        .next()
        .and_then(|token| token.parse().ok())
        .ok_or_else(|| format!("{}: no leading number", path.display()))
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
    fn the_leading_number_of_a_driver_line_is_read() {
        let dir = std::env::temp_dir().join(format!("dash-ged-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let node = dir.join("custom_boost_gpu_freq");
        std::fs::write(
            &node,
            "51 43436548023389:pid:1426 ori:51 value:51 user_id:2\n",
        )
        .unwrap();
        assert_eq!(super::read_first_number(&node).unwrap(), 51);
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_missing_node_is_an_error_naming_the_path() {
        let error = super::write(std::path::Path::new("/nonexistent/dash/node"), "1").unwrap_err();
        assert!(error.contains("/nonexistent/dash/node"), "{error}");
    }
}
