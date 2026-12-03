#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
RUNTIME_DIR="$PROJECT_ROOT/runtime"
MODEL_FILE="$PROJECT_ROOT/models/Hy-MT2-1.8B-1.25Bit.gguf"
SOURCE_REVISION=1e411d8f5a1e23525fa3265dfb4bd76265465397
SOURCE_SHA=e7b9788ae7d41bf388ce4f89d38d372ed17aab2c2da1169f7620acb8419c8e51
mkdir -p "$PROJECT_ROOT/models" "$RUNTIME_DIR/stq-source" "$RUNTIME_DIR/bin"
if ! command -v cmake >/dev/null; then
  HOMEBREW_NO_AUTO_UPDATE=1 brew install cmake
fi
if [[ ! -f "$MODEL_FILE" ]]; then
  curl -fL --retry 2 'https://huggingface.co/tencent/Hy-MT2-1.8B-1.25Bit-GGUF/resolve/9df5c824a00a744fb0512a29c640466f4d97dfb0/Hy-MT2-1.8B-1.25Bit.gguf?download=true' -o "$MODEL_FILE.partial"
  python3 - "$MODEL_FILE.partial" <<'PY'
import hashlib,sys
from pathlib import Path
p=Path(sys.argv[1])
with p.open('rb') as stream:
    if hashlib.file_digest(stream,'sha256').hexdigest() != 'cc497fe8f033b52b3b8b00a7669e9661435432f9d4cd43f7ed24400c01507a93':
        raise SystemExit('Official model checksum mismatch')
PY
  mv "$MODEL_FILE.partial" "$MODEL_FILE"
fi
python3 "$PROJECT_ROOT/scripts/prepare-stq-model.py"
curl -fL --retry 2 "https://github.com/ggml-org/llama.cpp/archive/$SOURCE_REVISION.tar.gz" -o "$RUNTIME_DIR/stq-source.tar.gz"
python3 - "$RUNTIME_DIR/stq-source.tar.gz" "$SOURCE_SHA" <<'PY'
import hashlib,sys
with open(sys.argv[1],'rb') as stream:
    if hashlib.file_digest(stream,'sha256').hexdigest() != sys.argv[2]:
        raise SystemExit('Pinned STQ source checksum mismatch')
PY
tar -xzf "$RUNTIME_DIR/stq-source.tar.gz" --strip-components=1 -C "$RUNTIME_DIR/stq-source"
cmake -S "$RUNTIME_DIR/stq-source" -B "$RUNTIME_DIR/stq-rebuild" \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
  -DGGML_METAL=OFF -DGGML_BLAS=OFF -DLLAMA_OPENSSL=OFF \
  -DLLAMA_BUILD_TESTS=ON -DLLAMA_BUILD_SERVER=ON
cmake --build "$RUNTIME_DIR/stq-rebuild" --target llama-server test-quantize-fns -j 8
"$RUNTIME_DIR/stq-rebuild/bin/test-quantize-fns" -v > "$RUNTIME_DIR/kernel-tests.log" 2>&1
python3 "$PROJECT_ROOT/scripts/hymt-runtime.py" stop
cp "$RUNTIME_DIR/stq-rebuild/bin/llama-server" "$RUNTIME_DIR/bin/llama-server"
python3 - "$RUNTIME_DIR" "$SOURCE_REVISION" "$SOURCE_SHA" <<'PY'
import hashlib,json,sys
from pathlib import Path
root=Path(sys.argv[1])
with (root/'bin/llama-server').open('rb') as stream:
    sha=hashlib.file_digest(stream,'sha256').hexdigest()
manifest={'sourceRevision':sys.argv[2],'sourceArchiveSHA256':sys.argv[3],'binarySHA256':sha,
          'GGML_METAL':'OFF','GGML_BLAS':'OFF','BUILD_SHARED_LIBS':'OFF','LLAMA_OPENSSL':'OFF'}
(root/'build-manifest.json').write_text(json.dumps(manifest,indent=2))
PY
curl -fL 'https://huggingface.co/tencent/Hy-MT2-1.8B-1.25Bit-GGUF/resolve/9df5c824a00a744fb0512a29c640466f4d97dfb0/LICENSE.txt' -o "$PROJECT_ROOT/models/LICENSE-1.25bit.txt"
if [[ -f "$RUNTIME_DIR/model-choice.json" ]] && python3 - "$RUNTIME_DIR/model-choice.json" <<'PYPROFILE'
import json,sys
sys.exit(0 if json.load(open(sys.argv[1])).get('profile') == 'q4' else 1)
PYPROFILE
then
  Q4_FILE="$PROJECT_ROOT/models/Hy-MT2-1.8B-Q4_K_M.gguf"
  if [[ ! -f "$Q4_FILE" ]]; then
    curl -fL --retry 2 'https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF/resolve/main/Hy-MT2-1.8B-Q4_K_M.gguf?download=true' -o "$Q4_FILE.partial"
    python3 - "$Q4_FILE.partial" <<'PYQ4'
import hashlib,sys
checksum=hashlib.sha256()
with open(sys.argv[1],'rb') as stream:
    for chunk in iter(lambda:stream.read(1048576),b''): checksum.update(chunk)
if checksum.hexdigest() != 'dc5f44fcf1fa496ee7ad725982c0c8c553a4de00259b53af84c4b89fb0c06699':
    raise SystemExit('Q4 model checksum mismatch')
PYQ4
    mv "$Q4_FILE.partial" "$Q4_FILE"
  fi
fi
python3 "$PROJECT_ROOT/scripts/hymt-runtime.py" start
