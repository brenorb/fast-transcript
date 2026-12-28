#!/bin/sh
# Provision the same weights as the Rust release. Only the known bundle is extracted.
set -eu
dir="${FSCRIPT_MODEL_DIR:-$HOME/Library/Application Support/fast-transcript/models/parakeet-tdt-0.6b-v3-int8}"
archive="${FSCRIPT_MODEL_PACKAGE:-$HOME/Library/Caches/fast-transcript/parakeet-v3-int8.tar.gz}"
parent=$(dirname "$dir")
mkdir -p "$parent"
stage=$(mktemp -d "$parent/.parakeet.XXXXXXXX")
cleanup() {
    # Only files created under our unique staging directory.
    if [ -f "$stage/model.tgz" ]; then unlink "$stage/model.tgz"; fi
    rmdir "$stage" 2>/dev/null || true
}
trap cleanup EXIT
if [ ! -f "$archive" ]; then
    archive="$stage/model.tgz"
    curl -fL --retry 3 -o "$archive" 'https://huggingface.co/brenorb/parakeet-tdt-0.6b-v3-int8-onnx-bundle/resolve/main/parakeet-v3-int8.tar.gz?download=1'
fi
digest=$(shasum -a 256 "$archive" | cut -d ' ' -f 1)
test "$digest" = 43d37191602727524a7d8c6da0eef11c4ba24320f5b4730f1a2497befc2efa77 || { echo "Unexpected model package checksum" >&2; exit 1; }
tar -xzf "$archive" -C "$stage"
if [ ! -d "$dir" ]; then
    mv "$stage/parakeet-tdt-0.6b-v3-int8" "$dir"
fi
for file in encoder-model.int8.onnx decoder_joint-model.int8.onnx nemo128.onnx vocab.txt; do
    test -s "$dir/$file" || { echo "Missing $dir/$file" >&2; exit 1; }
done
