package hxn.graphdb;

import haxe.Exception;
import haxe.Json;
import haxe.ds.ObjectMap;
import hxn.Future;
import hxn.Unit;
import hxn.graphdb.KnowledgeSnapshot.KnowledgeData;

/**
	Publishes the changes of tracked values to a sink, with no manual capture or
	revision numbers.

	A tracker publishes every value that a `@:tracked` annotation registers, see
	`KnowledgeRegistry`, unless it is created with `annotated` set to false.
	`track(value)` adds a value by hand, and `untrack(value)` removes it.

	Each `flush()` captures the values that may have changed and compares them
	with what the sink last accepted for each entity. A new entity goes out
	complete. A changed one goes out as a partial snapshot of the facts and
	relations that differ. A removed one goes out as a tombstone. An instance of
	a `@:tracked` class is captured after a write. If its annotated fields hold
	arrays or structures, which can change in place, it is captured at each
	flush. Values added with `track`, and `@:tracked` static fields and
	collections, are captured at each flush.

	Revisions are automatic. A sink that implements `KnowledgeRevisions` reports
	the last revision that it accepted, so numbering continues after a restart.
	A failed batch is sent again by the next flush, before anything newer.

	With `interval`, a timer flushes that often, and it keeps the program
	running until `close()`. A frame loop that sets `hxn.Loop.manual`
	calls `flush()` itself. Use the tracker on the Haxe event thread.
**/
class KnowledgeTracker {
	// The limits of one batch, with room for its header.
	static inline final BATCH_SNAPSHOTS = 256;
	static inline final BATCH_BYTES = 1048576 - 4096;

	/** The last revision that the sink accepted from this tracker's source. **/
	public var revision(default, null):Int;

	final namespace:String;
	final source:String;
	final sink:KnowledgeSink;
	final knowledge:Knowledge;
	final annotated:Bool;
	// What the sink accepted for each entity, by its key.
	final known = new Map<String, KnowledgeData>();
	// The values added with `track`.
	final entries = new Map<String, Tracked>();
	// The write and the key of each registered instance that this tracker captured.
	final instances = new ObjectMap<{}, {write:Int, key:String}>();
	// The keys that each watched static field or collection held at the last flush.
	final watched:Array<Array<String>> = [];
	var forgottenNext = 0;
	var resumed = false;
	var failed:Null<Array<Staged>>;
	var running:Null<Future<Unit>>;
	var flushes = 0;
	var finished = 0;
	var stopTimer:Null<() -> Void>;
	var closed = false;

	/**
		Tracks values for `source` in `namespace`, and publishes them to `sink`.
		`interval` is the time between automatic flushes in seconds, and 0 turns
		them off. `revision` is the revision to continue from when the sink does
		not report one. With `annotated`, the tracker publishes the values that
		`@:tracked` annotations register.
	**/
	public function new(namespace:String, source:String, sink:KnowledgeSink, interval:Float = 0, revision:Int = 0, annotated:Bool = true) {
		knowledge = new Knowledge(namespace, source, sink);
		if (revision < 0)
			throw "knowledge revisions are not negative";
		if (!Math.isFinite(interval) || interval < 0)
			throw "the flush interval is a finite number of seconds, at least 0";
		this.namespace = namespace;
		this.source = source;
		this.sink = sink;
		this.revision = revision;
		this.annotated = annotated;
		if (annotated)
			forgottenNext = @:privateAccess KnowledgeRegistry.join(this);
		if (interval > 0)
			stopTimer = Repeat.start(Std.int(Math.max(1, interval * 1000)), tick);
	}

	/**
		Tracks an annotated value by hand. The next flush publishes it complete, and
		later flushes publish its changes. A field access, such as `GameAssets.Ruin`,
		is read again at each flush, so a reloaded asset and its provenance are seen.
	**/
	public macro function track(ethis:haxe.macro.Expr, value:haxe.macro.Expr):haxe.macro.Expr {
		return switch (value.expr) {
			case EConst(CIdent(_)) | EField(_, _):
				macro $ethis.add(() -> hxn.graphdb.Knowledge.capture($value));
			case _:
				macro {
					final __hxnTracked = $value;
					$ethis.add(() -> hxn.graphdb.Knowledge.capture(__hxnTracked));
				}
		};
	}

	/** Stops tracking a value added with `track`. The next flush publishes its tombstone. **/
	public macro function untrack(ethis:haxe.macro.Expr, value:haxe.macro.Expr):haxe.macro.Expr {
		return macro $ethis.drop(hxn.graphdb.Knowledge.remove($value));
	}

	/** Registers the capture of a value. Applications use `track`. **/
	@:noCompletion public function add(capture:() -> KnowledgeSnapshot):Void {
		if (closed)
			throw "knowledge tracker is closed";
		final data = capture().data(), key = KnowledgeSnapshot.key(data.schema.name, data.id);
		final entry = entries.get(key);
		if (entry == null)
			entries.set(key, {capture: capture, removed: false});
		else {
			entry.capture = capture;
			entry.removed = false;
		}
	}

