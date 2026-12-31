//! Generate the bounded hint detector without modifying the pinned upstream.
use std::path::PathBuf;

fn main() {
    let root = PathBuf::from(std::env::var_os("CARGO_MANIFEST_DIR").unwrap());
    let source = root.join("../vendor/hex/src/meeting/transcript/chunker.rs");
    let original = std::fs::read_to_string(&source).unwrap();
    let needle = "const CHUNK_MAX: usize = RATE * 14;";
    assert_eq!(original.matches(needle).count(), 1);
    // Only the ceiling changes. Inner docs become comments for include!.
    let bounded = original.replace(needle, "const CHUNK_MAX: usize = RATE * 8;");
    let bounded = bounded
        .lines()
        .map(|line| {
            line.strip_prefix("//!")
                .map_or_else(|| line.to_string(), |s| format!("//{s}"))
        })
        .collect::<Vec<_>>()
        .join("\n")
        + "\n";
    let output = PathBuf::from(std::env::var_os("OUT_DIR").unwrap());
    std::fs::write(output.join("hybrid_chunker.rs"), bounded).unwrap();
    println!("cargo:rerun-if-changed={}", source.display());
}
