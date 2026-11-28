# Knowledge graph

[Design](design.md) · [Conventions](conventions.md)

Knowledge metadata describes what application data means. It selects fields
from Haxe classes and typedefs. The same model describes lore, dynamic assets,
quest progress, NPC memories and goals, world state, and relationships. NPCs
are non-player characters. The application defines the vocabulary. The library
supplies typed identities, facts, relationships and spatial bounds.

A schema describes the selected fields and their types. A snapshot is a copy
of the current values of the selected fields.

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
    @:fact var memories:Array<String>;
    @:relation("KNOWS") var knowledge:Array<KnowledgeRef<Lore>>;
    @:relation("IN_WORLD") var world:KnowledgeRef<World>;
    @:spatial("world", "metre") var position:{x:Float, y:Float, z:Float};
    var privatePrompt:String;
}
```

`Knowledge.capture(value)` is a macro. It reads each selected field once and
returns an owned `KnowledgeSnapshot`. It excludes the fields without
annotations. Pass data with its declared class or typedef type, because
`Dynamic` has no schema. Capture does no graph I/O, and later changes to the
value do not change the snapshot. A selected getter runs application code.
Select only the values that the application intends to share.

| Metadata | Meaning |
|---|---|
| `@:knowledge("Npc", 1)` | The semantic type, and an optional positive schema version. The default version is 1. |
| `@:identity` | Exactly one required String field that holds a stable ID. |
| `@:fact` or `@:fact("name")` | A selected property, with an optional new name. |
| `@:relation("KNOWS")` | A `KnowledgeRef<T>`, or an array of them, to an annotated type. |
| `@:spatial("world", "metre")` | A point or a bounding box in the coordinate space of the relation field `world`. The default unit is `unit`. |

The spatial schema records the selected relation and the unit. A change to
either needs an explicit schema migration.

Facts can be String, Int, Float or Bool values, nullable values, and arrays of
one non-null scalar type. An optional field becomes a nullable fact. Model
structured knowledge with annotated types and relations. Dynamic objects,
binary data and nested property values are not facts. Declare class fields
directly on the class. For an inherited model, declare a flat schema.

A `KnowledgeRef<T>` is a String, also in typed JSON assets. The macro checks
its target type. An identity is not empty, contains no NUL, and fits in
256 UTF-8 bytes. Schema, property and relation names are ASCII identifiers that
start with a letter, with at most 64 characters.

An AABB is a box aligned with the coordinate axes. A spatial value is a point
with x, y and optional z, or a box with minX, minY, maxX, maxY and optional
minZ and maxZ. A missing z is zero. Numbers must be finite, and each minimum
must not be larger than its maximum. The application supplies resolved world
coordinates, because the library does not apply parent transforms. A query
compares values only in the same namespace, world and unit.

## Assets and live state

With hxn-assets, use the annotated typedef as the payload type of an asset.
`Knowledge.capture(GameAssets.Ruin)` keeps the generated address of the asset
and its optional content ID, also after dynamic loading. Capture a dynamic
asset after its load future completes. A local value that no asset loaded has
no asset provenance. Capture excludes transport URIs, query tokens and headers.

When state changes, semantic IDs stay the same. A content ID identifies source
bytes, not changed decoded values or snapshots. Put the scope of a player,
campaign or session in the knowledge namespace. If the application selects
progress from a save, it is published. Loading a save does not publish it. Authored lore, observations and generated claims can carry
provenance or status facts that the application defines, and their own
relations.

## Publication and queries

A sink accepts a batch of knowledge changes. A namespace scopes data to an
application or campaign. A source identifies the writer. A revision numbers an
update from that source. A batch groups snapshots under one revision. A
tombstone marks an entity as deleted.

```haxe
final sink = new hxn.graphdb.MemoryKnowledgeSink();
final knowledge = new hxn.graphdb.Knowledge("campaign/one", "game", sink);
knowledge.publish(1, [
    hxn.graphdb.Knowledge.capture(GameAssets.Ruin),
    hxn.graphdb.Knowledge.capture(world),
    hxn.graphdb.Knowledge.capture(npc)
]).then(_ -> trace("Knowledge accepted"));
```

The Haxe event thread delivers asynchronous results, so publish on that
thread. Each changed entity supplies a snapshot. A complete snapshot from
`Knowledge.capture` replaces the facts and outgoing relations of the entity.

`Knowledge.captureFields(value, ["goal", "position"])` makes a partial
snapshot. It reads the identity and the named Haxe fields only. It replaces
only those facts and relations, and the others keep their stored values. If
you select the spatial field, the relation that names its world comes with it,
and the reverse is also true. The first publication of an entity must be
complete. A restoration after a tombstone must also be complete. A sink
rejects a partial snapshot of an unknown or deleted entity. A partial snapshot
keeps the stored asset provenance, unless it carries its own.

In a batch, snapshots of the same identity combine. A complete snapshot or a
tombstone replaces the snapshots before it. A partial snapshot merges into the
snapshot before it. If a partial snapshot comes after the tombstone of its
entity, the batch is rejected.

Publish each semantic type that a reference points to in the first batch or
in an earlier batch. A target ID can resolve later. Reference queries omit
missing or deleted targets. References stay in the namespace of the
publication. Each source owns its entities, and a sink rejects a snapshot that
replaces the entity of another source. After a schema change, migrate the
stored data. A larger version number alone does not migrate a sink.

`Knowledge.remove(value)` reads only the identity and makes a tombstone.
Incoming references can remain, so queries must exclude deleted targets. A
later accepted revision from the owner can restore the entity. An older
revision cannot undo the deletion. `MemoryKnowledgeSink` gives detached
results from `get`, `all`, `related` and `within`. Its AABB query includes the
box edges and scans every node.

Each publisher has at most one request in progress. Revisions are increasing
positive Int values for each namespace and source. After a failure, `retry()`
sends the same owned batch, and no other revision can publish before it.
Publication starts no timer, network connection or thread, and it does not
store its retry state. The application or the sink owns durable outboxes,
authentication, reconnection, authority policy and merging.

| Limit | Value |
|---|---|
| Snapshot | 256 KiB |
| Batch | 1 MiB and 256 snapshots |
| Facts and relations in a schema | 64 together |
| Scalar string | 64 KiB |
| Members of a scalar array or relation list | 1024 |

Capture checks these limits while it reads the selected values. Values that
the application owns are outside them. Size the application heap for its live
values and their JSON encoding. An Emscripten application can enable
`HXCPP_LINK_MEMORY_GROWTH` in its Haxe configuration.

## Tracking changes

A `KnowledgeTracker` publishes the changes of tracked values, so the
application does not capture, number or batch them itself. Mark what the
graph holds with `@:tracked`:

```haxe
@:knowledge("Npc") @:tracked
class Npc {
    @:identity public final id:String;
    @:fact public var goal:String;
    @:spatial("world", "metre") public var position:{x:Float, y:Float, z:Float};
    @:relation("IN_WORLD") public var world:KnowledgeRef<World>;
    // ...
}