	/** Registers the removal of a value. Applications use `untrack`. **/
	@:noCompletion public function drop(tombstone:KnowledgeSnapshot):Void {
		if (closed)
			throw "knowledge tracker is closed";
		final data = tombstone.data(), key = KnowledgeSnapshot.key(data.schema.name, data.id);
		final entry = entries.get(key);
		if (entry == null)
			entries.set(key, {capture: null, removed: true});
		else
			entry.removed = true;
	}

	/**
		Publishes every change since the last accepted flush. A flush that starts
		while another runs waits for it. The future rejects if the sink rejects a
		batch, and the next flush sends that batch again.
	**/
	public function flush():Future<Unit> {
		if (closed)
			return Future.rejected(new Exception("knowledge tracker is closed"));
		final previous = running == null ? Future.resolved(Unit.Nothing) : running.recover(_ -> Future.resolved(Unit.Nothing));
		final serial = ++flushes;
		final current = previous.flatMap(_ -> pass()).map(_ -> {
			done(serial);
			return Unit.Nothing;
		}).recover(error -> {
			done(serial);
			throw error;
		});
		// A sink that settles at once finishes the flush before it returns.
		if (finished < serial)
			running = current;
		return current;
	}

	/** Stops the automatic flushes and the reading of annotated values. A flush in progress still completes. **/
	public function close():Void {
		if (closed)
			return;
		closed = true;
		if (stopTimer != null)
			stopTimer();
		stopTimer = null;
		if (annotated)
			@:privateAccess KnowledgeRegistry.leave(this);
	}

	function tick():Void {
		if (!closed && running == null)
			flush().recover(error -> {
				hxn.Log.warn("knowledge flush failed: " + error.message, "hxn.graphdb");
				return Future.resolved(Unit.Nothing);
			});
	}

	function done(serial:Int):Void {
		finished = serial;
		if (serial == flushes)
			running = null;
	}

	function pass():Future<Unit> {
		return resume().flatMap(_ -> {
			final pending = failed;
			if (pending == null)
				return publish();
			return knowledge.retry().flatMap(_ -> {
				failed = null;
				commit(pending);
				return publish();
			});
		});
	}

	// Continues from the sink's last revision once, if the sink reports it.
	function resume():Future<Unit> {
		if (resumed || !Std.isOfType(sink, KnowledgeRevisions))
			return Future.resolved(markResumed(revision));
		return (cast sink : KnowledgeRevisions).revision(namespace, source).map(stored -> markResumed(stored > revision ? stored : revision));
	}

	function markResumed(value:Int):Unit {
		resumed = true;
		revision = value;
		return Unit.Nothing;
	}

	function publish():Future<Unit> {
		// Capture and snapshot checks throw strings, which futures do not catch.
		final staged = try changes() catch (error:Exception) return Future.rejected(error) catch (error:Dynamic) return
			Future.rejected(new Exception(Std.string(error)));
		return send(staged, 0);
	}

	function changes():Array<Staged> {
		final staged:Array<Staged> = [];
		final taken = new Map<String, Bool>();
		function stage(key:String, snapshot:Null<KnowledgeSnapshot>, current:Null<KnowledgeData>) {
			if (snapshot != null && !taken.exists(key)) {
				taken.set(key, true);
				staged.push({key: key, snapshot: snapshot, current: current});
			}
		}
		function capture(snapshot:KnowledgeSnapshot):String {
			final data = snapshot.data(), key = KnowledgeSnapshot.key(data.schema.name, data.id);
			stage(key, difference(known.get(key), data, snapshot), data);
			return key;
		}
		function remove(key:String)
			stage(key, tombstone(known.get(key)), null);

		final keys = [for (key in entries.keys()) key];
		keys.sort(Reflect.compare);
		for (key in keys) {
			final entry = entries.get(key);
			if (entry.removed) {
				remove(key);
				continue;
			}
			if (capture(entry.capture()) != key)
				throw new Exception("a tracked value changed its identity; untrack it and track it again");
		}
		if (!annotated)
			return staged;

		final forgotten = @:privateAccess KnowledgeRegistry.since(forgottenNext);
		forgottenNext = forgotten.next;
		@:privateAccess KnowledgeRegistry.trim();
		for (owner in forgotten.owners) {
			final state = instances.get(owner);
			if (state != null) {
				instances.remove(owner);
				remove(state.key);
			}
		}
		final registered = @:privateAccess KnowledgeRegistry.instances;
		if (registered != null)
			for (owner in registered.keys()) {
				final entry = registered.get(owner), state = instances.get(owner);
				if (state != null && !entry.mutable && state.write == entry.write)
					continue;
				final key = capture(entry.capture());
				// A changed identity is a new entity, and the old one is removed.
				if (state != null && state.key != key)
					remove(state.key);
				instances.set(owner, {write: entry.write, key: key});
			}
		final sources = @:privateAccess KnowledgeRegistry.sources;
		if (sources != null)
			for (index in 0...sources.length) {
				final members = sources[index]();
				// A field without a value, such as an asset that is not loaded, keeps what was published.
				if (members == null)
					continue;
				final now = [for (snapshot in members) capture(snapshot)];
				if (index < watched.length)
					for (key in watched[index])
						if (now.indexOf(key) < 0)
							remove(key);
				watched[index] = now;
			}
		return staged;
	}

