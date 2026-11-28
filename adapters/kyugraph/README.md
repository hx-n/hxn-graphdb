# KyuGraph projection core

This internal Rust component implements knowledge batch projection (format
versions 1 and 2, the latter carrying partial snapshots)
for `hxn.graphdb.KnowledgeGraph`. It is a member of this Cargo workspace. Haxe
programs install the hxn-graphdb haxelib, which holds its prebuilt scalar and
JIT builds, so they do not compile this crate.

KnowledgeAdapter.apply_json updates graph values and source revisions in one
delta. Node upserts name only the columns a snapshot selects, and relationship
edges are diffed against the stored targets. KnowledgeGraph runs the operations
on one database in order. Schema changes need an explicit migration. A fact of
a scalar array type is a list column. Queries scope namespaces and exclude
tombstones. Namespaces do not authorize access.

examples/replay.rs applies the exported Haxe lore/progress/NPC/spatial scenario,
then checks replay and database restart. Repository verification runs
`python3 tests/knowledge/run.py --adapter` from the workspace root. The
installed-package checks run KnowledgeGraph with both engines and no Rust.

The native dependency notices ship with
[hxn-graphdb](../../packages/hxn-graphdb/third-party/NOTICES.md), with its
inventory and the source archives that the licenses require. See the
[knowledge contract](../../docs/knowledge.md).
