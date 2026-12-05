extends RefCounted
## Find objects that provide the saved values requested by a set of conditions.

const Conditions := preload("res://src/content/condition_decl.gd")
const Functions := preload("res://src/content/function_decl.gd")
const Steps := preload("res://src/content/step_decl.gd")
const Maps := preload("res://src/map/map_store.gd")
const Assets := preload("res://src/assets/asset_decl.gd")

static func find(manifest: Dictionary, rules: Array, current: Dictionary, read_content: Callable) -> Array[Dictionary]:
	var queries: Array[Dictionary] = []
	for rule: Dictionary in rules:
		var condition := Conditions.condition_decl(manifest, str(rule.get("condition", "")))
		var source: Dictionary = condition.get("editorSource", {})
		var fields: Array = condition.get("fields", [])
		if source.is_empty() or fields.is_empty() or rule.get("negate", false):
			continue
		var value = rule.get("fields", {}).get(fields[0].code)
		if value == null or value == "":
			continue
		var label := str(value)
		for option: Dictionary in fields[0].get("options", []):
			if option.get("v") == value:
				label = str(option.get("t", value))
				break
		var step_id := str(source.get("step", ""))
		var function_id := str(source.get("function", ""))
		var records: Array = Steps.step_decl(manifest, step_id).get("fields", []) if not step_id.is_empty() \
			else Functions.function_fields(manifest, function_id)
		var code := ""
		for field: Dictionary in records:
			if field.id == source.field:
				code = field.code
				break
		if code != "":
			queries.append({"value": value, "label": label, "fn": function_id,
				"step": str(Steps.step_decl(manifest, step_id).get("code", "")), "field": code, "sources": []})
	if queries.is_empty():
		return queries
	var names := Maps.code_map(manifest)
	var current_code: String = current.get("meta", {}).get("code", "")
	var cache := {}
	for map_code: String in names:
		var data: Dictionary = current if map_code == current_code else Maps.read(manifest, names[map_code])
		for instance: Dictionary in data.get("objects", []):
			var code := str(instance.get("code", ""))
			for binding: Dictionary in instance.get("functions", []):
				var cid := str(binding.get("content", ""))
				if code.is_empty() or cid.is_empty() or not binding.get("enabled", true):
					continue
				var fn := Functions.fn_id_of(manifest, str(binding.get("fn", "")))
				var token := [fn, cid]
				if not cache.has(token):
					cache[token] = read_content.call(fn, cid)
				var entry: Dictionary = cache[token]
				if entry.is_empty():
					continue
				for query: Dictionary in queries:
					if _provides(query, fn, entry):
						var name := str(entry.get("name", ""))
						query.sources.append({"map": map_code, "instance": code,
							"label": "%s · %s" % [names[map_code], name if not name.is_empty() else Assets.label(manifest, instance.asset)]})
	return queries

static func _provides(query: Dictionary, function_id: String, entry: Dictionary) -> bool:
	if query.fn != "":
		return function_id == query.fn and entry.get("fields", {}).get(query.field) == query.value
	for step: Dictionary in entry.get("steps", []):
		if step.get("step") == query.step and step.get("fields", {}).get(query.field) == query.value:
			return true
	return false
