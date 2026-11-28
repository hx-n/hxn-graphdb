package hxn.graphdb;

/**
	Calls a function every `milliseconds` until it is stopped. It is a
	`haxe.Timer`, except in an hxcpp program compiled with Emscripten, where
	the Haxe event loop runs only while hxn delivers work. There it schedules
	each call on the host's event loop with `emscripten_async_call`.
**/
#if (cpp && emscripten)
@:cppFileCode("#include <emscripten.h>\n#include <stdint.h>")
#end
@:noCompletion class Repeat {
	#if (cpp && emscripten)
	static final active = new Map<Int, {milliseconds:Int, call:() -> Void}>();
	static var count = 0;
	#end

	/** Starts the calls, and returns the function that stops them. **/
	public static function start(milliseconds:Int, call:() -> Void):() -> Void {
		#if (cpp && emscripten)
		final id = ++count;
		active.set(id, {milliseconds: milliseconds, call: call});
		schedule(id, milliseconds);
		return () -> active.remove(id);
		#else
		final timer = new haxe.Timer(milliseconds);
		timer.run = call;
		return timer.stop;
		#end
	}

	#if (cpp && emscripten)
	static function schedule(id:Int, milliseconds:Int):Void
		untyped __cpp__("emscripten_async_call([](void *id) { hx::NativeAttach attach; ::hxn::graphdb::Repeat_obj::fire((int)(intptr_t)id); }, (void *)(intptr_t){0}, {1})",
			id, milliseconds);

	@:keep static function fire(id:Int):Void {
		final entry = active.get(id);
		if (entry == null)
			return;
		schedule(id, entry.milliseconds);
		entry.call();
	}
	#end
}
