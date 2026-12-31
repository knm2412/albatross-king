#!/bin/bash
# Builds the browser version into web/site. TC: an unpacked swift.org toolchain, SDK: its wasm SDK (WASI.sdk's folder).
set -e; cd "$(dirname "$0")"; : "${TC:?folder with usr/bin/swiftc}" "${SDK:?wasm32-unknown-wasip1 folder}"
G="${TMPDIR:-/tmp}/ak-web"; rm -rf "$G"; python3 gen.py "$G"
"$TC/usr/bin/swiftc" -target wasm32-unknown-wasip1 -sdk "$SDK/WASI.sdk" -resource-dir "$SDK/swift.xctoolchain/usr/lib/swift_static" -static-stdlib -swift-version 5 -O -wmo -parse-as-library -module-name Golf -Xclang-linker -mexec-model=reactor -Xclang-linker -resource-dir -Xclang-linker "$SDK/swift.xctoolchain/usr/lib/swift_static/clang" -Xlinker -s -Xlinker -z -Xlinker stack-size=4194304 "$G"/*.swift -o "$G/golf.wasm"
gzip -9nc "$G/golf.wasm" > site/data/golf.bin; ls -la "$G/golf.wasm" site/data/golf.bin
