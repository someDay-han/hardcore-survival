extends GutTest

# Ticket 07: hunger is state advanced by the single tick() seam. Every number
# asserted here is an independently verified research baseline (cap 150,
# 75 per 480s game day); none is recomputed from the config under test, so the
# test can disagree with the implementation. No second clock is involved.

const CORE_PATH := "res://simulation/simulation_core.gd"
const CONFIG_PATH := "res://config/simulation.json"
const LOADER_PATH := "res://simulation/simulation_config.gd"

func _config() -> Dictionary:
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "config loader must exist")
	if loader == null:
		return {}
	return loader.load_config(CONFIG_PATH)

func _rate_for(config: Dictionary, field: String) -> Dictionary:
	var rates: Variant = config.get("rates", [])
	if not (rates is Array):
		return {}
	for r in rates:
		if r is Dictionary and str(r.get("field", "")) == field:
			return r
	return {}

func _core_script():
	var script = load(CORE_PATH)
	assert_not_null(script, "core script must exist at the seam")
	return script

func test_hunger_cap_is_150_and_a_new_game_starts_full() -> void:
	var config := _config()
	var script = _core_script()
	if script == null:
		return
	var rate := _rate_for(config, "hunger")
	assert_false(rate.is_empty(), "config must define a hunger rate rule")
	if rate.is_empty():
		return
	assert_eq(float(rate.get("max", -1.0)), 150.0, "hunger cap is 150, read from config")
	var state: Dictionary = script.create_initial_state(config)
	assert_true(state.has("hunger"), "hunger belongs to the core state shape")
	assert_eq(float(state["hunger"]), 150.0, "a new game begins with a full hunger bar")

func test_hunger_drains_75_per_game_day_and_9_375_per_minute() -> void:
	var config := _config()
	var script = _core_script()
	if script == null:
		return
	var core = script.new(config)
	var state: Dictionary = script.create_initial_state(config)

	var minute: Dictionary = core.tick(state, 60.0)[0]
	assert_eq(float(minute["hunger"]), 140.625, "60 seconds drain 9.375 hunger")
	var day: Dictionary = core.tick(state, 480.0)[0]
	assert_eq(float(day["hunger"]), 75.0, "one 480s game day drains exactly 75 hunger")
	assert_eq(float(state["hunger"]), 150.0, "tick leaves the caller state untouched")

func test_hunger_floors_at_zero_and_starvation_damage_applies() -> void:
	var config := _config()
	var script = _core_script()
	if script == null:
		return
	var core = script.new(config)
	var state: Dictionary = script.create_initial_state(config)
	var initial_health: float = float(state["health"])

	var drained: Dictionary = state
	for i in range(5):
		drained = core.tick(drained, 480.0)[0]
	assert_eq(float(drained["hunger"]), 0.0, "after enough days hunger has floored at zero")
	var again: Dictionary = core.tick(drained, 60.0)[0]
	assert_eq(float(again["hunger"]), 0.0, "hunger never goes negative")
	assert_true(float(again["health"]) < initial_health, "ticket 08: zero hunger now drains health through the core")

func test_hunger_is_clamped_down_to_the_configured_cap() -> void:
	var config := _config()
	var script = _core_script()
	if script == null:
		return
	var core = script.new(config)
	var state: Dictionary = script.create_initial_state(config)
	state["hunger"] = 500.0
	var clamped: Dictionary = core.tick(state, 0.0)[0]
	assert_eq(float(clamped["hunger"]), 150.0, "an over-cap value is clamped by the configured max")

func test_changing_only_config_changes_cap_and_drain_rate() -> void:
	var config := _config()
	var script = _core_script()
	if script == null:
		return
	var changed: Dictionary = config.duplicate(true)
	var rate := _rate_for(changed, "hunger")
	assert_false(rate.is_empty(), "the hunger rate rule exists to be changed")
	if rate.is_empty():
		return
	rate["per_second"] = -0.5
	rate["max"] = 200.0
	changed["initial_state"]["hunger"] = 200.0
	var changed_core = script.new(changed)
	var state: Dictionary = script.create_initial_state(changed)
	assert_eq(float(state["hunger"]), 200.0, "the new cap is read from config, not from code")
	var minute: Dictionary = changed_core.tick(state, 60.0)[0]
	assert_eq(float(minute["hunger"]), 170.0, "the changed rate drives the tick (200 - 0.5 * 60)")
