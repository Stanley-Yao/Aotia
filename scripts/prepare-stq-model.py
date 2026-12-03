#!/usr/bin/env python3
"""Repair old STQ enum IDs in a derived GGUF header; preserve official payload."""
import hashlib
import json
import math
from pathlib import Path
import shutil
import struct

ROOT = Path(__file__).resolve().parent.parent
ORIGINAL = ROOT / "models/Hy-MT2-1.8B-1.25Bit.gguf"
DERIVED = ROOT / "models/Hy-MT2-1.8B-1.25Bit-STQ43.gguf"
OFFICIAL_SHA = "cc497fe8f033b52b3b8b00a7669e9661435432f9d4cd43f7ed24400c01507a93"


def digest(path, offset=0):
    with path.open("rb") as stream:
        stream.seek(offset)
        return hashlib.file_digest(stream, "sha256").hexdigest()


def main():
    if digest(ORIGINAL) != OFFICIAL_SHA or ORIGINAL.stat().st_size != 461860800:
        raise ValueError("Original model does not match the pinned official artifact")
    patches = []
    with ORIGINAL.open("rb") as stream:
        def read(fmt):
            return struct.unpack("<" + fmt, stream.read(struct.calcsize("<" + fmt)))[0]
        def string():
            return stream.read(read("Q")).decode()
        def skip(kind):
            if kind == 8:
                stream.seek(read("Q"), 1)
            elif kind == 9:
                item_type, count = read("I"), read("Q")
                for _ in range(count):
                    skip(item_type)
            else:
                stream.seek({0:1, 1:1, 2:2, 3:2, 4:4, 5:4, 6:4, 7:1, 10:8, 11:8, 12:8}[kind], 1)
        assert stream.read(4) == b"GGUF" and read("I") == 3
        tensor_count, metadata_count = read("Q"), read("Q")
        assert tensor_count == 354
        alignment = 32
        for _ in range(metadata_count):
            key, kind = string(), read("I")
            if key == "general.file_type":
                assert kind == 4
                position = stream.tell()
                assert read("I") == 41
                patches.append((position, 42))
            elif key == "general.alignment":
                alignment = read("I")
            else:
                skip(kind)
        tensors = []
        for _ in range(tensor_count):
            name = string()
            dimensions = [read("Q") for _ in range(read("I"))]
            position, kind = stream.tell(), read("I")
            offset = read("Q")
            assert kind in (0, 14, 42), f"Unexpected type {kind} in {name}"
            if kind == 42:
                patches.append((position, 43))
            size = math.prod(dimensions) * 4 if kind == 0 else math.prod(dimensions) // 256 * (210 if kind == 14 else 42)
            tensors.append((name, offset, size))
        data_start = (stream.tell() + alignment - 1) // alignment * alignment
    assert len(patches) == 225, "Exactly 224 tensor types plus one metadata value must change"
    expected = 0
    for name, offset, size in tensors:
        assert offset == expected, f"Unexpected tensor layout: {name}"
        expected = (offset + size + alignment - 1) // alignment * alignment
    assert data_start + expected == ORIGINAL.stat().st_size
    shutil.copyfile(ORIGINAL, DERIVED)
    with DERIVED.open("r+b") as stream:
        for position, value in patches:
            stream.seek(position)
            stream.write(struct.pack("<I", value))
    assert digest(ORIGINAL) == OFFICIAL_SHA, "The original must remain unchanged"
    payload_sha = digest(ORIGINAL, data_start)
    assert digest(DERIVED, data_start) == payload_sha, "Weight payload must remain byte-identical"
    changed = []
    with ORIGINAL.open("rb") as original, DERIVED.open("rb") as derived:
        offset = 0
        while chunk := original.read(1024 * 1024):
            other = derived.read(len(chunk))
            if chunk != other:
                changed.extend(offset + i for i, (a, b) in enumerate(zip(chunk, other)) if a != b)
            offset += len(chunk)
        assert not derived.read(1)
    assert changed == sorted(position for position, _ in patches), "Only the 225 expected header bytes may differ"
    assert digest(DERIVED) == "e482a38ceaaf8420573483c96ddc8449922b5f5de6a8023b70316e65d41e6de7"
    record = {"original": ORIGINAL.name, "originalSHA256": OFFICIAL_SHA,
              "derived": DERIVED.name, "derivedSHA256": digest(DERIVED),
              "bytes": DERIVED.stat().st_size, "payloadOffset": data_start,
              "payloadSHA256": payload_sha, "headerFieldsChanged": len(patches),
              "note": "224 tensor IDs 42→43; general.file_type 41→42. No weight payload changes."}
    (ROOT / "models/stq-conversion.json").write_text(json.dumps(record, indent=2))
    print(json.dumps(record, indent=2))


if __name__ == "__main__":
    main()
