#!/usr/bin/env python3
"""Start/stop only this POC's loopback inference runtime; no login auto-start."""
import json
import hashlib
import secrets
from pathlib import Path
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
RUNTIME = ROOT / "runtime"
MODEL = ROOT / "models/Hy-MT2-1.8B-1.25Bit-STQ43.gguf"
ALIAS = "hy-mt2-1.8b-1.25bit"
BASE = "http://127.0.0.1:18089"
PID_FILE = RUNTIME / "hymt.pid"
KEY_FILE = RUNTIME / "hymt.key"
CLIENT_DIRECTORY = Path.home() / "Library/Containers/com.stanley.OfflineTranslatorPOC/Data/Documents"
SOURCE_REVISION = "1e411d8f5a1e23525fa3265dfb4bd76265465397"
SOURCE_ARCHIVE_SHA = "e7b9788ae7d41bf388ce4f89d38d372ed17aab2c2da1169f7620acb8419c8e51"
MODEL_SHA = "e482a38ceaaf8420573483c96ddc8449922b5f5de6a8023b70316e65d41e6de7"


PROFILES = {
    "light": {"filename": "Hy-MT2-1.8B-1.25Bit-STQ43.gguf", "alias": ALIAS, "sha": MODEL_SHA, "bytes": 461860800, "officialSHA": "cc497fe8f033b52b3b8b00a7669e9661435432f9d4cd43f7ed24400c01507a93"},
    "q4": {"filename": "Hy-MT2-1.8B-Q4_K_M.gguf", "alias": "hy-mt2-1.8b-q4", "sha": "dc5f44fcf1fa496ee7ad725982c0c8c553a4de00259b53af84c4b89fb0c06699", "bytes": 1133080448, "officialSHA": "dc5f44fcf1fa496ee7ad725982c0c8c553a4de00259b53af84c4b89fb0c06699"},
}
CHOICE_FILE = RUNTIME / "model-choice.json"
CHOICE = json.loads(CHOICE_FILE.read_text())["profile"] if CHOICE_FILE.exists() else "light"
PROFILE = PROFILES[CHOICE]
MODEL = ROOT / "models" / PROFILE["filename"]
ALIAS = PROFILE["alias"]
MODEL_SHA = PROFILE["sha"]
MODEL_BYTES = PROFILE["bytes"]


def digest(path):
    with path.open("rb") as stream:
        checksum = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1_048_576), b""):
            checksum.update(chunk)
        return checksum.hexdigest()


def get_json(route):
    request = urllib.request.Request(BASE + route)
    if KEY_FILE.exists():
        request.add_header("Authorization", "Bearer " + KEY_FILE.read_text().strip())
    with urllib.request.urlopen(request, timeout=2) as response:
        return json.load(response)


def owned_pid():
    if not PID_FILE.exists():
        return None
    try:
        pid = int(PID_FILE.read_text())
    except (ValueError, OSError):
        return None
    if pid <= 0:
        return None
    result = subprocess.run(["ps", "-p", str(pid), "-o", "command="], capture_output=True, text=True)
    if result.returncode == 0 and any(str(ROOT / "models" / profile["filename"]) in result.stdout and profile["alias"] in result.stdout for profile in PROFILES.values()):
        return pid
    return None


def process_identity(pid):
    return subprocess.check_output(["ps", "-p", str(pid), "-o", "lstart="], text=True).strip()


