0.1.1: Built with hxn 0.3.18. hxn-graphdb depends on hxn and hxn-file with no version, so haxelib takes a dev link or the installed version of each.

0.1.0: The knowledge graph of hxn-assets 0.2, as its own library. The classes keep their names in the `hxn.graphdb` package: `Knowledge`, `KnowledgeGraph`, `KnowledgeRef`, the snapshots, batches, queries and sinks, and `MemoryKnowledgeSink`.

`KnowledgeTracker` publishes the changes of tracked values by itself. Mark them with `@:tracked`: a `@:knowledge` class registers each instance at its first write, and a static field or `Array` or `Map` registers its value or members. Each flush compares the tracked values with what the sink accepted, and publishes only what changed, with automatic revisions that continue after a restart. With an interval, the tracker flushes on its own.

Install `hxn-graphdb` for an embedded graph database. `Knowledge.capture` reads the fields of a Haxe class or typedef that `@:knowledge` metadata selects, and `KnowledgeGraph` runs Cypher queries with named parameters over KyuGraph. Graphs live in memory, in a native directory, or in checkpoints that hxn-file saves, including to IndexedDB in a web page.

`-D hxn_graphdb_jit=on`, `off` or `auto` selects the query engine. Desktop and Android packages include the JIT engine and the scalar one. iOS and wasm use the scalar engine. Checkpoints load in either engine.

To move a program from hxn-assets 0.2:

1. Compile with `-lib hxn-graphdb`. If the program also loads assets, keep `-lib hxn-assets`.
2. Import the graph classes from `hxn.graphdb`, not from `hxn.assets` or `hxn.assets.knowledge`.
3. Replace `hxn assets build --jit` and `--no-jit` with `-D hxn_graphdb_jit=on` and `off`.
4. Replace the define `hxn_assets_stack_size` with `hxn_graphdb_stack_size`.
