extends RefCounted

# Runtime configuration loader for the simulation core.
#
# Reads a plain JSON file with FileAccess (file I/O, NOT Godot resource
# loading). Kept separate from SimulationCore so the core itself remains
# pure logic: the core only ever receives an already-parsed Dictionary.
# A missing or malformed file is an error, never a silent fallback.

static func load_config(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("simulation config cannot be read: %s (error %d)" % [path, FileAccess.get_open_error()])
		return {}
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("simulation config is not a JSON object: %s" % path)
		return {}
	return parsed
