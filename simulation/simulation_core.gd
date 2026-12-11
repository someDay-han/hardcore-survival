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
#
# Ticket 08 adds conditional per-second rules and config-driven actions. Both
# interpret config-supplied field names, operators and bounds; this file still
# contains no concrete rule and still owns no second clock or value authority.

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

# One bounds interpretation shared by unconditional rules, conditional rules
# and actions, so a configured floor or ceiling behaves identically everywhere.
static func _bounded(rule: Dictionary, value: float) -> float:
	if rule.has("min") and rule["min"] != null:
		value = maxf(value, float(rule["min"]))
	if rule.has("max") and rule["max"] != null:
		value = minf(value, float(rule["max"]))
	return value

# One operator interpreter shared by conditions and derived fields. The core
# knows only operator names; every operand comes from config or state.
static func _compare(observed: float, threshold: float, op: String) -> bool:
	match op:
		"equals":
			return is_equal_approx(observed, threshold)
		"not_equals":
			return not is_equal_approx(observed, threshold)
		"above":
			return observed > threshold
		"below":
			return observed < threshold
		"at_or_above":
			return observed >= threshold
		"at_or_below":
			return observed <= threshold
		_:
			push_error("conditional rule operator is not supported: %s" % op)
			return false

# A condition is a config triple (field, op, value) or a config-supplied
# "any_of"/"all_of" list of such triples. The core only interprets the
# structure; which fields, values and operators take part is decided entirely
# by config.
static func _condition_matches(state: Dictionary, condition: Dictionary) -> bool:
	if condition.is_empty():
		return true
	# A compound condition matches when at least one alternative matches. The
	# core still owns no concrete rule and no second authority.
	if condition.has("any_of"):
		var alternatives: Array = condition["any_of"]
		for alternative in alternatives:
			if _condition_matches(state, alternative):
				return true
		return false
	# The AND counterpart uses the same recursion, so nested any_of/all_of
	# structures are interpreted the same way. Which fields take part is still
	# decided entirely by config; this is structure interpretation only.
	if condition.has("all_of"):
		var requirements: Array = condition["all_of"]
		for requirement in requirements:
			if not _condition_matches(state, requirement):
				return false
		return true
	var field: String = str(condition["field"])
	if not state.has(field):
		return false
	var observed_raw: Variant = state[field]
	var expected_raw: Variant = condition["value"]
	var op: String = str(condition["op"])
	# A categorical field compares as text; a numeric or boolean field compares
	# as a number. Both sides come from config or state, never from this file.
	if typeof(observed_raw) == TYPE_STRING or typeof(expected_raw) == TYPE_STRING:
		var observed_text: String = str(observed_raw)
		var expected_text: String = str(expected_raw)
		match op:
			"equals":
				return observed_text == expected_text
			"not_equals":
				return observed_text != expected_text
			_:
				push_error("conditional rule operator is not supported for text: %s" % op)
				return false
	var observed: float = float(observed_raw)
	var threshold: float = float(expected_raw)
	return _compare(observed, threshold, op)

# Derived fields are computed from the incoming state before any rule runs, so
# every rule sees one consistent set of inputs. A spec either maps a condition
# to two configured values, or declares a hysteresis pair: a set condition and
# a clear condition with thresholds expressed as a ratio of a configured cap.
# Field names, values, ratios and operators all come from config; this function
# interprets that shape and owns no survival constant of its own.
static func _derive_fields(state: Dictionary, config: Dictionary) -> void:
	for spec in config.get("derived_fields", []):
		var field: String = str(spec["field"])
		if not state.has(field):
			continue
		if spec.has("hysteresis"):
			var hyst: Dictionary = spec["hysteresis"]
			var watched: String = str(hyst["field"])
			if not state.has(watched):
				continue
			var observed: float = float(state[watched])
			var cap: float = float(hyst["cap"])
			if _compare(observed, cap * float(hyst["set_ratio"]), str(hyst["set_op"])):
				state[field] = hyst["set_value"]
			elif _compare(observed, cap * float(hyst["clear_ratio"]), str(hyst["clear_op"])):
				state[field] = hyst["clear_value"]
			continue
		var matched: bool = _condition_matches(state, spec.get("when", {}))
		state[field] = spec["value_when_true"] if matched else spec["value_when_false"]