def sync_client(key, provenance):
    CLIENT_DIRECTORY.mkdir(parents=True, exist_ok=True)
    for name, contents in [("hymt-runtime.key", key), ("hymt-runtime.json", json.dumps(provenance, indent=2))]:
        path = CLIENT_DIRECTORY / name
        temporary = path.with_suffix(".tmp")
        temporary.write_text(contents)
        temporary.chmod(0o600)
        temporary.replace(path)


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else "status"
    if command == "switch":
        target = sys.argv[2] if len(sys.argv) > 2 else ""
        if target not in PROFILES:
            raise RuntimeError("Unsupported model profile")
        profile = PROFILES[target]
        weights = ROOT / "models" / profile["filename"]
        if not weights.is_file() or weights.stat().st_size != profile["bytes"] or digest(weights) != profile["sha"]:
            raise RuntimeError("Selected model is missing or failed checksum verification; current service was not stopped")
        if target == CHOICE:
            subprocess.run([sys.executable, str(Path(__file__).resolve()), "start"], check=True)
            return
        subprocess.run([sys.executable, str(Path(__file__).resolve()), "stop"], check=True)
        RUNTIME.mkdir(exist_ok=True)
        temporary = CHOICE_FILE.with_suffix(".tmp")
        temporary.write_text(json.dumps({"profile": target}))
        temporary.replace(CHOICE_FILE)
        try:
            subprocess.run([sys.executable, str(Path(__file__).resolve()), "start"], check=True)
        except subprocess.CalledProcessError:
            subprocess.run([sys.executable, str(Path(__file__).resolve()), "stop"], check=True)
            temporary.write_text(json.dumps({"profile": CHOICE}))
            temporary.replace(CHOICE_FILE)
            subprocess.run([sys.executable, str(Path(__file__).resolve()), "start"], check=True)
            raise RuntimeError("Model switch failed; previous profile restored")
        return
    if command == "stop":
        pid = owned_pid()
        if pid:
            import os
            os.kill(pid, signal.SIGTERM)
            deadline = time.monotonic() + 10
            while owned_pid() == pid and time.monotonic() < deadline:
                time.sleep(0.1)
            if owned_pid() == pid:
                raise RuntimeError("Runtime did not stop within 10 seconds")
            print(f"Stopped POC runtime PID {pid}")
        else:
            print("POC runtime is not running; no process was stopped")
        return
    if command not in ("start", "status"):
        raise RuntimeError("Usage: hymt-runtime.py start|status|stop")
    binary = ROOT / "runtime/bin/llama-server"
    if not binary.is_file() or not MODEL.is_file():
        raise RuntimeError(f"Install the verified runtime and selected model {MODEL.name} first (see README)")
    if MODEL.stat().st_size != MODEL_BYTES or digest(MODEL) != MODEL_SHA:
        raise RuntimeError("Model checksum mismatch; refusing to load the selected model")
    manifest = json.loads((RUNTIME / "build-manifest.json").read_text())
    if manifest.get("sourceRevision") != SOURCE_REVISION or manifest.get("sourceArchiveSHA256") != SOURCE_ARCHIVE_SHA:
        raise RuntimeError("Runtime source revision does not match the pinned STQ implementation")
    if digest(binary) != manifest["binarySHA256"] or manifest["GGML_METAL"] != "OFF":
        raise RuntimeError("Runtime does not match the verified CPU build manifest")
    provenance = {"officialModelSHA256": PROFILE["officialSHA"],
                  "loadedModelSHA256": MODEL_SHA, "runtimeSourceRevision": manifest["sourceRevision"],
                  "runtimeBinarySHA256": manifest["binarySHA256"], "backend": "CPU-only build (ARM NEON STQ)",
                  "modelBytes": str(MODEL_BYTES), "contextTokens": "8192", "promptKVCache": "disabled", "modelAlias": ALIAS}
    try:
        models = get_json("/v1/models")
        ready = get_json("/health").get("status") == "ok"
        if ready and any(model.get("id") == ALIAS for model in models["data"]):
            if owned_pid() is None:
                raise RuntimeError("Unowned service on port 18089; refusing to reuse it")
            pid = owned_pid()
            record = json.loads((RUNTIME / "startup.json").read_text())
            if record.get("pid") != pid or record.get("processStartIdentity") != process_identity(pid) or record.get("provenance") != provenance:
                raise RuntimeError("Running process does not match verified startup artifacts; stop then start the runtime")
            sync_client(KEY_FILE.read_text().strip(), provenance)
            print(f"READY {ALIAS} at {BASE}, PID {pid}")
            return
        raise RuntimeError("Port 18089 is occupied by a different or unavailable model")
    except (urllib.error.URLError, TimeoutError, ConnectionError):
        if command == "status":
            raise RuntimeError("POC runtime is not ready")
    RUNTIME.mkdir(exist_ok=True)
    key = secrets.token_urlsafe(32)
    KEY_FILE.write_text(key)
    KEY_FILE.chmod(0o600)
    sync_client(key, provenance)
    start = time.monotonic()
    with (RUNTIME / "hymt-server.log").open("w") as log:
        process = subprocess.Popen([
            str(binary), "-m", str(MODEL), "--alias", ALIAS,
            "--host", "127.0.0.1", "--port", "18089", "-ngl", "0",
            "-c", "8192", "-np", "1", "--jinja", "--no-ui", "--offline",
            "--cors-origins", "http://127.0.0.1:18089", "--no-cors-credentials",
            "--api-key-file", str(KEY_FILE),
        ], stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True)
    PID_FILE.write_text(str(process.pid))
    while time.monotonic() - start < 120:
        if process.poll() is not None:
            raise RuntimeError(f"Runtime exited {process.returncode}; inspect runtime/hymt-server.log")
        try:
            if get_json("/health").get("status") == "ok":
                models = get_json("/v1/models")
                if not any(model.get("id") == ALIAS for model in models["data"]):
                    raise RuntimeError("Ready endpoint is serving the wrong model")
                record = {"provenance": provenance, "model": ALIAS, "pid": process.pid, "processStartIdentity": process_identity(process.pid), "processStartToReadyMilliseconds": (time.monotonic() - start) * 1000,
                          "modelPath": str(MODEL), "contextTokens": 8192, "parallelSlots": 1,
                          "gpuLayersRequested": 0, "backend": "ARM CPU (STQ/NEON)", "note": "Fresh process startup; OS file cache may be warm. Does not measure power-on cold start."}
                (RUNTIME / "startup.json").write_text(json.dumps(record, indent=2))
                print(json.dumps(record, indent=2))
                return
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            pass
        time.sleep(0.2)
    process.terminate()
    raise RuntimeError("Runtime did not become ready within 120 seconds")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"ERROR: {error}", file=sys.stderr)
        sys.exit(1)
