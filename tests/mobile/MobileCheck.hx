import hxn.file.Storage;

/** Writes a graph checkpoint on the first launch, and restores it on the next one. **/
#if (android && cpp)
@:buildXml('<include name="${hxn_mobile_xml}"/>')
#end
class MobileCheck {
	static function main():Void {
		final nonce = haxe.Resource.getString("mobile-nonce");
		final marker = new Storage("org.hxn.knowledge.example");
		final expectedJit = #if (hxn_graphdb_jit == "on") true #else false #end;
		var phase = "";
		marker.getPreference("graph-nonce")
			.flatMap(previous -> {
				phase = previous.found ? "reopen" : "write";
				if (previous.found && previous.value != nonce)
					throw "graph app retained another test's data";
				return previous.found ? Main.restore(null, expectedJit) : EmbeddedGraphExample.run(null, expectedJit);
			})
			.flatMap(_ -> marker.setPreference("graph-nonce", nonce))
			.then(_ -> {
				marker.close();
				Sys.println("PASS: mobile graph " + phase + " " + nonce);
				#if !hxn_mobile_android
				hxn.Loop.exit(0);
				#end
			}, error -> {
				Sys.stderr().writeString(Std.string(error) + "\n");
				hxn.Loop.exit(1);
			});
	}
}
