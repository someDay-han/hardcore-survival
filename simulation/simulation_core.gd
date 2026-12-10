extends RefCounted

# Pure-logic simulation core for hardcore-survival.
#
# Constraints (ticket 04):
#   - No Node, no rendering, no ResourceLoader/load(), no platform APIs.
#   - Every number and threshold comes from the injected config dictionary;
#     there are no survival constants in this file.
#   - The single authoritative entry point is tick(state, delta).
#
# Contract: tick(state, delta) -> [new_state, events]
#   new_state is a deep copy; the caller's state is never mutated.
#   events is an Array of dictionaries (empty unless config defines events).

var _config: Dictionary

func _init(config: Dictionary) -> void:
	_config = config

# The state shape is reserved by config so later tickets can add their rules
# without introducing a second authority.
static func create_initial_state(config: Dictionary) -> Dictionary:
	var values: Dictionary = config.get("initial_state", {})
	var state: Dictionary = {}
	for field in config.get("state_fields", []):
		state[field] = values[field]
	return state

func tick(state: Dictionary, delta: float) -> Array:
	assert(delta >= 0.0, "tick delta must be non-negative")
	var new_state: Dictionary = state.duplicate(true)

	for rule in _config.get("rates", []):
		var field: String = rule["field"]
		var per_second: float = rule["per_second"]
		var value: float = float(new_state[field]) + per_second * delta
		if rule.has("min") and rule["min"] != null:
			value = maxf(value, float(rule["min"]))
		if rule.has("max") and rule["max"] != null:
			value = minf(value, float(rule["max"]))
		new_state[field] = value

	var events: Array = []
	for spec in _config.get("events", []):
		var field: String = spec["field"]
		var previous: float = float(state[field])
		var current: float = float(new_state[field])
		var threshold: float = float(spec["value"])
		var crossed := false
		match spec["op"]:
			"above":
				crossed = previous <= threshold and current > threshold
			"below":
				crossed = previous >= threshold and current < threshold
			_:
				push_error("simulation event op is not supported: %s" % str(spec["op"]))
		if crossed:
			events.append({
				"type": spec["name"],
				"field": field,
				"op": spec["op"],
				"value": threshold,
				"previous": previous,
				"current": current
			})

	return [new_state, events]
