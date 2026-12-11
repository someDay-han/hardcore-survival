extends RefCounted

# Isolated save/load boundary for world state (ticket 13).
#
# This is the only module that turns a world state into bytes and back. The
# simulation core stays pure logic: it never sees a path or a file. Only free
# Godot APIs are used (FileAccess + JSON); there is no cloud, account or paid
# service, so the zero-cost constraint holds here too.
#
# Godot's JSON parser gives every number the same type, so a plain JSON dump
# would reload an integer field as a float and the round trip would not be
# equal. Each value is therefore stored with a small type tag; on load the tag
# is restored explicitly. The required field list comes from config, so this
# file owns no survival field and no second value authority.
#
# Every failure pushes an explicit error and returns null/false. In particular
# a failed load never returns a fresh living world: that would be a silent
# fallback and would let a permadead player come back.

const FORMAT_VERSION := 1

var _required_fields: Array = []

func _init(config: Dictionary) -> void:
	var fields: Variant = config.get("state_fields", [])
	if typeof(fields) == TYPE_ARRAY:
		_required_fields = fields.duplicate(true)

func save(state: Dictionary, path: String) -> bool:
	if state.is_empty():
		push_error("save_load: refusing to save an empty world")
		return false
	var encoded: Variant = _encode_value(state)
	if encoded == null:
		push_error("save_load: world contains an unsupported value type")
		return false
	var payload: Dictionary = {"version": FORMAT_VERSION, "state": encoded}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("save_load: cannot open save for writing: %s (error %d)" % [path, FileAccess.get_open_error()])
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func load(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("save_load: save file cannot be read: %s (error %d)" % [path, FileAccess.get_open_error()])
		return null
	var text: String = file.get_as_text()
	file.close()
	var payload: Variant = JSON.parse_string(text)
	if typeof(payload) != TYPE_DICTIONARY:
		push_error("save_load: save file is not a JSON object: %s" % path)
		return null
	if int(payload.get("version", -1)) != FORMAT_VERSION:
		push_error("save_load: unsupported save format in %s" % path)
		return null
	var encoded: Variant = payload.get("state", null)
	if typeof(encoded) != TYPE_DICTIONARY:
		push_error("save_load: save file has no world state: %s" % path)
		return null
	var world: Variant = _decode_value(encoded)
	if typeof(world) != TYPE_DICTIONARY:
		push_error("save_load: the saved world is corrupt: %s" % path)
		return null
	for field in _required_fields:
		if not world.has(str(field)):
			push_error("save_load: save file is missing field %s: %s" % [str(field), path])
			return null
	return world

# A tagged value is always a small dictionary {"t": tag, "v": raw}. decode
# returns null only for a malformed tag or a value of the wrong type, so a
# corrupt save is an explicit error rather than a silently coerced value.
func _encode_value(value: Variant) -> Variant:
	match typeof(value):
		TYPE_INT:
			return {"t": "i", "v": value}
		TYPE_FLOAT:
			return {"t": "f", "v": value}
		TYPE_BOOL:
			return {"t": "b", "v": value}
		TYPE_STRING:
			return {"t": "s", "v": value}
		TYPE_DICTIONARY:
			var children: Dictionary = {}
			for key in value:
				var child: Variant = _encode_value(value[key])
				if child == null:
					return null
				children[str(key)] = child
			return {"t": "d", "v": children}
		TYPE_ARRAY:
			var children: Array = []
			for item in value:
				var child: Variant = _encode_value(item)
				if child == null:
					return null
				children.append(child)
			return {"t": "a", "v": children}
		_:
			return null

func _decode_value(tagged: Variant) -> Variant:
	if typeof(tagged) != TYPE_DICTIONARY:
		return null
	var tag: String = str(tagged.get("t", ""))
	var raw: Variant = tagged.get("v", null)
	match tag:
		"i":
			if typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT:
				return null
			return int(raw)
		"f":
			if typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT:
				return null
			return float(raw)
		"b":
			if typeof(raw) != TYPE_BOOL:
				return null
			return bool(raw)
		"s":
			if typeof(raw) != TYPE_STRING:
				return null
			return str(raw)
		"d":
			if typeof(raw) != TYPE_DICTIONARY:
				return null
			var children: Dictionary = {}
			for key in raw:
				var child: Variant = _decode_value(raw[key])
				if child == null:
					return null
				children[str(key)] = child
			return children
		"a":
			if typeof(raw) != TYPE_ARRAY:
				return null
			var children: Array = []
			for item in raw:
				var child: Variant = _decode_value(item)
				if child == null:
					return null
				children.append(child)
			return children
		_:
			return null
