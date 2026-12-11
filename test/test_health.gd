extends GutTest

# Ticket 08: health rules live in the single tick core and its config-driven
# rule set. Every expected value below is an independent, known-good literal
# (100 full health, verified 1.25/s starvation, config-chosen eat amounts);
# none is recomputed from the config under test, so a test can disagree with
# the implementation. No clock, node or rendering is involved.

const CORE_PATH := "res://simulation/simulation_core.gd"
const CONFIG_PATH := "res://config/simulation.json"
const LOADER_PATH := "res://simulation/simulation_config.gd"

func _config() -> Dictionary:
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "config loader must exist")
	if loader == null:
		return {}
	return loader.load_config(CONFIG_PATH)

func _core_script():
	var script = load(CORE_PATH)
	assert_not_null(script, "core script must exist at the seam")
	return script

func _shipped_core():
	var script = _core_script()
	if script == null:
		return null
	return script.new(_config())

func _state_with(script, hunger: float, health: float) -> Dictionary:
	var state: Dictionary = script.create_initial_state(_config())
	state["hunger"] = hunger
	state["health"] = health
	return state

func test_a_new_game_starts_with_full_health_from_config() -> void:
	var script = _core_script()
	if script == null:
		return
	var state: Dictionary = script.create_initial_state(_config())
	assert_true(state.has("health"), "health belongs to the core state shape")
	assert_eq(float(state["health"]), 100.0, "a new game begins with full health")

func test_health_is_untouched_while_hunger_remains_above_zero() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var state: Dictionary = _state_with(script, 150.0, 100.0)
	var after: Dictionary = core.tick(state, 4.0)[0]
	assert_eq(float(after["health"]), 100.0, "full hunger means no starvation damage")
	assert_eq(float(state["health"]), 100.0, "tick leaves the caller state untouched")

func test_starvation_drains_health_at_the_verified_rate_only_at_zero_hunger() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var starved: Dictionary = _state_with(script, 0.0, 100.0)
	var one_second: Dictionary = core.tick(starved, 1.0)[0]
	assert_eq(float(one_second["health"]), 98.75, "one starved second costs 1.25 health")
	var four_seconds: Dictionary = core.tick(starved, 4.0)[0]
	assert_eq(float(four_seconds["health"]), 95.0, "four starved seconds cost 5 health")
	assert_eq(float(starved["health"]), 100.0, "the caller state is never mutated")

func test_the_hunger_boundary_flips_damage_on_and_off() -> void:
	var script = _core_script()
	if script == null:
		return
	# Hold the watched field fixed at the boundary: an independent core whose
	# normal drain rule is disabled, so the condition itself is tested.
	var held_config: Dictionary = _config().duplicate(true)
	for rule in held_config.get("rates", []):
		if rule is Dictionary and str(rule.get("field", "")) == "hunger":
			rule["per_second"] = 0.0
	var core = script.new(held_config)
	var almost: Dictionary = script.create_initial_state(held_config)
	almost["hunger"] = 0.001
	almost["health"] = 100.0
	var no_damage: Dictionary = core.tick(almost, 4.0)[0]
	assert_eq(float(no_damage["health"]), 100.0, "hunger above zero stops all damage")
	var zero: Dictionary = script.create_initial_state(held_config)
	zero["hunger"] = 0.0
	zero["health"] = 100.0
	var damage: Dictionary = core.tick(zero, 4.0)[0]
	assert_eq(float(damage["health"]), 95.0, "hunger at exactly zero starts damage")

func test_changing_only_config_changes_the_starvation_rate() -> void:
	var script = _core_script()
	if script == null:
		return
	var shipped: float = core_starve_health(script, _config(), 4.0)
	var changed_config: Dictionary = _config().duplicate(true)
	var rules: Array = changed_config.get("conditional_rates", [])
	assert_false(rules.is_empty(), "a conditional damage rule exists to be tuned")
	if rules.is_empty():
		return
	var rule: Dictionary = rules[0]
	assert_eq(str(rule.get("per_second", 0.0)), "-1.25", "shipped rate is the verified 1.25/s")
	rule["per_second"] = -2.5
	var changed: float = core_starve_health(script, changed_config, 4.0)
	assert_eq(shipped, 95.0, "shipped config drains 5 health in four starved seconds")
	assert_eq(changed, 90.0, "a config-only rate edit drains 10 health instead")

func core_starve_health(script, config: Dictionary, seconds: float) -> float:
	var core = script.new(config)
	var state: Dictionary = script.create_initial_state(config)
	state["hunger"] = 0.0
	state["health"] = 100.0
	return float(core.tick(state, seconds)[0]["health"])

func test_eat_raises_hunger_and_stops_damage_without_healing() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	assert_true(core.has_method("apply_action"), "the core exposes one config-driven action seam")
	if not core.has_method("apply_action"):
		return
	var starving: Dictionary = _state_with(script, 0.0, 90.0)
	var result: Array = core.apply_action(starving, "eat")
	var fed: Dictionary = result[0]
	assert_eq(float(fed["hunger"]), 50.0, "eating restores the configured hunger amount")
	assert_eq(float(fed["health"]), 90.0, "eating does not restore health; the spec only ties eating to hunger")
	assert_eq(float(starving["hunger"]), 0.0, "the action does not mutate the caller state")
	var after: Dictionary = core.tick(fed, 4.0)[0]
	assert_eq(float(after["health"]), 90.0, "being fed stops starvation damage without healing")
	assert_almost_eq(float(after["hunger"]), 49.375, 0.0001, "hunger still drains at the normal rate after eating")

func test_eat_respects_the_configured_bounds() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	if not core.has_method("apply_action"):
		return
	var topped: Dictionary = _state_with(script, 140.0, 98.0)
	var clamped: Dictionary = core.apply_action(topped, "eat")[0]
	assert_eq(float(clamped["hunger"]), 150.0, "eating cannot exceed the configured hunger cap")
	assert_eq(float(clamped["health"]), 98.0, "eating leaves health untouched, even below its cap")

func test_health_floors_at_zero_and_emits_one_death_event() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var dying: Dictionary = _state_with(script, 0.0, 1.0)
	var first: Array = core.tick(dying, 4.0)
	assert_eq(float(first[0]["health"]), 0.0, "health stops at zero, never negative")
	var deaths: Array = _events_of_type(first[1], "death")
	assert_eq(deaths.size(), 1, "exactly one death event is emitted on the crossing")
	var event: Dictionary = deaths[0]
	assert_eq(str(event["field"]), "health", "the event reports the watched field")
	assert_eq(float(event["previous"]), 1.0, "the event carries the previous value")
	assert_eq(float(event["current"]), 0.0, "the event carries the new value")
	var second: Array = core.tick(first[0], 4.0)
	assert_eq(float(second[0]["health"]), 0.0, "health stays at the configured floor")
	assert_eq(_events_of_type(second[1], "death").size(), 0, "the death event does not repeat while already dead")

func _events_of_type(events: Array, type: String) -> Array:
	var found: Array = []
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			found.append(event)
	return found
