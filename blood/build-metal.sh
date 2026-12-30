#!/bin/sh
# Optional Metal helper. The normal build has no Whisper dependency.
set -eu
cd "$(dirname "$0")"
if [ -x ../target/blood-toolchain/blood ]; then
    export PATH="$PWD/../target/blood-toolchain:$PATH"
fi
rev=504c2b633eeab9fbd8d55aac74b3d63343b93179
mkdir -p build
dest="$PWD/build"
repo=${WHISPER_BLOOD_SOURCE:-"$dest/whisper.blood"}
if [ ! -d "$repo" ]; then
    git clone --no-checkout https://github.com/Heman10x-NGU/whisper.blood.git "$repo"
fi
stage="$dest/metal-$rev"
mkdir -p "$stage"
git -C "$repo" archive "$rev" src LICENSE THIRD_PARTY.md > "$stage/source.tar"
tar -xf "$stage/source.tar" -C "$stage"
cp metal_main.blood.in "$stage/src/main.blood"
cp "$stage/LICENSE" "$dest/whisper-LICENSE"
cp "$stage/THIRD_PARTY.md" "$dest/whisper-THIRD_PARTY.md"
cd "$stage/src"
blood check
blood build --release -o "$dest/fscript-metal"

# Download only when a model was explicitly requested at setup.
case "${1:-}" in
    "") exit 0 ;;
    base.en) sha=a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002 ;;
    small.en) sha=c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d ;;
    *) echo 'usage: ./build-metal.sh [base.en|small.en]' >&2; exit 1 ;;
esac
mkdir -p "$dest/whisper-models"
file="ggml-$1.bin"
target="$dest/whisper-models/$file"
if [ ! -f "$target" ]; then
    curl -fL --retry 3 -o "$stage/$file" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$file"
    echo "$sha  $stage/$file" | shasum -a 256 -c -
    mv "$stage/$file" "$target"
else
    echo "$sha  $target" | shasum -a 256 -c -
fi
