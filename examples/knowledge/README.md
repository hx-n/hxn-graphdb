# Semantic game knowledge

Models.hx annotates lore, worlds, NPC behavior context and quest progress.
GameAssets.hx embeds typed lore from JSON. KnowledgeExample.run() returns a
future and queries nearby NPCs who know lore relevant to the player's active quest.

| Revision | Change | Eligible NPC IDs |
|---|---|---|
| 1 | Lore, worlds, NPCs and active progress | sage |
| 2 | Sage moves away, loses the lore relation; progress completes | none |
| 3 | Sage returns; knowledge and active progress are restored | sage |
| 4 | Only quest progress completes | none |
| 5 | Quest becomes active again | sage |
| 6 | A partial update publishes only Sage's goal; the local move is not published | sage |
| 7 | A partial update publishes Sage's position, which moves out of range | none |
| 8 | Lore is tombstoned | none |

NPCs in another world, distant NPCs and nearby uninformed NPCs are excluded.
The unannotated privatePrompt field is never captured. Replaying revision 1
after revision 8 does not restore deleted lore. The embedded KyuGraph example
applies the same batches and executes a parameterized relationship/AABB query,
including duplicate/stale delivery, exact 64-bit parameters and a checkpoint
saved and reloaded through hxn-file.

With hxn-graphdb and hxn-assets installed, compile from the repository root
with `haxe examples/knowledge/example.hxml`, then run
`ash target/knowledge-example.hl`. In an existing application, add this example
directory as a class path and call KnowledgeExample.run from its normal Haxe
entry point. This example uses MemoryKnowledgeSink. To run the embedded engine, compile
`haxe examples/knowledge/graph.hxml`, which needs only hxn-graphdb, then run
`ash target/embedded-graph.hl`. Add `-D hxn_graphdb_jit=on` or `off` to choose
the engine. The installed haxelib holds both builds where the target supports
JIT, so a program needs no Rust toolchain.

Repository verification uses `python3 tests/knowledge/run.py --adapter`.
The installed-package runner also checks both engines and checkpoint
interchange with Rust disabled. These runners are repository tests, not
commands of the installed package.

See [knowledge metadata](../../docs/knowledge.md) for the contract and limits.
