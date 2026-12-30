#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ -x ../target/blood-toolchain/blood ]; then
    export PATH="$PWD/../target/blood-toolchain:$PATH"
fi
mkdir -p build/lib
cp model.sh install-model.sh build/
cp ../src/python_worker.py ultra_lanes.py ultra.metal build/
c++ -mmacosx-version-min=15.0 -O3 -std=c++17 -fobjc-arc -dynamiclib ultra.mm \
    -framework Foundation -framework Metal -o build/lib/libultra.dylib
ort=build/onnxruntime-osx-arm64-1.24.2
if [ ! -f "$ort/include/onnxruntime_cxx_api.h" ]; then
    curl --fail --location --retry 3 -o build/ort.tgz https://github.com/microsoft/onnxruntime/releases/download/v1.24.2/onnxruntime-osx-arm64-1.24.2.tgz
    echo '0af4fa503e8ea285245b47ee42d0a7461b8156a81270857da0c1d4ecf858abde  build/ort.tgz' | shasum -a 256 -c -
    tar -xzf build/ort.tgz -C build
fi
cp -P "$ort"/lib/libonnxruntime.1.24.2.dylib build/lib/
c++ -mmacosx-version-min=15.0 -O3 -std=c++17 -I"$ort/include" -c tensors.cpp -o build/tensors.o
ar rcs build/lib/libtensors.a build/tensors.o
blood build --release -o build/fscript
if [ "${1:-}" = "--with-platform" ]; then
    cargo build --locked --release --manifest-path ../Cargo.toml --bin fscript
    cp "${CARGO_TARGET_DIR:-../target}/release/fscript" build/fscript-platform
fi
