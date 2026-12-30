#!/bin/sh
# Each asset is verified before replacing an existing file. Stage on the same volume.
set -eu
model=$1
dir=$2
mkdir -p "$dir"
stage=$(mktemp -d "$dir/.install.XXXXXXXX")
trap 'rm -f "$stage/download" "$stage/asset"; rmdir "$stage"' EXIT
verify() {
    echo "$1  $2" | shasum -a 256 -c - >/dev/null 2>&1
}
fetch() {
    name=$1
    url=$2
    sha=$3
    if [ -f "$dir/$name" ] && verify "$sha" "$dir/$name"; then return; fi
    curl --disable -fsSL --proto '=https' --retry 3 --connect-timeout 20 -o "$stage/download" "$url"
    if [ "$#" -eq 4 ]; then
        verify "$4" "$stage/download" || { echo "Bad checksum for $name.gz" >&2; exit 1; }
        gzip -dc "$stage/download" > "$stage/asset"
    else
        mv "$stage/download" "$stage/asset"
    fi
    verify "$sha" "$stage/asset" || { echo "Bad checksum for $name" >&2; exit 1; }
    mv -f "$stage/asset" "$dir/$name"
}

case "$model" in
    tinyasr-en|tinyasr-pt|tinyasr-es|tinyasr-it)
        base=https://raw.githubusercontent.com/dkaraush/tinyasr/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models
        fetch en-es-it-pt.tzf "$base/en-es-it-pt.tzf.gz" \
            93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3 \
            7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20
        fetch silero_vad.onnx "$base/silero_vad.onnx.gz" \
            f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31 \
            4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13
        ;;
    whisper-base.en|whisper-small.en)
        name="ggml-${model#whisper-}.bin"
        case "$model" in
            whisper-base.en) sha=a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002 ;;
            whisper-small.en) sha=c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d ;;
        esac
        fetch "$name" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$name" "$sha"
        ;;
    *) echo "Unknown download: $model" >&2; exit 1 ;;
esac
