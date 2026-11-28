import haxe.Exception;
import hxn.Future;
import hxn.Unit;
import hxn.graphdb.*;
import Models;

/** Checks that KnowledgeTracker publishes new, changed and removed entities with automatic revisions. **/
class TrackerCheck {
	static function main():Void {
		final sink = new RecordingSink();
		final tracker = new KnowledgeTracker("campaign/one", "game", sink);
		final lore:Lore = {id: "ruin", title: "The sealed ruin", text: "A seal guards the valley."};
		final north:World = {id: "north", name: "North"};
		final sage:Npc = {
			id: "sage",
			name: "Sage",
			goal: "Guard the seal",
			memories: [],
			knowledge: ["ruin"],
			world: "north",
			position: {x: 1, y: 2, z: 0},
			privatePrompt: "Hidden"
		};
		tracker.track(lore);
		tracker.track(north);
		tracker.track(sage);
		await(tracker.flush());
		check(sink.batches.length == 1 && sink.last().revision == 1 && sink.last().version == 1, "the first flush publishes complete snapshots at revision 1");
		check(sink.last().nodes.length == 3
			&& sink.memory.get("campaign/one", "Npc", "sage").facts.goal == "Guard the seal", "every tracked entity arrives");

		await(tracker.flush());
		check(sink.batches.length == 1, "a flush without changes publishes nothing");

		sage.goal = "Study the seal";
		sage.privatePrompt = "Changed";
		await(tracker.flush());
		final goal = sink.last();
		check(goal.revision == 2 && goal.version == 2 && goal.nodes.length == 1, "a changed fact goes out as one partial snapshot");
		check(goal.nodes[0].fields.join(",") == "goal"
			&& goal.nodes[0].bounds == null, "the partial snapshot selects only the changed fact");
		check(sink.memory.get("campaign/one", "Npc", "sage").facts.name == "Sage", "the unchanged facts keep their stored values");

		sage.position.x = 40;
		await(tracker.flush());
		final moved = sink.last().nodes[0];
		check(moved.fields.join(",") == "IN_WORLD" && moved.bounds.minX == 40, "a moved entity publishes its position with its world");

		sage.knowledge = [];
		sage.memories = ["Saw the seal break"];
		await(tracker.flush());
		check(sink.last().nodes[0].fields.join(",") == "KNOWS,memories", "changed relations and array facts are compared");
		check(sink.memory.related("campaign/one", "Npc", "sage", "KNOWS").length == 0, "an emptied relation is published");

		tracker.untrack(lore);
		await(tracker.flush());
		check(sink.last().nodes.length == 1 && sink.last().nodes[0].deleted, "an untracked entity publishes its tombstone");
		await(tracker.flush());
		check(sink.last().revision == 5, "a tombstone is published once");

		// A second tracker on the same sink continues from the revision that the sink accepted.
		final resumed = new KnowledgeTracker("campaign/one", "game", sink);
		resumed.track(north);
		await(resumed.flush());
		check(sink.last().revision == 6 && resumed.revision == 6, "numbering continues from the sink's revision");

		// A failed batch is sent again, at the same revision, before newer changes.
		sink.failures = 1;
		north.name = "Far north";
		failsWith(resumed.flush(), "sink offline");
		check(sink.batches.length == 7 && resumed.revision == 7, "the failed batch reached the sink once");
		north.name = "The far north";
		await(resumed.flush());
		check(sink.batches[7].revision == 7
			&& sink.batches[7].nodes[0].facts.name == "Far north", "the next flush retries the failed batch first");
		check(sink.batches[8].revision == 8
			&& sink.batches[8].nodes[0].facts.name == "The far north", "then it publishes the newer change");

		// Many entities go out in batches within the limits, each with its own revision.
		final crowd = new KnowledgeTracker("campaign/crowd", "game", sink);
		final worlds:Array<World> = [for (index in 0...300) {id: "w" + index, name: "World " + index}];
		for (world in worlds)
			crowd.track(world);
		final before = sink.batches.length;
		await(crowd.flush());
		check(sink.batches.length == before + 2
			&& sink.batches[before].nodes.length == 256
			&& sink.last().revision == 2, "300 entities go out in two batches");

		// Flushes that start together run one after the other.
		final paced = new DelayedSink();
		final serial = new KnowledgeTracker("campaign/serial", "game", paced);
		serial.track(north);
		final first = serial.flush();
		north.name = "North again";
		final second = serial.flush();
		check(paced.pending.length == 1, "the second flush waits for the first");
		paced.settle();
		check(paced.pending.length == 1, "the second flush starts after the first completes");
		paced.settle();
		await(first);
		await(second);
		check(paced.revisions.join(",") == "1,2", "the serialized flushes use consecutive revisions");

		final unstable:World = {id: "first", name: "Unstable"};
		serial.track(unstable);
		unstable.id = "second";
		failsWith(serial.flush(), "changed its identity");

		Sys.println("PASS: knowledge tracker publishes complete, partial and removed entities with automatic revisions and retries");
	}

	static function await(future:Future<Unit>):Void {
		var settled = false;
		future.then(_ -> settled = true, error -> throw error);
		check(settled, "the flush settled at once");
	}

	static function failsWith(future:Future<Unit>, message:String):Void {
		var failure:Null<String> = null;
		future.then(_ -> throw "the flush should fail", error -> failure = error.message);
		check(failure != null && failure.indexOf(message) >= 0, "the flush failed with: " + message + " (got " + failure + ")");
	}

	static function check(value:Bool, message:String):Void {
		if (!value)
			throw message;
	}
}

/** A memory sink that records each batch it accepts, and can fail on request. **/
private class RecordingSink implements KnowledgeSink implements KnowledgeRevisions {
	public final memory = new MemoryKnowledgeSink();
	public final batches:Array<KnowledgeBatch.KnowledgeBatchData> = [];
	public var failures = 0;

	public function new() {}

	public function apply(batch:KnowledgeBatch):Future<Unit> {
		batches.push(batch.data());
		if (failures > 0) {
			failures--;
			return Future.rejected(new Exception("sink offline"));
		}
		return memory.apply(batch);
	}

	public function revision(namespace:String, source:String):Future<Int>
		return memory.revision(namespace, source);

	public function last():KnowledgeBatch.KnowledgeBatchData
		return batches[batches.length - 1];
}

/** A sink whose batches settle when the test says so. **/
private class DelayedSink implements KnowledgeSink {
	public final pending:Array<{batch:KnowledgeBatch, settle:() -> Void}> = [];
	public final revisions:Array<Int> = [];

	public function new() {}

	public function apply(batch:KnowledgeBatch):Future<Unit> {
		final result = new Future<Unit>();
		pending.push({batch: batch, settle: () -> @:privateAccess result.settle(Unit.Nothing, null)});
		return result;
	}

	public function settle():Void {
		final next = pending.shift();
		revisions.push(next.batch.revision);
		next.settle();
	}
}
