# Conventions

[Design](design.md) · [Knowledge graph](knowledge.md)

This repository owns its git-bug issues. Run `git bug bug` here before you
change an area. Keep plans, alternatives, measurements and unfinished work in
those issues.

## Code and APIs

- Keep graph operations asynchronous through `hxn.Future`. Copy guest inputs
  before the call returns, and bound pending operations, queries, parameters,
  results and checkpoints.
- Keep the Rust core independent of the HashLink, Ash and hxcpp adapters. Do
  not select a runtime with a Cargo feature. Generate the bindings and the API
  manifest with hxn.
- Knowledge metadata selects typed identities, facts, relations and spatial
  data. `Knowledge.capture` reads a complete snapshot and
  `Knowledge.captureFields` a partial one, and both exclude unannotated state.
  For a complete snapshot, sinks replace the facts and outgoing links. For a
  partial snapshot, they update only the selected ones. Sinks keep source
  revisions, tombstones and replay. Keep batches of complete snapshots in format
  version 1. Follow the [knowledge contract](knowledge.md).
- Rebuild typed containers after JSON decoding before native array operations,
  because dynamic JSON arrays are not typed string arrays.
- Keep the link setting for the Emscripten stack on `KnowledgeGraph`, so a
  program that does not use the graph keeps its own stack size.
- When an API or a workflow changes, update these guides and the skill. Skill
  documentation links are absolute HTTPS URLs.

## Verification

Run `cargo fmt --all`, `cargo clippy --workspace --all-targets` and
`cargo test --workspace`. Format the Haxe sources with the Haxe formatter. Run
runtime programs under timeouts, and repeat concurrent tests.

`python3 tests/knowledge/run.py --hxn <hxn> --ash <ash>` checks the schema
diagnostics, full DCE, compiler-server reuse and the example's batches. The
example captures assets that hxn-assets loads, so the tests need the
hxn-assets haxelib installed. Add `--adapter` to replay the batches
in KyuGraph. Build the scalar and JIT crates separately, so that Cargo's
feature unification does not hide a scalar regression.

`python3 tests/ci/run.py <mode>` runs `hxn check` on the graph crate in each
runtime of one mode: `native` (HashLink, the three Ash modes, hxcpp and CPPIA),
`wasm`, `emcc` and `emcc-threads`.

`python3 tests/mobile/run.py ios-sim|android hl|cpp --device <id>` installs an
app on a booted simulator or emulator. Its first launch writes a checkpoint
and its second launch restores it. `--jit` selects the JIT build on Android.
`--assets` names the hxn-assets checkout whose hxn-file the app links. The
Android host initializes ndk-context in hxn-file's crate. Report the runtimes
that you did not run. Windows is verified by CI.

The Checks workflow runs the Rust, formatting, notices and schema checks on
Linux. Native runs `tests/ci/run.py native` on Linux, macOS and Windows.
Browser runs the wasm modes in Chrome.

## Packaging and commits

The haxelib holds the scalar bindings at its root and the JIT bindings under
`variants/jit`. Generate the notices with
`python3 scripts/third_party_notices.py --package hxn-graphdb-jit-build --output packages/hxn-graphdb/third-party --extra-manifest <hxn>/Cargo.toml --extra-package hxn-hl`,
and check them with `--check`. The inventory covers both builds. Keep the
LLVM exception terms.

Do not commit or push unless asked. Commit messages are short, contain no
assistant attribution, and cite the full issue id in a `git-bug:` trailer.
After its work lands, close the issue in git-bug.

## Releases

The release workflow builds the bindings for desktop, iOS, Android (arm64 and
x86_64), threaded Ash wasm and both Emscripten modes. Desktop and Android also
build the JIT variant. The workflow merges them into one ZIP. It checks that
the ZIP is smaller than haxelib's limit of 2^28 bytes. Then it installs the ZIP
for the native and browser checks with Rust disabled.

After CI passes on main, tag that commit `v<version>`. The tag run publishes
the ZIP and its checksum to a GitHub release, then submits it to haxelib. If
the submission fails after the GitHub release exists, run the Publish existing
release workflow with that tag. It checks the tag, the archive, `SHA256SUMS`
and the GitHub digest. If haxelib does not have the version, it submits it. Refresh the API reference and skills on hxn.dev after haxelib accepts it.

## Logging

Use core `hxn::log` and `hxn.Log` with the target `hxn.graphdb`. Applications
own the level and the sink. Do not log query parameters or checkpoint data.
