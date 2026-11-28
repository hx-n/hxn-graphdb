import hxn.Future;
import hxn.Unit;
import hxn.graphdb.*;

/** Checks that @:tracked classes, static fields and collections reach a tracker without track(). **/
class AnnotatedCheck {
	static function main():Void {
		final first = new Hero("first", 1);
		final sink = new MemoryKnowledgeSink();
		final tracker = new KnowledgeTracker("campaign/annotated", "game", sink);
		final manual = new KnowledgeTracker("campaign/manual", "game", sink, 0, 0, false);
		Places.rooms.push(new Room("hall", "Hall"));
		Places.rooms.push(new Room("cellar", "Cellar"));
		await(tracker.flush());
		check(tracker.revision == 1, "the first flush publishes the registered values");
		check(sink.get("campaign/annotated", "Hero", "first").facts.level == 1, "an instance registered at construction, before the tracker existed");
		check(sink.get("campaign/annotated", "Room", "hall") != null && sink.get("campaign/annotated", "Area", "north") != null,
			"instances and collection members arrive");
		check(sink.get("campaign/annotated", "Area", "home") == null, "a static field without a value is skipped");

		await(tracker.flush());
		check(tracker.revision == 1, "nothing changed, so nothing is published");

		first.level = 2;
		await(tracker.flush());
		check(tracker.revision == 2 && sink.get("campaign/annotated", "Hero", "first").facts.level == 2, "a write publishes the change");

		Places.rooms[0].exits.push("cellar");
		await(tracker.flush());
		check(sink.related("campaign/annotated", "Room", "hall", "EXIT").length == 1, "an array changed in place is found");

		Places.areas.push({id: "south", name: "South"});
		Places.areas.shift();
		Places.home = {id: "home", name: "Home"};
		await(tracker.flush());
		check(sink.get("campaign/annotated", "Area", "south") != null, "a member added to a collection is published");
		check(sink.get("campaign/annotated", "Area", "north") == null, "a member removed from a collection gets a tombstone");
		check(sink.get("campaign/annotated", "Area", "home") != null, "a static field is published once it has a value");

		final second = new Hero("second", 5);
		second.id = "renamed";
		await(tracker.flush());
		check(sink.get("campaign/annotated", "Hero", "renamed") != null, "a new instance is published under its identity");

		second.id = "again";
		await(tracker.flush());
		check(sink.get("campaign/annotated", "Hero", "renamed") == null && sink.get("campaign/annotated", "Hero", "again") != null,
			"a changed identity removes the old entity and publishes the new one");

		Knowledge.forget(first);
		await(tracker.flush());
		check(sink.get("campaign/annotated", "Hero", "first") == null, "a forgotten instance gets a tombstone");
		first.level = 3;
		final before = tracker.revision;
		await(tracker.flush());
		check(tracker.revision == before, "a forgotten instance is no longer published");

		await(manual.flush());
		check(manual.revision == 0, "a tracker created without annotated publishes nothing that annotations register");
		tracker.close();
		manual.close();
		Sys.println("PASS: @:tracked classes, static fields and collections publish their writes, members and removals");
	}

	static function await(future:Future<Unit>):Void {
		var settled = false;
		future.then(_ -> settled = true, error -> throw error);
		check(settled, "the flush settled at once");
	}

	static function check(value:Bool, message:String):Void {
		if (!value)
			throw message;
	}
}

@:knowledge("Hero") @:tracked
class Hero {
	@:identity public var id:String;
	@:fact public var level:Int;
	@:fact public var title:String;

	public var secret:String;

	public function new(id:String, level:Int) {
		this.id = id;
		this.level = level;
		title = "Novice";
		secret = "hidden";
	}
}

@:knowledge("Room") @:tracked
class Room {
	@:identity public final id:String;
	@:fact public var name:String;
	@:relation("EXIT") public var exits:Array<KnowledgeRef<Room>>;

	public function new(id:String, name:String) {
		this.id = id;
		this.name = name;
		exits = [];
	}
}

@:knowledge("Area")
typedef Area = {
	@:identity var id:String;
	@:fact var name:String;
}

class Places {
	public static final rooms:Array<Room> = [];
	@:tracked public static final areas:Array<Area> = [{id: "north", name: "North"}];
	@:tracked public static var home:Null<Area>;
}
