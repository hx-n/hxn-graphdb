package hxn.graphdb;

import hxn.Future;

/**
	A sink that reports the last revision it accepted from a source, so that a
	`KnowledgeTracker` continues the numbering after a restart.
**/
interface KnowledgeRevisions {
	/** The last accepted revision of `source` in `namespace`, or 0 before the first. **/
	public function revision(namespace:String, source:String):Future<Int>;
}
