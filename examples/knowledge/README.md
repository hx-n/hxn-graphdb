# Semantic game knowledge

`Models.hx` annotates lore, worlds, the behavior context of NPCs, and quest
progress. `GameAssets.hx` embeds typed lore from JSON with hxn-assets.
`KnowledgeExample.run()` returns a future. It finds the nearby NPCs who know
lore about the active quest of the player.

| Revision | Change | Eligible NPC IDs |
|---|---|---|
| 1 | Lore, worlds, NPCs and active progress | sage |
| 2 | Sage moves away and loses the lore relation. The quest completes. | none |
| 3 | Sage returns. Its knowledge and the active progress come back. | sage |
| 4 | Only the quest progress completes | none |
| 5 | The quest becomes active again | sage |
| 6 | A partial update publishes only the goal of Sage. Its local move stays unpublished. | sage |
| 7 | A partial update publishes the position of Sage, which is out of range | none |
| 8 | The lore gets a tombstone | none |

The query excludes NPCs in another world, NPCs that are far away, and nearby
NPCs that do not know the lore. Capture never reads the `privatePrompt` field,
which has no annotation. If revision 1 replays after revision 8, the deleted
lore stays deleted.

`EmbeddedGraphExample` applies the same batches to KyuGraph and runs a query
on relations and boxes with parameters. It also delivers batches twice and out
of order, binds exact 64-bit parameters, and saves and loads a checkpoint with
hxn-file.

To run the examples, install hxn-graphdb and hxn-assets. From the repository
root, compile the example with `haxe examples/knowledge/example.hxml`. Then
run `ash target/knowledge-example.hl`. This example uses
`MemoryKnowledgeSink`. For the embedded engine, compile
`haxe examples/knowledge/graph.hxml`, and run `ash target/embedded-graph.hl`.
To choose the engine, add `-D hxn_graphdb_jit=on` or `off`.

To use the example in an application, add this directory as a class path. Then
call `KnowledgeExample.run` from the Haxe entry point of the application.

`python3 tests/knowledge/run.py --adapter` runs the example in the repository
tests. `tests/release/run.py` runs it against the installed package with both
engines, and loads each checkpoint in the other engine.

The [knowledge guide](../../docs/knowledge.md) describes the metadata,
publication and limits.