func tick(state: Dictionary, delta: float) -> Array:
	assert(delta >= 0.0, "tick delta must be non-negative")
	var new_state: Dictionary = state.duplicate(true)

	# A configured inert condition freezes the world completely: no rate, no
	# event and no transform can change a state already in that condition.
	var inert: Dictionary = _config.get("inert_when", {})
	if not inert.is_empty() and _condition_matches(state, inert):
		return [new_state, []]

	# Compute configured input fields once, from the incoming state, so light,
	# darkness and shadow gates all read one consistent snapshot this tick.
	_derive_fields(new_state, _config)

	for rule in _config.get("rates", []):
		var field: String = rule["field"]
		# A rule may be marked optional in config: synthetic states that do not
		# track this field (e.g. a test of another rule) skip it instead of
		# erroring. Real states built by create_initial_state always have it.
		if rule.get("when_present", false) and not new_state.has(field):
			continue
		var per_second: float = rule["per_second"]
		new_state[field] = _bounded(rule, float(new_state[field]) + per_second * delta)

	# Conditional per-second rules run after the unconditional ones, so a
	# condition sees the values this tick just produced.
	for rule in _config.get("conditional_rates", []):
		var field: String = rule["field"]
		if rule.get("when_present", false) and not new_state.has(field):
			continue
		if not _condition_matches(new_state, rule.get("when", {})):
			continue
		var per_second: float = rule["per_second"]
		new_state[field] = _bounded(rule, float(new_state[field]) + per_second * delta)

	var events: Array = []

	# Config-driven conditional events. A spec names a condition and, optionally,
	# a damage rule; when the condition matches this tick, the event is emitted
	# and the configured per-second damage is applied through the same bounds
	# interpreter as every other rule. No damage value, field name or phase
	# label lives in this file — the core only interprets the config shape.
	# This runs alongside the conditional rates, before the clock sequence
	# rewrites the phase field, so a seeded phase is still visible to a gate.
	for spec in _config.get("conditional_events", []):
		if not _condition_matches(new_state, spec.get("when", {})):
			continue
		var damage: Dictionary = spec.get("damage", {})
		if not damage.is_empty():
			var damage_field: String = str(damage["field"])
			if new_state.has(damage_field):
				var applied_delta: float = float(damage.get("per_second", 0.0)) * delta
				new_state[damage_field] = _bounded(damage, float(new_state[damage_field]) + applied_delta)
		events.append({
			"type": str(spec["name"]),
			"field": str(damage.get("field", "")),
			"damage_per_second": float(damage.get("per_second", 0.0))
		})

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
		if spec.get("when_present", false) and not state.has(field):
			continue
		var previous: float = float(state[field])
		var current: float = float(new_state[field])
		var threshold: float = float(spec["value"])
		var crossed := false
		match spec["op"]:
			"above":
				crossed = previous <= threshold and current > threshold
			"below":
				crossed = previous >= threshold and current < threshold
			"at_or_below":
				# Fires once on the crossing; a value already on the floor
				# does not re-emit on later ticks.
				crossed = previous > threshold and current <= threshold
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

	# Config-driven post-event transforms. A spec names a trigger event; when
	# that event fired this tick, a configured state replaces the world and a
	# configured outcome event is appended so the caller can assert both at
	# this single boundary. The core interprets config keys only and names no
	# survival field itself.
	for spec in _config.get("world_resets", []):
		var trigger: String = str(spec.get("on_event", ""))
		var triggered := false
		for event in events:
			if event is Dictionary and str(event.get("type", "")) == trigger:
				triggered = true
				break
		if not triggered:
			continue
		# A configured preserve condition is the only exception: the state is
		# patched in place and no reset outcome is emitted.
		var preserved := false
		for condition in spec.get("preserved_if", []):
			if _condition_matches(new_state, condition):
				preserved = true
				break
		if preserved:
			var patch: Dictionary = spec.get("preserved_state", {})
			for key in patch:
				new_state[str(key)] = patch[key]
			continue
		var reset: Dictionary = spec.get("reset_state", {})
		if not reset.is_empty():
			new_state = reset.duplicate(true)
		if spec.has("emit_event"):
			events.append({
				"type": str(spec["emit_event"]),
				"triggered_by": trigger
			})

	return [new_state, events]

