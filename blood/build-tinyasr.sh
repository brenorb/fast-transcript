#!/bin/sh
# Only the Rust sources are needed. Avoid cloning every language pack.
set -eu
cd "$(dirname "$0")"
rev=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
repo=build/tinyasr
if [ ! -d "$repo/.git" ]; then
    git init -q "$repo"
    git -C "$repo" remote add origin https://github.com/dkaraush/tinyasr.git
    git -C "$repo" sparse-checkout set src
fi
if ! git -C "$repo" cat-file -e "$rev^{commit}" 2>/dev/null; then
    git -C "$repo" fetch --filter=blob:none --depth=1 origin "$rev"
fi
git -C "$repo" checkout -q --detach "$rev"
git -C "$repo" diff --exit-code "$rev" -- src Cargo.toml
cargo build --manifest-path tiny-worker/Cargo.toml --target-dir build/tiny-target --release --locked
cp build/tiny-target/release/fscript-tinyasr build/
cp "$repo/LICENSE" build/tinyasr-LICENSE