class Game {
    @:tracked public static final worlds:Array<World> = [];
    @:tracked public static var quest:Null<QuestProgress>;
}

class GameAssets {
    @:asset("knowledge/ruin.json") @:tracked public static var Ruin:Lore;
}

final tracker = new KnowledgeTracker("campaign/one", "game", graph, 0.5);
npc.goal = "Study the seal"; // the next flush publishes this change
Knowledge.forget(npc);       // the next flush publishes a tombstone
```

`@:tracked` works in three places:

- On a `@:knowledge` class, each instance registers at its first write, at
  the end of its constructor. Each annotated field without `final` gets a
  setter, and each write through it marks the instance as written.
- On a static field, the field registers as its class initializes. A field
  without a value, such as an asset that is not loaded, is skipped until it has
  one. An asset field keeps its address and content ID.
- On a static `Array` or `Map` of `@:knowledge` values, each member is
  tracked. A member that leaves the collection gets a tombstone. A collection
  can hold typedef values, which cannot register themselves.

Each tracker publishes every `@:tracked` value, also the values that
registered before the tracker existed. A tracker created with `annotated` set
to false publishes only the values that it is given. Haxe has no destructors,
so `Knowledge.forget(value)` removes a deleted instance. A forgotten instance
does not register again after later writes. Call `close()` on a tracker that
you no longer use, so that the registry can drop what it no longer needs.

`tracker.track(value)` adds a value by hand, and `tracker.untrack(value)`
removes it. Both are macros, as `Knowledge.capture` is.

Each `flush()` captures the values that a change can reach, and compares them
with what the sink last accepted for each entity:

- An instance of a `@:tracked` class is captured after a write. If its
  annotated fields hold arrays or structures, which can change in place, as in
  `npc.position.x = 30`, it is captured at each flush.
- Tracked static fields and collections, and values added with `track`, are
  captured at each flush.

A new entity goes out as a complete snapshot. A changed entity goes out as a
partial snapshot of the facts and relations that differ. A changed position
goes out with the relation that names its world. If the asset provenance or
the schema changes, the snapshot is complete. A removed entity goes out as a
tombstone, once. If an instance changes its identity, the old entity gets a
tombstone and the new one goes out complete. If nothing changed, a flush
publishes nothing. Capture reads selected getters, so the cost of a flush
grows with the number of values that it captures.

The tracker numbers its batches. `KnowledgeGraph` and `MemoryKnowledgeSink`
implement `KnowledgeRevisions`. With such a sink, the first flush continues
from the last revision that the sink accepted from the source. So the
numbering continues after a restart. With another sink, the numbering starts
at the `revision` argument of the constructor, 0 by default. Each batch stays
within the limits of 256 snapshots and 1 MiB. If there are more changes, the
flush sends several batches, each with the next revision.

If the sink rejects a batch, the flush rejects. The next flush sends the same
batch again, with the same revision, before any newer change. Flushes that
start while another runs wait for it.

With an interval in seconds, a timer flushes the tracker by itself. The timer
keeps the program running until `close()`. An automatic
flush that fails writes a warning to `hxn.Log` with the target `hxn.graphdb`,
and the next one sends the batch again. A frame loop that sets
`hxn.Loop.manual` calls `flush()` itself.

## Embedded graph

### Batches and sinks

`KnowledgeSink.apply` returns `hxn.Future<Unit>`. `KnowledgeBatch.toJson`
writes UTF-8 JSON. If every snapshot is complete, the format is version 1. If
the batch carries partial snapshots, the format is version 2, and each partial
snapshot lists its selected facts and relations in `fields`. A version 1 batch is the same as
in earlier releases. A sink that reads only version 1 rejects version 2. The
`data()` method gives providers detached values, with no `fields` for a
complete snapshot. Sinks keep the rules for replacement, partial updates,
ownership, schema validation, replay and tombstones.

### Opening and querying a graph

`hxn.graphdb.KnowledgeGraph` runs on the KyuGraph binaries in the haxelib.
`KnowledgeGraph.open()` returns a future of the graph. Give the graph to
`Knowledge` as its sink, then run Cypher queries with named parameters:

```haxe
KnowledgeGraph.open().flatMap(graph -> {
    final knowledge = new Knowledge("campaign/one", "game", graph);
    return knowledge.publish(1, [Knowledge.capture(npc)])
        .flatMap(_ -> graph.query(
            "MATCH (n:Npc) WHERE n._hxn_namespace = $scope AND n._hxn_deleted = false RETURN n.id",
            {scope: "campaign/one"}))
        .flatMap(result -> {
            trace(result.rows);
            return graph.close();
        });
});
```

Publish related schemas and entities first, as the section on publication
describes. Query results own their column names, type names and decoded rows.
Values can be scalars, nested lists and objects, and Bytes. A 64-bit integer
outside the Haxe Int range is a `haxe.Int64`. An integer wider than a signed
64-bit value is a decimal string. Parameters can be Haxe scalars,
`haxe.Int64`, Bytes, lists and anonymous objects. Bind values as parameters.

### Persistence

`KnowledgeGraph.open()` makes a graph in memory on every platform.
`open(directory)` stores the graph in a directory on a native target. In a web
page, keep the graph in memory, and use `save(storage, path)` and
`load(storage, path)` to store it in IndexedDB for the application.
`snapshot()` and `restore(bytes)` use the same versioned checkpoint format
without a file system. The application saves explicitly, because publication
does not save. A checkpoint loads in the scalar and the JIT build of the same
format. Wait for pending work before you call `close()`. After `close()`, the
graph rejects new work. It releases its native handle at shutdown.

### JIT and scalar engines

`-D hxn_graphdb_jit=on`, `off` or `auto` chooses the installed engine. The
default is `auto`, which takes the JIT engine where the package has it and the
scalar engine on other targets. Desktop and Android packages include both
builds. iOS and wasm use scalar and vectorized evaluation. On those targets,
`on` fails at compile time with a message that names the target. The define
controls KyuGraph, not the execution mode of Ash. A CPPIA script must select
the same engine as its native host. The `jit` property of a graph reports the
build in use.

### Limits and threads

Emscripten programs that use the graph get an 8 MiB native stack for parsing
and evaluation. `KnowledgeGraph` adds that link setting, so other programs
keep their own stack size. The Haxe define `hxn_graphdb_stack_size=<bytes>`
changes it. The stack size does not depend on heap growth or on the engine.

Each graph allows eight pending operations. Inputs are copied before the
future returns. Native CPU work runs in order on worker tasks. A wasm build
without threads does the CPU work on the calling thread and starts no thread.
Keep expensive queries away from code that must respond quickly.

| Limit | Value |
|---|---|
| Query text | 64 KiB |
| Parameters | 256 KiB and 64 bindings, with names and object field names up to 256 characters |
| Results | 1024 rows, 64 columns and 1 MiB of encoded values |
| Checkpoint | 64 MiB |

The result limits do not limit the intermediate work of the engine.

### Projection into tables

The projection in `adapters/kyugraph` reads batch JSON through
`KnowledgeAdapter::apply_json`. It makes typed tables. It uses
`DeltaBatchBuilder` to write the graph updates and the stored source revision
in one delta, which is a group of changes that apply together.

A node upsert names only the columns that change, and KyuGraph merges them
into the stored node. For a complete snapshot, those columns are every
selected fact. For a partial snapshot, they are the selected ones. The adapter
compares relation edges with the stored targets. It deletes removed targets
and adds new ones, so an unchanged edge keeps the revision that made it. The
adapter reads the owners and links of the entities in a batch with one query
for each semantic type.

Replaying an accepted batch leaves the graph unchanged. The adapter ignores
older revisions. It rejects an equal revision with different data. Ownership
and tombstones stay after a restart. The adapter registers schema DDL
separately, so a later failure can leave unused tables. It does not
acknowledge a failed data revision.

### Table layout

A relation table is named `Source__RELATION__Target`, for example
`Npc__KNOWS__Lore`. Nodes carry `_hxn_namespace`, `_hxn_deleted`, the source
and revision, optional asset provenance, and the spatial `_hxn_*` columns. In
each query, scope every semantic node to its namespace and exclude tombstones.
Pass query values as parameter bindings. The adapter checks and quotes
identifiers.

A fact of a scalar array type is a list column, such as `STRING[]` for
`Array<String>`. Queries filter on its members with `IN`, as in
`WHERE 'guard' IN n.roles`. Graphs that hxn-assets 0.2.2 saved keep their
array facts as JSON text in STRING columns.

### Namespaces and shared graphs

`KnowledgeGraph` runs the operations on one database in order. Namespaces
organize data, but they do not authorize access. The embedded graph belongs to
one process. For a graph that several clients share, the application supplies
a `KnowledgeSink` that sends batches to its own authorized endpoint.

### Example

The [model and scenario](../examples/knowledge/README.md) and the
[KyuGraph query](../adapters/kyugraph/examples/replay.rs) combine lore,
progress, NPC behavior, relations and bounds. Then they update, delete and
replay them.