# Instantaneous, config-driven actions share the same state shape, bounds and
# config as tick(). They add no clock and no second value authority. Callers
# get a new state; an action that is not configured fails loudly.
func apply_action(state: Dictionary, action: String) -> Array:
	var actions: Dictionary = _config.get("actions", {})
	var spec: Dictionary = actions.get(action, {})
	if spec.is_empty():
		push_error("simulation action is not configured: %s" % action)
		return [state.duplicate(true), []]
	var inert_state: Dictionary = _config.get("inert_when", {})
	if not inert_state.is_empty() and _condition_matches(state, inert_state):
		return [state.duplicate(true), []]
	var new_state: Dictionary = state.duplicate(true)

	# Configured requirements are interpreted, never defined, here: field, key,
	# amount and bounds all come from config. An action that cannot pay every
	# requirement is a no-op - no material is consumed, no product or structure
	# appears, and no outcome event is emitted - so crafting and building stay
	# atomic at this same single action boundary.
	var requirements: Array = spec.get("consume", [])
	for requirement in requirements:
		var need: Dictionary = requirement
		var need_field: String = str(need["field"])
		var need_key: String = str(need["key"])
		var needed: float = float(need["amount"])
		var need_bucket: Dictionary = new_state.get(need_field, {})
		if float(need_bucket.get(need_key, 0.0)) < needed:
			return [state.duplicate(true), []]

	var effects: Dictionary = spec.get("effects", {})
	for key in effects:
		var field: String = str(key)
		var effect: Dictionary = effects[key]
		var delta: float = float(effect.get("delta", 0.0))
		new_state[field] = _bounded(effect, float(new_state[field]) + delta)

	# Additive effects on a keyed collection (e.g. an inventory) are interpreted
	# by the same config-only rule as scalar effects: the field, key, amount and
	# bounds are all supplied by config. The core names no resource and holds no
	# count of its own, so this adds no second value authority or clock.
	if spec.has("add"):
		var add: Dictionary = spec["add"]
		var bucket_field: String = str(add["field"])
		var bucket_key: String = str(add["key"])
		var amount: float = float(add["amount"])
		var bucket: Dictionary = new_state.get(bucket_field, {})
		var current: float = float(bucket.get(bucket_key, 0.0))
		bucket[bucket_key] = _bounded(add, current + amount)
		new_state[bucket_field] = bucket

	# Consumption reuses the very same bounds interpretation as rates and add.
	# The affordability check above guarantees the subtraction cannot go below
	# a configured floor, so no hidden clamp ever grants a free product.
	for requirement in requirements:
		var cost: Dictionary = requirement
		var cost_field: String = str(cost["field"])
		var cost_key: String = str(cost["key"])
		var cost_amount: float = float(cost["amount"])
		var cost_bucket: Dictionary = new_state.get(cost_field, {})
		var available: float = float(cost_bucket.get(cost_key, 0.0))
		cost_bucket[cost_key] = _bounded(cost, available - cost_amount)
		new_state[cost_field] = cost_bucket

	# Config-driven append adds one configured value to a configured collection
	# in world state (e.g. a built structure). The value is copied so later
	# actions cannot mutate the config or a caller's collection through it.
	if spec.has("append"):
		var append: Dictionary = spec["append"]
		var list_field: String = str(append["field"])
		var list: Array = new_state.get(list_field, [])
		var value: Variant = append.get("value", null)
		var added: Variant = value
		if value is Dictionary:
			added = value.duplicate(true)
		elif value is Array:
			added = value.duplicate(true)
		list.append(added)
		new_state[list_field] = list

	# An optional outcome name from config is the only event an action emits.
	var events: Array = []
	if spec.has("emit_event"):
		events.append({"type": str(spec["emit_event"]), "action": action})
	return [new_state, events]
