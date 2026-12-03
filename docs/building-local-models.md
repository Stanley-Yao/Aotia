# Building the optional local-model bundle

The default source-only build can use Apple Translation with `AOTIA_APPLE_ONLY=YES`. A full Hy-MT2 build needs a separately downloaded model and a compiled STQ-compatible runtime. Do not use an arbitrary llama.cpp binary: this compact GGUF requires the pinned STQ implementation.

Prerequisites: Apple Silicon, macOS/Xcode 26+, Python 3.11+, CMake and a C/C++ compiler. Run from the repository root. Review upstream model/runtime licenses before redistributing them.

## 1. Obtain and verify the compact model

```sh
mkdir -p models runtime/source docs/releases
curl -fL --retry 2 'https://huggingface.co/tencent/Hy-MT2-1.8B-1.25Bit-GGUF/resolve/9df5c824a00a744fb0512a29c640466f4d97dfb0/Hy-MT2-1.8B-1.25Bit.gguf?download=true' -o models/Hy-MT2-1.8B-1.25Bit.gguf
python3 scripts/prepare-stq-model.py
```

The conversion script verifies the original SHA-256 `cc497fe8f033b52b3b8b00a7669e9661435432f9d4cd43f7ed24400c01507a93`, exact size and structure before producing the compatible header. It preserves the original and checks unchanged weight data. The compatible file is 461,860,800 bytes (~440.5 MiB); this is disk size, not RAM use.

## 2. Compile the pinned CPU runtime

```sh
curl -fL --retry 2 https://github.com/ggml-org/llama.cpp/archive/1e411d8f5a1e23525fa3265dfb4bd76265465397.tar.gz -o runtime/source.tar.gz
printf '%s  %s\n' e7b9788ae7d41bf388ce4f89d38d372ed17aab2c2da1169f7620acb8419c8e51 runtime/source.tar.gz | shasum -a 256 -c -
tar -xzf runtime/source.tar.gz --strip-components=1 -C runtime/source
cmake -S runtime/source -B runtime/release-macos26 \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DBUILD_SHARED_LIBS=OFF \
  -DGGML_METAL=OFF -DGGML_BLAS=OFF -DLLAMA_OPENSSL=OFF \
  -DLLAMA_BUILD_TESTS=ON -DLLAMA_BUILD_SERVER=ON
cmake --build runtime/release-macos26 --target llama-server test-quantize-fns -j 8
runtime/release-macos26/bin/test-quantize-fns
```

Stop on any failed checksum/build/test. The following records the hash of **your** compiled helper; do not copy someone else's build-record hash and assume compiler output is identical.

```sh
python3 - <<'PYRECORD'
import hashlib, json
from pathlib import Path
binary = Path('runtime/release-macos26/bin/llama-server')
record = {
    'sourceRevision': '1e411d8f5a1e23525fa3265dfb4bd76265465397',
    'sourceArchiveSHA256': 'e7b9788ae7d41bf388ce4f89d38d372ed17aab2c2da1169f7620acb8419c8e51',
    'unsignedBinarySHA256': hashlib.sha256(binary.read_bytes()).hexdigest(),
    'GGML_METAL': 'OFF', 'minimumSystemVersion': '26.0', 'architecture': 'arm64'
}
Path('docs/releases/runtime-build.json').write_text(json.dumps(record, indent=2) + '\n')
PYRECORD
```

## 3. Package your build

```sh
xcodebuild -project OfflineTranslatorPOC.xcodeproj \
  -scheme OfflineTranslatorPOC -configuration Release \
  -derivedDataPath build AOTIA_APPLE_ONLY=NO CODE_SIGNING_ALLOWED=NO build
```

For distribution, use your own signing identity, updater feed/key, bundle ID and service endpoints. Signing the app does not notarize it. `scripts/package-runtime.sh` validates model/helper hashes and packages the helper, model, notices and manifest. The installed app runs its helper directly without Python; Python is only a developer preparation tool.

The optional Q4 model downloads through the app with size/hash verification. A downloaded file or manually imported GGUF does not imply an arbitrary model architecture is supported. Model changes should be tested separately from program updates.

`install-hymt.sh` and `hymt-runtime.py` are legacy standalone developer tools. They start a separate local server and do not prepare the native app bundle above; do not run them concurrently with the installed app.