	// Sends the staged snapshots from `start` in batches within the size limits, one revision each.
	function send(staged:Array<Staged>, start:Int):Future<Unit> {
		if (start >= staged.length)
			return Future.resolved(Unit.Nothing);
		final chunk:Array<Staged> = [];
		var bytes = 0;
		var index = start;
		while (index < staged.length && chunk.length < BATCH_SNAPSHOTS) {
			final size = Json.stringify(staged[index].snapshot.data()).length + 1;
			if (chunk.length > 0 && bytes + size > BATCH_BYTES)
				break;
			bytes += size;
			chunk.push(staged[index++]);
		}
		final next = revision + 1, snapshots = [for (item in chunk) item.snapshot];
		try {
			// A batch that its constructor rejects never reaches the sink, so it needs no retry.
			new KnowledgeBatch(namespace, source, next, snapshots);
		} catch (error:Exception) {
			return Future.rejected(error);
		} catch (error:Dynamic) {
			return Future.rejected(new Exception(Std.string(error)));
		}
		return knowledge.publish(next, snapshots)
			.map(_ -> {
				revision = next;
				commit(chunk);
				return Unit.Nothing;
			})
			.recover(error -> {
				// The publisher keeps the batch, and the next flush sends it again with this revision.
				revision = next;
				failed = chunk;
				throw error;
			})
			.flatMap(_ -> send(staged, index));
	}

	// Records what the sink accepted, which later flushes compare with.
	function commit(chunk:Array<Staged>):Void {
		for (item in chunk) {
			if (item.current == null) {
				known.remove(item.key);
				final entry = entries.get(item.key);
				if (entry != null && entry.removed)
					entries.remove(item.key);
			} else
				known.set(item.key, item.current);
		}
	}

	// The tombstone of an entity that the sink accepted, or null for one it never saw.
	static function tombstone(previous:Null<KnowledgeData>):Null<KnowledgeSnapshot>
		return previous == null ? null : new KnowledgeSnapshot(previous.schema, previous.id, {}, [], null, null, true);

	// The snapshot to publish for `current`, or null when nothing changed since `previous`.
	static function difference(previous:Null<KnowledgeData>, current:KnowledgeData, complete:KnowledgeSnapshot):Null<KnowledgeSnapshot> {
		if (previous == null
			|| Json.stringify(previous.schema) != Json.stringify(current.schema)
			|| Json.stringify(previous.asset) != Json.stringify(current.asset))
			return complete;
		final schema = current.schema;
		final fields:Array<String> = [];
		for (fact in schema.facts)
			if (Json.stringify(Reflect.field(previous.facts, fact.name)) != Json.stringify(Reflect.field(current.facts, fact.name)))
				fields.push(fact.name);
		for (index in 0...schema.relations.length)
			if (previous.links[index].join("\n") != current.links[index].join("\n"))
				fields.push(schema.relations[index].name);
		// A changed position is published with the relation that names its world.
		final spatial = schema.spatial;
		if (spatial != null && Json.stringify(previous.bounds) != Json.stringify(current.bounds) && fields.indexOf(spatial.relation) < 0)
			fields.push(spatial.relation);
		if (fields.length == 0)
			return null;
		if (fields.length == schema.facts.length + schema.relations.length)
			return complete;
		final facts:Dynamic = {};
		for (fact in schema.facts)
			if (fields.indexOf(fact.name) >= 0)
				Reflect.setField(facts, fact.name, Reflect.field(current.facts, fact.name));
		final links = [
			for (index in 0...schema.relations.length)
				fields.indexOf(schema.relations[index].name) >= 0 ? current.links[index] : []
		];
		final bounds = spatial != null && fields.indexOf(spatial.relation) >= 0 ? current.bounds : null;
		return new KnowledgeSnapshot(schema, current.id, facts, links, bounds, null, false, fields);
	}
}

private typedef Tracked = {
	var capture:Null<() -> KnowledgeSnapshot>;
	var removed:Bool;
}

private typedef Staged = {
	var key:String;
	var snapshot:KnowledgeSnapshot;
	var current:Null<KnowledgeData>;
}
