extends RefCounted
## A layer selects one game-owned renderer style and overrides its declared parameters.

const KEY := "visualStyles"
const LAYER_KEY := "visualStyle"
const Numbers := preload("res://src/content/keyframe_curve.gd")
const TYPES := ["bool", "int", "float", "range", "color", "vector2"]

static func styles(manifest: Dictionary) -> Dictionary:
	return manifest.get(KEY, {}) if manifest.get(KEY, {}) is Dictionary else {}

static func field_accepts(field: Dictionary, value: Variant) -> bool:
	if field.get("kind") == "choice":
		return value is String and field.options.any(func(option):
			return value == (option.get("v") if option is Dictionary else option))
	match field.get("type", ""):
		"bool":
			return value is bool
		"color":
			return value is String and value.length() in [7, 9] and value.begins_with("#") and Color.html_is_valid(value)
		"vector2":
			return value is Array and value.size() == int(field.get("dims", 2)) and value.all(
				func(component): return _in_range(field, component))
		_:
			return _in_range(field, value) and (field.type != "int" or value == floor(value))

static func _in_range(field: Dictionary, value: Variant) -> bool:
	return Numbers.number(value) and value >= field.get("min", -INF) and value <= field.get("max", INF)

static func problems(manifest: Dictionary, raw: Variant) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if not raw is Dictionary or not raw.get("id") is String or raw.id.strip_edges().is_empty() \
			or not raw.get("params", {}) is Dictionary:
		issues.append({"severity": "error", "suffix": "", "message": "must be {id: string, params?: object}"})
		return issues
	var decl: Dictionary = styles(manifest).get(raw.id, {})
	if decl.is_empty() and not styles(manifest).has(raw.id):
		issues.append({"severity": "warning", "suffix": ".id", "message": "undeclared visual style: " + raw.id})
		return issues
	var params: Dictionary = raw.get("params", {})
	for field in decl.get("fields", []):
		var id: String = field.id
		if params.has(id) and not field_accepts(field, params[id]):
			issues.append({"severity": "error", "suffix": ".params." + id, "message": "value does not match the style declaration"})
	return issues
