# Design

[Conventions](conventions.md) · [Knowledge graph](knowledge.md)

hxn-graphdb is an embedded graph database for Haxe programs. The Haxe classes
in `packages/hxn-graphdb/src` capture typed knowledge, publish it in versioned
batches, and query it with Cypher. The Rust crate in
`packages/hxn-graphdb/native-src` runs the queries on KyuGraph, and hxn
generates its bindings for HashLink, Ash and hxcpp. The haxelib installs
prebuilt bindings, so a Haxe program needs no Rust.

## Layout

| Path | What it is |
|---|---|
| `packages/hxn-graphdb` | The haxelib: the Haxe classes, the native crate and the API manifest. |
| `adapters/kyugraph` | The projection of knowledge batches into KyuGraph tables, and the engine's feature for JIT-compiled queries. |
| `adapters/kyugraph-jit` | The same native crate, built with that feature, as the `graphdb_jit` library. |
| `examples/knowledge` | A model of lore, quest progress and NPCs, and the scenario that runs on it. |
| `tests` | The schema, runtime, release and mobile checks. |

## Knowledge capture

[Knowledge metadata](knowledge.md) selects typed identities, facts,
relationships and spatial bounds from Haxe classes and typedefs.
`Knowledge.capture` is a macro that reads the selected fields into an owned
snapshot, and `Knowledge.captureFields` reads only the fields it lists. A
`Knowledge` publisher sends snapshots to a `KnowledgeSink` in batches with
increasing revisions. `MemoryKnowledgeSink` keeps them in Haxe, and
`KnowledgeGraph` stores them in KyuGraph. Capture does no graph I/O.

## Tracking

`hxn.graphdb.macros.Tracking` is a build macro that `extraParams.hxml` adds to
every class, and it changes only classes and fields with `@:tracked`. On a
`@:knowledge` class, each annotated field without `final` becomes a property.
Its setter calls `KnowledgeRegistry.written`, and so does the end of the
constructor. On static fields, it adds their
registration to the class's `__init__`. The registry keeps each instance with
the count of its last write, and each static field or collection as a function
that captures its members.

`KnowledgeTracker` sits on a `Knowledge` publisher. `track` is a macro that
stores two closures for a value: one captures it complete, and one makes its
tombstone. For each entity, the tracker keeps the data that the sink last
accepted. A flush captures the registered instances that were written since its last
capture, or that hold arrays or structures. It also captures every static
field and collection, and every value given to `track`. It compares the facts,
links and bounds with the kept data, and builds a partial snapshot of what
differs. Only an
accepted batch replaces the kept data, so a failed batch is sent again
unchanged. Flushes run one after the other. The revision comes from the sink
through `KnowledgeRevisions` at the first flush, and then increases by one for
each batch.

## The native graph

`KnowledgeGraph` owns one `GraphBackend` from the generated binding. Each
operation copies its input, runs on a worker task, and settles an `hxn.Future`.
Operations on one graph run in order, and at most eight are pending. A build
without threads runs the work on the calling thread without starting one.

The projection in `adapters/kyugraph` turns each batch into one KyuGraph delta.
It creates a table for each semantic type and each relationship, and records
the source revision of each entity. Replaying an accepted batch leaves the
graph unchanged, and an older revision is ignored.

## Engines

The package holds two builds of the native crate: `graphdb`, with scalar and
vectorized evaluation, and `graphdb_jit`, which compiles queries with
Cranelift. `hxn.graphdb.NativeBuild` runs at compile time from
`extraParams.hxml`. It reads `-D hxn_graphdb_jit=auto|on|off`, adds the class
path of the build it selects, and calls `hxn.Bind.lib` for that library.
Desktop and Android packages hold both builds. iOS and wasm packages hold the
scalar one. A checkpoint loads in either build.

## Persistence

`KnowledgeGraph.open()` creates a graph in memory, and `open(directory)` stores
it in a native directory. `snapshot()` and `restore(bytes)` move a versioned
checkpoint. `save(storage, path)` and `load(storage, path)` write and read it
with `hxn.file.Storage` from hxn-file. In a web page, that storage is IndexedDB.
