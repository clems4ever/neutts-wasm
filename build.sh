#!/bin/bash
# Builds NeuTTS for the browser: downloads NeuTTS at a pinned commit, applies patches/neutts-wasm.patch,
# compiles it with Emscripten and packages everything the browser needs into $OUT.
# Run it through Docker (see Dockerfile), or directly on Debian trixie with: emscripten cmake make python3.
set -euo pipefail

NEUTTS_COMMIT=${NEUTTS_COMMIT:-dfd1c3c88297c190f69ca6b7f7b3431373a211fa}   # NeuTTS 2.1.0
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$HERE/work}
OUT=${OUT:-$HERE/dist}
JOBS=${JOBS:-$(nproc)}

# 1. NeuTTS source
SRC=$WORK/neutts
if [ ! -d "$SRC" ]; then
  mkdir -p "$WORK"
  curl -fsSL "https://codeload.github.com/neuphonic/neutts/tar.gz/$NEUTTS_COMMIT" | tar -xz -C "$WORK"
  mv "$WORK/neutts-$NEUTTS_COMMIT" "$SRC"
  (cd "$SRC" && patch -p1 < "$HERE/patches/neutts-wasm.patch")
fi

# 2. The runtime, as static WebAssembly libraries (SIMD, threads, wasm exceptions). Telemetry compiled out.
B=$SRC/runtime/build-wasm
F="-msimd128 -fwasm-exceptions -pthread"
emcmake cmake -S "$SRC/runtime" -B "$B" -DCMAKE_BUILD_TYPE=Release -DEMSCRIPTEN_SYSTEM_PROCESSOR=wasm32 \
  -DCMAKE_C_FLAGS="$F" -DCMAKE_CXX_FLAGS="$F" \
  -DCMAKE_EXE_LINKER_FLAGS="-fwasm-exceptions -pthread -sNODERAWFS=1 -sALLOW_MEMORY_GROWTH=1 -sMAXIMUM_MEMORY=4GB -sSTACK_SIZE=8MB -sPTHREAD_POOL_SIZE=8" \
  -DNEUTTS_JAPANESE=OFF -DNEUTTS_CHINESE=OFF -DNEUTTS_CLI=ON \
  -DNEUTTS_TELEMETRY_URL= -DNEUTTS_TELEMETRY_DEFAULT=0 -DGGML_NATIVE=OFF
cmake --build "$B" -j"$JOBS"

# 3. Link the JavaScript API (web/neutts_web.c) with the runtime's libraries
rm -rf "$OUT" && mkdir -p "$OUT"
LIBS=$(python3 -c 'import sys,shlex,os; b=sys.argv[1]; print(" ".join(a if a.startswith("-") else os.path.join(b,a) for a in shlex.split(open(os.path.join(b,"CMakeFiles/neutts-cli.dir/linkLibs.rsp")).read())))' "$B")
EXPORTS='["_malloc","_free","_web_last_error","_web_version","_web_open","_web_voice_open","_web_voice_close","_web_synth","_web_audio_samples","_web_audio_count","_web_audio_cut_short","_web_audio_free","_web_voice_create"]'
# shellcheck disable=SC2086
em++ -O3 -msimd128 -fwasm-exceptions -pthread -I "$SRC/runtime/include" \
  "$HERE/web/neutts_web.c" $LIBS -o "$OUT/neutts-web.js" \
  -sMODULARIZE=1 -sEXPORT_NAME=createNeuTTS -sENVIRONMENT=web,worker \
  -sINITIAL_MEMORY=256MB -sALLOW_MEMORY_GROWTH=1 -sMAXIMUM_MEMORY=4GB -sSTACK_SIZE=8MB \
  -sPTHREAD_POOL_SIZE=8 -sFORCE_FILESYSTEM=1 \
  -sEXPORTED_FUNCTIONS="$EXPORTS" \
  -sEXPORTED_RUNTIME_METHODS='["FS","ccall","cwrap","UTF8ToString","stringToUTF8","lengthBytesUTF8","HEAPF32","HEAPU8"]' \
  -Wl,--gc-sections

# 4. Package: worker, demo page, text front-end data, built-in voices, licences
cp "$HERE/web/neutts-worker.js" "$HERE/web/index.html" "$HERE/web/serve.py" "$OUT/"
cp -r "$B/neutts-data" "$OUT/neutts-data"
mkdir -p "$OUT/voices" "$OUT/models"
python3 - "$SRC" "$OUT" <<'EOF'
import json, os, shutil, sys
src, out = sys.argv[1:]
data = sorted(os.path.relpath(os.path.join(d, f), f"{out}/neutts-data")
              for d, _, fs in os.walk(f"{out}/neutts-data") for f in fs)
voices = json.load(open(f"{src}/neutts/voices/voices.json"))
keep = []
for name, v in voices.items():
    if v["language"] in ("ja", "zh"):      # built without the Japanese and Chinese front-ends
        continue
    shutil.copy(f"{src}/neutts/voices/{name}.mtv", f"{out}/voices/{name}.mtv")
    keep.append({"name": name, "lang": v["language"], "transcript": v["transcript"]})
json.dump({"data": data, "voices": keep}, open(f"{out}/manifest.json", "w"), indent=1, ensure_ascii=False)
EOF
cp "$SRC/runtime/LICENSE" "$OUT/LICENSE-NEUTTS"
cp "$SRC/runtime/THIRD_PARTY_NOTICES.md" "$OUT/THIRD_PARTY_NOTICES.md"
cp "$HERE/LICENSE" "$OUT/LICENSE"
printf 'Put neutts-backbone-q8_0.gguf and neutts-decoder-q8_0.gguf from https://huggingface.co/neuphonic/neutts-mini-1 here.\n' > "$OUT/models/README.txt"
ls -la "$OUT"
