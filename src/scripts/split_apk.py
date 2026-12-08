#!/usr/bin/env python3
"""Split an APK into pieces small enough for the GitHub contents API.

    split_apk.py split <apk> <out-dir>     write the parts plus a manifest
    split_apk.py join  <dir> <out-apk>     reassemble and verify

Why pieces at all: the API refuses a git blob much over 35 MB ("Sorry, your input
was too large to process", HTTP 422 - measured here: a 35 MB blob is accepted, a
45 MB one is refused). An APK is 61 MB and does not compress, being already
deflate, so it has to travel as several blobs.

Parts are RAW BYTES, not base64. `POST /git/blobs` with `"encoding": "base64"`
decodes the content into a blob of the raw bytes, so a pre-encoded part would be
stored as its own encoded text and never decode back. The caller base64-encodes
each part into the request body; the part on disk is the bytes themselves.
"""
import hashlib
import json
import os
import sys

# 30 MB raw is 40 MB of base64 in the request: inside the limit measured above.
PART = 30 * 1024 * 1024


def split(apk, out):
    os.makedirs(out, exist_ok=True)
    data = open(apk, "rb").read()
    parts = []
    for n, start in enumerate(range(0, len(data), PART)):
        chunk = data[start:start + PART]
        name = f"{n:04d}.part"
        with open(os.path.join(out, name), "wb") as f:
            f.write(chunk)
        parts.append({"file": name, "bytes": len(chunk),
                      "sha256": hashlib.sha256(chunk).hexdigest()})
    manifest = {
        "apk": os.path.basename(apk),
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "parts": parts,
    }
    with open(os.path.join(out, "MANIFEST.json"), "w") as f:
        json.dump(manifest, f, indent=2)
    print(json.dumps({k: manifest[k] for k in ("apk", "bytes", "sha256")}, indent=2))
    print(f"{len(parts)} parts of up to {PART // 1048576} MB in {out}")


def join(src, out):
    manifest = json.load(open(os.path.join(src, "MANIFEST.json")))
    data = b""
    for part in manifest["parts"]:
        chunk = open(os.path.join(src, part["file"]), "rb").read()
        got = hashlib.sha256(chunk).hexdigest()
        if got != part["sha256"]:
            sys.exit(f"{part['file']}: sha256 {got} != {part['sha256']}")
        data += chunk
    whole = hashlib.sha256(data).hexdigest()
    if whole != manifest["sha256"]:
        sys.exit(f"joined file: sha256 {whole} != {manifest['sha256']}")
    open(out, "wb").write(data)
    print(f"{out}: {len(data)} bytes, sha256 {whole}")


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("split", "join"):
        sys.exit(__doc__)
    what, a, b = sys.argv[1:4]
    split(a, b) if what == "split" else join(a, b)
