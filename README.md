# hxn-graphdb

[![Checks](https://github.com/hx-n/hxn-graphdb/actions/workflows/checks.yml/badge.svg)](https://github.com/hx-n/hxn-graphdb/actions/workflows/checks.yml)
[![Native](https://github.com/hx-n/hxn-graphdb/actions/workflows/native.yml/badge.svg)](https://github.com/hx-n/hxn-graphdb/actions/workflows/native.yml)
[![Browser](https://github.com/hx-n/hxn-graphdb/actions/workflows/browser.yml/badge.svg)](https://github.com/hx-n/hxn-graphdb/actions/workflows/browser.yml)

```text
haxelib install hxn-graphdb 0.1.0
```

hxn-graphdb is an embedded graph database for Haxe, built on KyuGraph. It runs
on HashLink, Ash and hxcpp, on desktop, Android and iOS, and compiled to wasm
with hxcpp or Ash. The haxelib holds prebuilt bindings, so a program needs no
Rust.

Annotate the classes and typedefs whose data the graph holds:

```haxe
import hxn.graphdb.KnowledgeRef;

@:knowledge("Lore")
typedef Lore = {
    @:identity var id:String;
    @:fact var title:String;
}

@:knowledge("World")
typedef World = {
    @:identity var id:String;
    @:fact var name:String;
}

@:knowledge("Npc")
typedef Npc = {
    @:identity var id:String;
    @:fact var goal:String;
    @:relation("KNOWS") var knowledge:Array<KnowledgeRef<Lore>>;
    @:spatial("world", "metre") var position:{x:Float, y:Float, z:Float};
    @:relation("IN_WORLD") var world:KnowledgeRef<World>;
}
```

`Knowledge.capture(npc)` copies the annotated fields into a snapshot. A
`Knowledge` publisher sends snapshots to a sink in batches with increasing
revisions. `KnowledgeGraph` is a sink that stores them in KyuGraph and runs
Cypher queries with named parameters:

```haxe
import hxn.graphdb.Knowledge;
import hxn.graphdb.KnowledgeGraph;

KnowledgeGraph.open().flatMap(graph -> {
    final knowledge = new Knowledge("campaign/one", "game", graph);
    return knowledge.publish(1, [Knowledge.capture(lore), Knowledge.capture(world), Knowledge.capture(npc)])
        .flatMap(_ -> graph.query(
            "MATCH (n:Npc) WHERE n._hxn_namespace = $scope AND n._hxn_deleted = false RETURN n.id",
            {scope: "campaign/one"}))
        .flatMap(result -> {
            trace(result.rows);
            return graph.close();
        });
});
```

A graph lives in memory, or in a directory on a native target.
`graph.save(storage, path)` and `KnowledgeGraph.load(storage, path)` write and
read a checkpoint with `hxn.file.Storage`, which in a web page is IndexedDB.

`-D hxn_graphdb_jit=on` or `off` chooses the query engine. By default the
compiler takes the JIT engine where the package has it, on desktop and
Android, and the scalar engine on iOS and wasm. A checkpoint loads in either.

Read the [knowledge guide](https://github.com/hx-n/hxn-graphdb/blob/main/docs/knowledge.md)
for the metadata, publication and limits, and the
[example](https://github.com/hx-n/hxn-graphdb/tree/main/examples/knowledge) of
lore, quest progress and NPCs. The
[third-party notices](https://github.com/hx-n/hxn-graphdb/blob/main/packages/hxn-graphdb/third-party/NOTICES.md)
cover the native dependencies.

Diagnostics use core `hxn.Log` with the target `hxn.graphdb`.

The [design](https://github.com/hx-n/hxn-graphdb/blob/main/docs/design.md) and
[conventions](https://github.com/hx-n/hxn-graphdb/blob/main/docs/conventions.md)
cover how the library works and how it is tested.
