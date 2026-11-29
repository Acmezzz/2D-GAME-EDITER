extends RefCounted

static func relative(value: String) -> bool:
	var path := value.replace("\\", "/")
	if path.is_empty() or path.begins_with("/") or ":" in path:
		return false
	for part in path.split("/", false):
		# Windows ignores trailing spaces in path components.
		if part.rstrip(" ") == "..":
			return false
	return true

static func contains(root: String, value: String) -> bool:
	if root.is_empty():
		return false
	var prefix := root.replace("\\", "/").trim_suffix("/") + "/"
	var path := value.replace("\\", "/")
	var matches := path.left(prefix.length()).nocasecmp_to(prefix) == 0 if OS.get_name() == "Windows" \
		else path.begins_with(prefix)
	return matches and relative(path.substr(prefix.length()))
