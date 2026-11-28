#!/usr/bin/env python3
"""Compile and run graph programs against the installed ZIP, without source bindings."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("native", "wasm", "emcc", "emcc-threads"))
    parser.add_argument("--ash", default="ash")
    parser.add_argument("--chrome", default="google-chrome")
    parser.add_argument("--hxn", type=Path, default=ROOT / "tests/.tools/hxn")
    parser.add_argument("--installed", action="store_true", help="use an already installed hxn-graphdb")
    parser.add_argument("--variant", choices=("both", "scalar", "jit"), default="both")
    args = parser.parse_args()
    out = ROOT / "target/release-consumer" / args.mode
    out.mkdir(parents=True, exist_ok=True)

    environment = os.environ.copy()
    if args.mode.startswith("emcc"):
        environment.pop("CC", None)
        environment.pop("CXX", None)

    def run(argv, timeout=600, cwd=ROOT):
        print("RUN:", *map(str, argv), flush=True)
        subprocess.run(list(map(str, argv)), cwd=cwd, env=environment, timeout=timeout, check=True)

    if not args.installed:
        archives = list((ROOT / "target/release-dist").glob("hxn-graphdb-*.zip"))
        assert len(archives) == 1, archives
        run(["haxelib", "install", archives[0], "--always", "--quiet", "--skip-dependencies"])
    environment["RUSTUP_TOOLCHAIN"] = "hxn-consumer-must-not-build-rust"
    native = args.mode == "native"
    variants = ("scalar", "jit") if native and args.variant == "both" else (args.variant if native and args.variant != "both" else "scalar",)
    # The scenario captures an embedded asset, so it also needs hxn-assets.
    common = ["haxe", "-lib", "hxn-graphdb", "-lib", "hxn-assets", "-cp", ROOT / "tests/knowledge-native", "-cp", ROOT / "examples/knowledge",
              "-D", "hxn_assets_dir=" + str(ROOT / "examples/knowledge/assets"), "-main", "Main"]
    for variant in variants:
        engine = ["-D", "hxn_graphdb_jit=" + ("on" if variant == "jit" else "off")]
        if native or args.mode == "wasm":
            flags = [] if native else ["-D", "wasm", "-D", "hxn_threads"]
            bytecode = out / (variant + ".hl")
            run([*common, *engine, *flags, "-hl", bytecode])
            if native:
                for repeat in range(2):
                    for mode in ([], ["--mode", "jit"], ["--mode", "interp"]):
                        run([args.ash, *mode, bytecode], timeout=120)
            else:
                # Both installed archives are inputs; no source build takes place.
                run([args.ash, "--build", out / "main.wasm", "--target", "wasm32-wasip1-threads",
                     "--native-lib", out / "libfile.a", "--native-lib", out / "libgraphdb.a", bytecode])
                run(["node", args.hxn / "crates/hxn-cli/src/ash_page.mjs", args.ash, out, args.chrome], timeout=180)
        if args.mode != "wasm":
            target = out / ("cpp-" + variant)
            flags = []
            if not native:
                flags = ["-D", "emscripten", "-D", "wasm", "-D", "HXCPP_LINK_EMSCRIPTEN_EXT=.html", "-D", "HXCPP_LINK_EMRUN", "-D", "HXCPP_LINK_MEMORY_GROWTH"]
                if args.mode == "emcc-threads":
                    flags += ["-D", "hxn_threads"]
            run([*common, *engine, *flags, "-cpp", target])
            if native:
                run([target / ("Main.exe" if os.name == "nt" else "Main")], timeout=120)
                host = out / ("host-" + variant)
                run(["haxe", "-lib", "hxn-graphdb", *engine, "-cp", ROOT / "tests/release", "-main", "Host", "-D", "scriptable", "-dce", "no", "-cpp", host], cwd=out)
                script = out / (variant + ".cppia")
                run([*common, *engine, "-cppia", script])
                run([host / ("Host.exe" if os.name == "nt" else "Host"), script], timeout=120)
            else:
                stdout, stderr = out / "stdout.txt", out / "stderr.txt"
                stdout.unlink(missing_ok=True)
                stderr.unlink(missing_ok=True)
                with tempfile.TemporaryDirectory(prefix="hxn-graph-browser-", ignore_cleanup_errors=True) as profile:
                    run(["emrun", "--browser", args.chrome,
                         "--browser_args=--headless=new --no-first-run --no-default-browser-check --user-data-dir=" + profile,
                         "--kill_exit", "--timeout", "120", "--timeout-returncode", "1", "--log-stdout", stdout, "--log-stderr", stderr,
                         target / "Main.html"], timeout=180)
                assert "PASS: embedded Haxe graph API" in stdout.read_text() + stderr.read_text()
    if native and len(variants) == 2:
        # Each build reads a checkpoint written by the other engine.
        for writer, reader in (("scalar", "jit"), ("jit", "scalar")):
            run([args.ash, out / (writer + ".hl")], timeout=120)
            run([args.ash, out / (reader + ".hl"), "--restore-only"], timeout=120)
    if not native:
        flags = ["-D", "wasm", "-D", "hxn_threads", "-hl", out / "unsupported.hl"] if args.mode == "wasm" else ["-D", "wasm", "-D", "emscripten", "-cpp", out / "unsupported"]
        failed = subprocess.run(list(map(str, [*common, "-D", "hxn_graphdb_jit=on", *flags])), cwd=ROOT, env=environment, capture_output=True, text=True, timeout=120)
        assert failed.returncode != 0 and "no JIT build" in failed.stdout + failed.stderr, failed.stdout + failed.stderr
    print("PASS: installed graph, both engines, owned concurrent queries and portable checkpoints on " + args.mode, flush=True)


if __name__ == "__main__":
    main()
