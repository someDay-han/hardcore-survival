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

static func _step_name_at(steps: Array, index: int) -> String:
	if steps.is_empty():
		return ""
	var cursor: int = 0
	for step in steps:
		cursor += int(step["segments"])
		if index < cursor:
			return str(step["name"])
	return str(steps[steps.size() - 1]["name"])

func tick(state: Dictionary, delta: float) -> Array:
	assert(delta >= 0.0, "tick delta must be non-negative")
	var new_state: Dictionary = state.duplicate(true)

	for rule in _config.get("rates", []):
		var field: String = rule["field"]
		# A rule may be marked optional in config: synthetic states that do not
		# track this field (e.g. a test of another rule) skip it instead of
		# erroring. Real states built by create_initial_state always have it.
		if rule.get("when_present", false) and not new_state.has(field):
			continue
		var per_second: float = rule["per_second"]
		var value: float = float(new_state[field]) + per_second * delta
		if rule.has("min") and rule["min"] != null:
			value = maxf(value, float(rule["min"]))
		if rule.has("max") and rule["max"] != null:
			value = minf(value, float(rule["max"]))
		new_state[field] = value

	var events: Array = []

	# Generic cyclic sequences. All cadence, labels and field names are supplied
	# by config; this block only interprets them, so no concrete rule lives here.
	for sequence in _config.get("sequences", []):
		var clock_field: String = sequence["clock_field"]
		var segment_seconds: float = float(sequence["seconds_per_segment"])
		var total_segments: int = int(sequence["segments"])
		assert(segment_seconds > 0.0 and total_segments > 0, "sequence cadence must be positive")
		var clock: float = float(new_state[clock_field])
		var index: int = int(floor(clock / segment_seconds)) % total_segments
		var wrapped: float = fmod(clock, segment_seconds * float(total_segments))
		var steps: Array = sequence["steps"]
		new_state[sequence["wrapped_field"]] = wrapped
		new_state[sequence["index_field"]] = index
		new_state[sequence["value_field"]] = _step_name_at(steps, index)

		# Walk the segments actually traversed so a large delta still reports
		# every boundary that was crossed, in order. One cycle is the cap since
		# labels repeat after that.
		var previous_clock: float = float(state.get(clock_field, clock))
		var previous_abs: int = int(floor(previous_clock / segment_seconds))
		var current_abs: int = int(floor(clock / segment_seconds))
		var walked: int = mini(maxi(0, current_abs - previous_abs), total_segments)
		var previous_name: String = _step_name_at(steps, previous_abs % total_segments)
		for offset in range(1, walked + 1):
			var at_index: int = (previous_abs + offset) % total_segments
			var at_name: String = _step_name_at(steps, at_index)
			if at_name != previous_name and sequence.has("change_event"):
				events.append({
					"type": sequence["change_event"],
					"field": sequence["value_field"],
					"previous": previous_name,
					"current": at_name,
					"index": at_index,
					"wrapped": float(at_index) * segment_seconds
				})
			previous_name = at_name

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
