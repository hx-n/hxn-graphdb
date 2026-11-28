# hxn-graphdb

[![Checks](https://github.com/hx-n/hxn-graphdb/actions/workflows/checks.yml/badge.svg)](https://github.com/hx-n/hxn-graphdb/actions/workflows/checks.yml)
[![Native](https://github.com/hx-n/hxn-graphdb/actions/workflows/native.yml/badge.svg)](https://github.com/hx-n/hxn-graphdb/actions/workflows/native.yml)
[![Browser](https://github.com/hx-n/hxn-graphdb/actions/workflows/browser.yml/badge.svg)](https://github.com/hx-n/hxn-graphdb/actions/workflows/browser.yml)

```text
haxelib install hxn-graphdb 0.1.0
```

hxn-graphdb is an embedded graph database for Haxe, built on KyuGraph. It runs
on HashLink, Ash and hxcpp, on desktop, Android and iOS, and compiled to wasm
with hxcpp or Ash.

Annotate the classes and typedefs whose data the graph holds, and mark what
it tracks with `@:tracked`:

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

@:knowledge("Npc") @:tracked
class Npc {
    @:identity public final id:String;
    @:fact public var goal:String;
    @:relation("KNOWS") public var knowledge:Array<KnowledgeRef<Lore>> = [];
    @:spatial("world", "metre") public var position:{x:Float, y:Float, z:Float} = {x: 0, y: 0, z: 0};
    @:relation("IN_WORLD") public var world:KnowledgeRef<World>;

    public function new(id:String, goal:String, world:String) {
        this.id = id;
        this.goal = goal;
        this.world = world;
    }
}

class Game {
    @:tracked public static final lore:Array<Lore> = [];
    @:tracked public static final worlds:Array<World> = [];
}
```

`KnowledgeGraph` stores knowledge in KyuGraph and runs Cypher queries with
named parameters. A `KnowledgeTracker` keeps the graph up to date with every
`@:tracked` value:

```haxe
import hxn.graphdb.Knowledge;
import hxn.graphdb.KnowledgeGraph;
import hxn.graphdb.KnowledgeTracker;

KnowledgeGraph.open().flatMap(graph -> {
    final tracker = new KnowledgeTracker("campaign/one", "game", graph, 0.5);
    Game.worlds.push({id: "north", name: "North"});
    final sage = new Npc("sage", "Guard the seal", "north");
    return tracker.flush()
        .flatMap(_ -> graph.query(
            "MATCH (n:Npc) WHERE n._hxn_namespace = $scope AND n._hxn_deleted = false RETURN n.id",
            {scope: "campaign/one"}))
        .map(result -> {
            trace(result.rows);
            sage.goal = "Study the seal"; // the next flush publishes only this change
            return hxn.Unit.Nothing;
        });
});
```

An instance of a `@:tracked` class registers at its first write, in its
constructor, and its setters mark it as written. A `@:tracked` static field or
collection is read at each flush, and a member that leaves a collection gets a
tombstone. Each flush publishes only what changed. With an interval, such as
0.5 seconds here, the tracker flushes by itself, and a frame loop can call
`flush()` instead. `Knowledge.forget(sage)` deletes an instance. The tracker
numbers its batches, and continues the numbering after a restart.

For full control, `Knowledge.capture(value)` copies the annotated fields into
a snapshot, and a `Knowledge` publisher sends snapshots in batches with
revisions that you choose.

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
