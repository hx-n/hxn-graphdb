import hxn.Future;
import hxn.Unit;
import hxn.graphdb.KnowledgeGraph;
import hxn.graphdb.KnowledgeTracker;
import Models;

/** Tracks lore, a world and an NPC in an embedded graph, and lets the tracker publish their changes. **/
class TrackedGraphExample {
	public static final namespace = "campaign/tracked";

	public static function run(graph:KnowledgeGraph):Future<Unit> {
		final ruin:Lore = {id: "ruin", title: "The sealed ruin", text: "A seal guards the valley."};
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
		final tracker = new KnowledgeTracker(namespace, "game", graph);
		// The graph needs the schema of each relation's target, so the lore is tracked too.
		tracker.track(ruin);
		tracker.track(north);
		tracker.track(sage);
		return tracker.flush().flatMap(_ -> {
			// The tracker finds what changed. Only the goal and the position go out.
			sage.goal = "Study the seal";
			sage.position.x = 30;
			return tracker.flush();
		}).flatMap(_ -> {
			return graph.query("MATCH (n:Npc) WHERE n._hxn_namespace = $scope RETURN n.name, n.goal, n._hxn_min_x", {scope: namespace});
		}).flatMap(result -> {
			final row = result.rows[0];
			require(row[0] == "Sage" && row[1] == "Study the seal" && row[2] == 30, "the tracker publishes the changed fields");
			require(tracker.revision == 2, "the tracker numbers its batches");
			// A new tracker, as after a restart, continues from the revision that the graph stored.
			final restarted = new KnowledgeTracker(namespace, "game", graph);
			restarted.track(ruin);
			restarted.track(north);
			restarted.track(sage);
			north.name = "The north";
			return restarted.flush().map(_ -> restarted.revision);
		}).flatMap(revision -> {
			require(revision == 3, "the numbering continues after a restart");
			return graph.revision(namespace, "game");
		}).map(stored -> {
			require(stored == 3, "the graph stores the last revision of the source");
			return Unit.Nothing;
		});
	}

	static function require(value:Bool, message:String):Void {
		if (!value)
			throw message;
	}
}
