# Working on hxn-graphdb

Read [docs/design.md](docs/design.md), [docs/conventions.md](docs/conventions.md),
[docs/knowledge.md](docs/knowledge.md) and the
[skill](skills/hxn-graphdb/SKILL.md) before you change the library. hxn-graphdb
is an embedded graph database for Haxe on KyuGraph. hxnme and other libraries
use its public API.

This repository owns its git-bug issues. Read `git bug bug` here before you
start on an area. Plans, alternatives, measurements and pending work go in
issues, not in planning or status documents. Documentation describes the
current implementation.

Keep graph operations asynchronous through `hxn.Future`. Copy guest input
before the call returns, and bound pending work and data sizes. The Rust core
has no runtime dependency and no Cargo feature that selects a runtime.

Run cargo fmt, clippy and the tests. Run HashLink, Ash in its hybrid, JIT and
interpreter modes, hxcpp and CPPIA, and in the browser Ash wasm and both hxcpp
wasm modes. Run `tests/knowledge/run.py` for the schema checks, and add
`--adapter` for KyuGraph replay. Check both engines and checkpoint interchange
between them. Run everything under timeouts, repeat concurrent tests, and
report the platforms that you did not run. Windows is verified by CI. Format
the Haxe sources with the Haxe formatter. Keep test hosts and fixtures under
`tests/`.

The haxelib holds prebuilt bindings, so its users need no Rust. Skills use
absolute HTTPS documentation links. Ship the pinned dependency notices in the
package. When an API or a workflow changes, update the guides and the skill.
Do not commit, push or publish unless asked, and add no AI attribution.
