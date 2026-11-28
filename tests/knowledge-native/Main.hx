import hxn.Future;
import hxn.Unit;
import hxn.graphdb.KnowledgeGraph;
import hxn.graphdb.KnowledgeTracker;
import hxn.file.Storage;
import hxn.file.StorageOptions;

class Main {
	static function main():Void {
		final options:StorageOptions = #if (!wasm && !emscripten && !hxn_file_mobile) {dataRoot: haxe.io.Path.join([haxe.io.Path.directory(Sys.programPath()), "graph-data"])} #else null #end;
		final expected:Null<Bool> = #if (hxn_graphdb_jit == "on") true #elseif (hxn_graphdb_jit == "off") false #else null #end;
		final result = #if (!wasm && !emscripten && !hxn_file_mobile) Sys.args().indexOf("--restore-only") >= 0 ? restore(options, expected) : #end
		EmbeddedGraphExample.run(options, expected).flatMap(_ -> tracked());
		result.then(_ -> {
			Sys.println("PASS: embedded Haxe graph API and annotation scenario");
			hxn.Loop.exit(0);
		}, error -> {
			Sys.stderr().writeString(Std.string(error) + "\n");
			Sys.exit(1);
		});
	}

	// Tracks values in a new graph, and checks that a tracker with an interval flushes by itself.
	static function tracked():Future<Unit> {
		var graph:KnowledgeGraph = null;
		return KnowledgeGraph.open().flatMap(value -> {
			graph = value;
			return TrackedGraphExample.run(graph);
		}).flatMap(_ -> {
			final south:Models.World = {id: "south", name: "South"};
			final timed = new KnowledgeTracker(TrackedGraphExample.namespace, "timer", graph, 0.05);
			timed.track(south);
			return delay(500).map(_ -> {
				timed.close();
				if (timed.revision != 1)
					throw "the tracker with an interval did not flush";
				return Unit.Nothing;
			});
		}).flatMap(_ -> {
			// A @:tracked instance reaches a tracker that it was never given.
			final guard = new Guard("gate", "Watch the gate");
			final annotated = new KnowledgeTracker("campaign/annotated", "game", graph);
			return annotated.flush().flatMap(_ -> {
				guard.goal = "Open the gate";
				return annotated.flush();
			}).flatMap(_ -> {
				annotated.close();
				return graph.query("MATCH (g:Guard) WHERE g._hxn_namespace = 'campaign/annotated' RETURN g.goal");
			});
		}).flatMap(result -> {
			if (result.rows.length != 1 || result.rows[0][0] != "Open the gate")
				throw "the @:tracked instance did not publish its write";
			Sys.println("PASS: tracked knowledge in the embedded graph");
			return graph.close();
		});
	}

	static function delay(milliseconds:Int):Future<Unit> {
		final done = new Future<Unit>();
		var stop:() -> Void = null;
		stop = hxn.graphdb.Repeat.start(milliseconds, () -> {
			stop();
			@:privateAccess done.settle(Unit.Nothing, null);
		});
		return done;
	}

	public static function restore(options:StorageOptions, expected:Null<Bool>):Future<Unit> {
		final files = new Storage("org.hxn.knowledge.example", options);
		var graph:KnowledgeGraph = null;
		return KnowledgeGraph.load(files, "graph/checkpoint.json")
			.flatMap(value -> {
				graph = value;
				if (expected != null && graph.jit != expected)
					throw "wrong restored graph build";
				Sys.println("restored graph JIT: " + graph.jit);
				return graph.query("MATCH (npc:Npc) WHERE npc._hxn_deleted = false RETURN npc.id");
			})
			.flatMap(result -> {
				if (result.rows.length != 4)
					throw "cross-build checkpoint lost entities";
				return graph.close();
			})
			.map(_ -> {
				files.close();
				return Unit.Nothing;
			});
	}
}

@:knowledge("Guard") @:tracked
class Guard {
	@:identity public final id:String;
	@:fact public var goal:String;

	public function new(id:String, goal:String) {
		this.id = id;
		this.goal = goal;
	}
}
