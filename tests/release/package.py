#!/usr/bin/env python3
"""Assemble and validate the installed haxelib from CI platform artifacts."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import tomllib
import zipfile

ROOT = Path(__file__).resolve().parents[2]
DIST = ROOT / "target/release-dist"
HXN = "0.3.18"
TARGETS = {
    "x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu",
    "aarch64-apple-darwin", "x86_64-apple-darwin", "x86_64-pc-windows-msvc",
    "aarch64-apple-ios", "aarch64-apple-ios-sim", "aarch64-linux-android", "x86_64-linux-android",
    "wasm32-wasip1-threads", "wasm32-unknown-emscripten", "wasm32-unknown-emscripten-threads",
}

JIT_TARGETS = {t for t in TARGETS if not t.startswith("wasm") and "ios" not in t}

# haxelib's client holds a submitted ZIP in one Neko string, which stops at 2^28 bytes.
LIMIT = 1 << 28


def merge(parts, source, destination, manifest):
    shutil.copytree(parts / "package-linux-x86_64" / source, destination)
    for part in sorted(parts.glob("package-*")):
        package = part / source
        if not package.exists():
            continue
        assert (package / manifest).read_bytes() == (destination / manifest).read_bytes(), str(package)
        for directory in ("native", "page"):
            if (package / directory).exists():
                shutil.copytree(package / directory, destination / directory, dirs_exist_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-dist", action="store_true")
    args = parser.parse_args()
    version = tomllib.loads((ROOT / "Cargo.toml").read_text())["workspace"]["package"]["version"]
    meta = json.loads((ROOT / "packages/hxn-graphdb/haxelib.json").read_text())
    assert meta["version"] == version and meta["dependencies"] == {"hxn": "", "hxn-file": ""} and meta["hxn"]["version"] == HXN
    ref = os.environ.get("GITHUB_REF", "")
    if ref.startswith("refs/tags/"):
        assert ref == "refs/tags/v" + version, "tag and package versions differ"
    DIST.mkdir(parents=True, exist_ok=True)
    path = DIST / f"hxn-graphdb-{version}.zip"
    if not args.check_dist:
        parts = ROOT / "target/release-parts"
        destination = ROOT / "target/release-assembled/graphdb"
        if destination.parent.exists():
            shutil.rmtree(destination.parent)
        merge(parts, "graphdb", destination, "graphdb.hxn.json")
        # The JIT engine is a variant inside the same haxelib.
        shutil.rmtree(destination / "variants", ignore_errors=True)
        merge(parts, "graphdb/variants/jit", destination / "variants/jit", "graphdb_jit.hxn.json")
        source = ROOT / "packages/hxn-graphdb"
        for filename in ("README.md", "LICENSE", "haxelib.json", "extraParams.hxml"):
            shutil.copy2(source / filename, destination / filename)
        for directory in ("third-party", "src"):
            shutil.copytree(source / directory, destination / directory, dirs_exist_ok=True)
        shutil.copytree(ROOT / "skills/hxn-graphdb", destination / "skills/hxn-graphdb", dirs_exist_ok=True)
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
            for file in sorted(destination.rglob("*")):
                if file.is_file():
                    archive.write(file, file.relative_to(destination).as_posix())
    assert path.stat().st_size < LIMIT, f"{path.name} is {path.stat().st_size} bytes, more than haxelib accepts"
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None
        paths = set(archive.namelist())
        assert {"haxelib.json", "README.md", "LICENSE", "extraParams.hxml", "third-party/NOTICES.md", "third-party/inventory.json", "skills/hxn-graphdb/SKILL.md"} <= paths
        packaged = json.loads(archive.read("haxelib.json"))
        assert packaged == meta
        assert not any(p.startswith(("tests/", "adapters/", "target/")) for p in paths)
        assert not any(p.endswith(".rs") or p.endswith("Cargo.toml") for p in paths)
        assert {p.split("/")[1] for p in paths if p.startswith("native/")} == TARGETS
        assert {p.split("/")[3] for p in paths if p.startswith("variants/jit/native/")} == JIT_TARGETS
        assert {"graphdb.hxn.json", "variants/jit/graphdb_jit.hxn.json", "src/hxn/graphdb/KnowledgeGraph.hx",
                "src/hxn/graphdb/Knowledge.hx", "src/hxn/graphdb/NativeBuild.hx"} <= paths
    print(f"PASS: {path.name} ({path.stat().st_size} bytes, {hashlib.sha256(path.read_bytes()).hexdigest()})", flush=True)


if __name__ == "__main__":
    main()
