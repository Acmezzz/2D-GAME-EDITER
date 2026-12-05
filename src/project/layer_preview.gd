extends RefCounted
## Resolve a map's preview from its enabled function binding and content fields.
const Functions := preload("res://src/content/function_decl.gd")
const Content := preload("res://src/content/content_store.gd")

static func variants(manifest: Dictionary, document: Dictionary, read_staged := Callable()) -> Dictionary:
	var spec = manifest.get("layerPreview", {})
	if not spec is Dictionary or not spec.get("variants") is Dictionary:
		return {}
	var function_id := str(spec.function)
	var function_code := Functions.fn_code(manifest, function_id)
	if function_code.is_empty():
		return {}
	var declaration := {}
	for field: Dictionary in Functions.function_fields(manifest, function_id):
		declaration[field.id] = field.code
	for object: Dictionary in document.get("objects", []):
		for binding: Dictionary in object.get("functions", []):
			if binding.get("fn") != function_code or not binding.get("enabled", true):
				continue
			var cid := str(binding.get("content", ""))
			if cid.is_empty():
				continue
			var entry: Dictionary = read_staged.call(function_id, cid) if read_staged.is_valid() else Content.read(manifest, function_id, cid)
			if entry.is_empty():
				continue
			var fields: Dictionary = entry.get("fields", {})
			var result := {}
			for id: String in spec.variants:
				var variant: Dictionary = spec.variants[id]
				var layers: Array[String] = []
				for field: String in variant.layers:
					var layer := str(fields.get(declaration.get(field, ""), ""))
					if not layer.is_empty():
						layers.append(layer)
				result[id] = {
					"name": fields.get(declaration.get(variant.nameField, ""), id),
					"layers": layers,
					"collisions": variant.get("collisions", []),
				}
			return result
	return {}

static func excluded(variants_by_id: Dictionary, active: String, key: String) -> Array:
	if not variants_by_id.has(active):
		return []
	var keep: Array = variants_by_id[active][key]
	var hidden: Array = []
	for variant: Dictionary in variants_by_id.values():
		for value in variant[key]:
			if not keep.has(value) and not hidden.has(value):
				hidden.append(value)
	return hidden

static func layer_variant(variants_by_id: Dictionary, layer_id: String) -> String:
	var match_id := ""
	for id: String in variants_by_id:
		if layer_id not in variants_by_id[id].layers:
			continue
		if not match_id.is_empty():
			return ""
		match_id = id
	return match_id

static func conflicts(manifest: Dictionary, source: Dictionary, read: Callable) -> Array[Dictionary]:
	var phases := variants(manifest, source)
	if phases.is_empty():
		return []
	var spec: Dictionary = manifest.layerPreview
	var condition_id := str(spec.get("condition", ""))
	var condition := preload("res://src/content/condition_decl.gd").condition_decl(manifest, condition_id)
	var field_code := ""
	for field: Dictionary in condition.get("fields", []):
		if field.id == spec.get("conditionField", ""):
			field_code = field.code
	if field_code.is_empty():
		return []
	var warnings: Array[Dictionary] = []
	var map_code: String = source.get("meta", {}).get("code", "")
	for object: Dictionary in source.get("objects", []):
		var phase := layer_variant(phases, str(object.get("layer", "")))
		if phase.is_empty():
			continue
		for binding: Dictionary in object.get("functions", []):
			if not binding.get("enabled", true) or str(binding.get("content", "")).is_empty():
				continue
			var fn := Functions.fn_id_of(manifest, str(binding.get("fn", "")))
			var cid: String = binding.content
			var entry: Dictionary = read.call(fn, cid)
			for field: Dictionary in Functions.function_fields(manifest, fn):
				if field.get("of") != "condition":
					continue
				for rule: Dictionary in entry.get("fields", {}).get(field.code, []):
					if rule.get("condition") != condition_id:
						continue
					var expected: String = rule.get("fields", {}).get(field_code, "")
					if phases.has(expected) and ((phase == expected) == bool(rule.get("negate", false))):
						warnings.append({"severity": "warning", "map": map_code,
							"path": "maps.%s.objects.%s" % [map_code, object.get("code", "")],
							"reference": {"code": object.get("code", "")},
							"message": "%s 位于「%s」，但其启动条件会拒绝该相位。" % [entry.get("name", cid), phases[phase].name]})
	return warnings
