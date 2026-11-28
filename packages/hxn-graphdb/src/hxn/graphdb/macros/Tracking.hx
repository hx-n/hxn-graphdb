package hxn.graphdb.macros;

#if macro
import haxe.macro.Compiler;
import haxe.macro.Context;
import haxe.macro.Expr;

/**
	Registers `@:tracked` values with `hxn.graphdb.KnowledgeRegistry`.

	On a `@:knowledge` class, each annotated field without `final` becomes a
	property whose setter marks the instance written, and the end of the
	constructor registers the instance. After `Knowledge.forget`, the instance
	does not register again. On a static field, the class registers
	the field when it initializes. A static field of type `Array` or `Map`
	registers its members.
**/
class Tracking {
	/** Adds the build macro to every class. `extraParams.hxml` runs this. **/
	public static function register():Void
		Compiler.addGlobalMetadata("", "@:build(hxn.graphdb.macros.Tracking.build())", true, true, false);

	public static function build():Null<Array<Field>> {
		final local = Context.getLocalClass();
		if (local == null)
			return null;
		final definition = local.get();
		if (definition.isInterface || definition.isExtern)
			return null;
		final fields = Context.getBuildFields();
		final trackedClass = definition.meta.has(":tracked");
		final statics = [
			for (field in fields)
				if (field.access.indexOf(AStatic) >= 0 && has(field, ":tracked")) field
		];
		if (!trackedClass && statics.length == 0) {
			for (field in fields)
				if (has(field, ":tracked"))
					Context.error("@:tracked on a field needs a static field, or @:tracked on its class", field.pos);
			return null;
		}
		if (trackedClass)
			instances(definition, fields);
		if (statics.length > 0)
			initialize(fields, [for (field in statics) watch(field)]);
		return fields;
	}

	// Gives each annotated field a setter that marks the instance written, and registers it in the constructor.
	static function instances(definition:haxe.macro.Type.ClassType, fields:Array<Field>):Void {
		if (!definition.meta.has(":knowledge"))
			Context.error("@:tracked on a class needs @:knowledge on it", definition.pos);
		final annotated = [
			for (field in fields)
				if (field.access.indexOf(AStatic) < 0
					&& [":identity", ":fact", ":relation", ":spatial"].filter(name -> has(field, name)).length > 0) field
		];
		var mutable = false;
		for (field in annotated)
			switch (field.kind) {
				case FVar(type, _) | FProp(_, _, type, _):
					if (type == null)
						Context.error("a tracked field declares its type", field.pos);
					if (changesInPlace(type))
						mutable = true;
				case FFun(_):
			}
		// A forgotten instance stays out of the registry, even after later writes.
		final record = macro if (!__hxnKnowledgeForgotten) hxn.graphdb.KnowledgeRegistry.written(this, __hxnKnowledgeCapture, $v{mutable});
		final added:Array<Field> = [
			{
				name: "__hxnKnowledgeForgotten",
				access: [APublic],
				pos: definition.pos,
				meta: [{name: ":noCompletion", pos: definition.pos}],
				kind: FVar(macro :Bool, macro false)
			}
		];
		for (field in annotated) {
			if (field.access.indexOf(AFinal) >= 0)
				continue;
			switch (field.kind) {
				case FVar(type, value):
					field.kind = FProp("default", "set", type, value);
					final name = field.name;
					added.push({
						name: "set_" + name,
						access: [APrivate],
						pos: field.pos,
						meta: [{name: ":noCompletion", pos: field.pos}],
						kind: FFun({
							args: [{name: "value", type: type}],
							ret: type,
							expr: macro {
								this.$name = value;
								$record;
								return value;
							}
						})
					});
				case FProp(_, _, _, _):
					Context.error("a tracked field is a plain variable; its setter is generated", field.pos);
				case FFun(_):
			}
		}
		added.push({
			name: "__hxnKnowledgeCapture",
			access: [APrivate],
			pos: definition.pos,
			meta: [{name: ":noCompletion", pos: definition.pos}],
			kind: FFun({args: [], ret: macro :hxn.graphdb.KnowledgeSnapshot, expr: macro return hxn.graphdb.Knowledge.capture(this)})
		});
		for (field in fields)
			if (field.name == "new")
				switch (field.kind) {
					case FFun(constructor):
						// The constructor's own writes come first, then the instance registers.
						constructor.expr = macro {
							${constructor.expr};
							$record;
						};
					case _:
				}
		for (field in added)
			fields.push(field);
	}

	// The registration of a static field or collection, which the class makes when it initializes.
	static function watch(field:Field):Expr {
		final type = switch (field.kind) {
			case FVar(type, _) | FProp(_, _, type, _): type;
			case FFun(_): Context.error("@:tracked marks a variable", field.pos);
		};
		if (type == null)
			Context.error("a tracked static field declares its type", field.pos);
		final access = macro $i{field.name};
		// Reading a field that has no value yet, such as an asset before it loads, gives null.
		final present = macro((try $access catch (_:Dynamic) null) != null);
		return if (collection(type)) macro hxn.graphdb.KnowledgeRegistry.watch(() ->
			$present? [for (member in $access) hxn.graphdb.Knowledge.capture(member)]:null); else macro hxn.graphdb.KnowledgeRegistry.watch(() ->
			$present? [hxn.graphdb.Knowledge.capture($access)]:null);
	}

	// Puts the registrations at the start of the class's `__init__`, which it adds if needed.
	static function initialize(fields:Array<Field>, registrations:Array<Expr>):Void {
		final body = macro $b{registrations};
		for (field in fields)
			if (field.name == "__init__")
				switch (field.kind) {
					case FFun(init):
						init.expr = macro {
							$body;
							${init.expr};
						};
						return;
					case _:
				}
		fields.push({
			name: "__init__",
			access: [AStatic],
			pos: Context.currentPos(),
			kind: FFun({args: [], ret: macro :Void, expr: body})
		});
	}

	// Whether a value of this type can change without a write to the field: arrays, structures and other types.
	static function changesInPlace(type:ComplexType):Bool
		return switch (type) {
			case TPath({name: "String" | "Int" | "Float" | "Bool", pack: []}): false;
			case TPath({name: "KnowledgeRef"}): false;
			case TPath({name: "Null", params: [TPType(inner)]}): changesInPlace(inner);
			case TParent(inner) | TOptional(inner) | TNamed(_, inner): changesInPlace(inner);
			case _: true;
		};

	static function collection(type:ComplexType):Bool
		return switch (type) {
			case TPath({name: "Array" | "Map" | "StringMap" | "IntMap" | "ObjectMap"}): true;
			case TPath({name: "Null", params: [TPType(inner)]}) | TParent(inner): collection(inner);
			case _: false;
		};

	static function has(field:Field, name:String):Bool
		return field.meta != null && Lambda.exists(field.meta, entry -> entry.name == name);
}
#end
