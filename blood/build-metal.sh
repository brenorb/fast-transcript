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

if [ -n "${1:-}" ]; then
    case "$1" in
        base.en|small.en) /bin/sh "$dest/../install-model.sh" "whisper-$1" "$dest/whisper-models" ;;
        *) echo 'usage: ./build-metal.sh [base.en|small.en]' >&2; exit 1 ;;
    esac
fi
