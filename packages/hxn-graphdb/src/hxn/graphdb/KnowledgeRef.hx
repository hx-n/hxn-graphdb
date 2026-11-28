package hxn.graphdb;

/**
	A stable semantic ID whose target schema is checked by the knowledge macro.
	`@:assetValue` lets hxn-assets decode it from JSON as its underlying String.
**/
@:assetValue
abstract KnowledgeRef<T>(String) from String to String {
	public inline function new(id:String)
		this = id;
}
