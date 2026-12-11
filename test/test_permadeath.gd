extends GutTest

# Ticket 12: permadeath is an external behavior of the single simulation seam.
# Every expectation below is a known-good literal from the spec/verified facts
# (death deletes the world by default; a rare revival item is the only
# exception). Nothing is recomputed from the config under test, so a test can
# disagree with the implementation. No nodes, rendering, clock or save file.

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

func _state_with(script, hunger: float, health: float, revival_item: bool) -> Dictionary:
	var state: Dictionary = script.create_initial_state(_config())
	state["hunger"] = hunger
	state["health"] = health
	state["has_revival_item"] = revival_item
	return state

func _events_of_type(events: Array, type: String) -> Array:
	var found: Array = []
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			found.append(event)
	return found

func test_death_without_revival_emits_world_reset_and_keeps_the_death_event() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var dying: Dictionary = _state_with(script, 0.0, 1.0, false)
	dying["elapsed"] = 42.0
	var result: Array = core.tick(dying, 4.0)
	var resets: Array = _events_of_type(result[1], "world_reset")
	assert_eq(resets.size(), 1, "death without a revival item emits exactly one world_reset event")
	assert_eq(_events_of_type(result[1], "death").size(), 1, "the ticket-08 death event still fires")
	if resets.size() == 1:
		var event: Dictionary = resets[0]
		assert_eq(str(event.get("triggered_by", "")), "death", "the reset event names the event that triggered it")

func test_death_without_revival_clears_the_world_and_reads_reset_values_from_config() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var dying: Dictionary = _state_with(script, 0.0, 1.0, false)
	dying["elapsed"] = 42.0
	dying["phase"] = "night"
	var after: Dictionary = core.tick(dying, 4.0)[0]
	assert_eq(after["is_alive"], false, "a wiped world has no living player")
	assert_eq(float(after["health"]), 0.0, "health is cleared, not left at the lethal value")
	assert_eq(float(after["hunger"]), 0.0, "hunger is cleared with the world")
	assert_eq(float(after["elapsed"]), 0.0, "elapsed time is cleared with the world")
	assert_eq(str(after["phase"]), "day", "the wiped world carries no surviving phase")
	assert_eq(float(dying["elapsed"]), 42.0, "the caller's pre-death world is never mutated")

	# Only the config changes; the same core must follow it.
	var changed: Dictionary = _config().duplicate(true)
	var specs: Array = changed["world_resets"]
	var spec: Dictionary = specs[0]
	var reset_values: Dictionary = spec["reset_state"].duplicate(true)
	reset_values["health"] = 42.0
	reset_values["hunger"] = 77.0
	spec["reset_state"] = reset_values
	spec["emit_event"] = "world_wiped"
	var changed_core = script.new(changed)
	assert_not_null(changed_core, "core builds from the changed config")
	if changed_core == null:
		return
	var changed_result: Array = changed_core.tick(dying, 4.0)
	var changed_after: Dictionary = changed_result[0]
	assert_eq(float(changed_after["health"]), 42.0, "reset health comes from config, not a hardcoded literal")
	assert_eq(float(changed_after["hunger"]), 77.0, "reset hunger comes from config, not a hardcoded literal")
	assert_eq(_events_of_type(changed_result[1], "world_wiped").size(), 1, "the reset event name comes from config")
	assert_eq(_events_of_type(changed_result[1], "world_reset").size(), 0, "the old event name is gone after a config-only edit")

func test_a_wiped_world_cannot_be_ticked_or_acted_back_to_life() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var dying: Dictionary = _state_with(script, 0.0, 1.0, false)
	dying["elapsed"] = 42.0
	var wiped: Dictionary = core.tick(dying, 4.0)[0]

	var again: Array = core.tick(wiped, 4.0)
	assert_eq(again[0]["is_alive"], false, "a second tick cannot bring the wiped world back")
	assert_eq(float(again[0]["health"]), 0.0, "a wiped world stays at zero health")
	assert_eq(_events_of_type(again[1], "world_reset").size(), 0, "the reset event never repeats")

	# A fresh core holds no hidden save of the dead world either.
	var other_core = script.new(_config())
	assert_not_null(other_core, "a second core builds from the same config")
	if other_core == null:
		return
	var elsewhere: Dictionary = other_core.tick(wiped, 4.0)[0]
	assert_eq(elsewhere["is_alive"], false, "a new core has no implicit save that restores the world")
	assert_eq(float(elsewhere["elapsed"]), 0.0, "no hidden elapsed time survives in the core")

	# The configured action seam cannot be used as a resurrection path.
	if not core.has_method("apply_action"):
		return
	var after_eat: Dictionary = core.apply_action(wiped, "eat")[0]
	assert_eq(after_eat["is_alive"], false, "eating cannot revive a wiped world")
	assert_eq(float(after_eat["health"]), 0.0, "no action restores health to a wiped world")
	assert_eq(float(after_eat["hunger"]), 0.0, "no action restores hunger to a wiped world")

func test_a_revival_item_is_the_only_exception_to_the_wipe() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var dying: Dictionary = _state_with(script, 0.0, 1.0, true)
	dying["elapsed"] = 42.0
	var result: Array = core.tick(dying, 4.0)
	var after: Dictionary = result[0]
	assert_eq(_events_of_type(result[1], "death").size(), 1, "death still happens with a revival item")
	assert_eq(_events_of_type(result[1], "world_reset").size(), 0, "a revival item prevents the world reset")
	assert_eq(after["is_alive"], true, "the revived player stays alive")
	assert_eq(float(after["health"]), 30.0, "the revival item restores the configured health")
	assert_eq(after["has_revival_item"], false, "the revival item is consumed")
	assert_eq(float(after["elapsed"]), 46.0, "the preserved world keeps its clock instead of being wiped")
	assert_eq(float(dying["elapsed"]), 42.0, "the caller state is untouched on revival too")

func test_the_revival_item_is_reachable_through_a_config_driven_action() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	if not core.has_method("apply_action"):
		return
	var config: Dictionary = _config()
	var poor: Dictionary = script.create_initial_state(config)
	var denied: Array = core.apply_action(poor, "craft_revival_item")
	assert_eq(float(denied[0]["has_revival_item"]), 0.0, "without the crafted resource the grant is a no-op")
	assert_eq(_events_of_type(denied[1], "revival_item_granted").size(), 0, "a failed grant emits no event")

	# Two boards are a meaningful cost: each one is crafted from gathered wood.
	var rich: Dictionary = script.create_initial_state(config)
	rich["inventory"] = {"board": 2.0}
	var granted: Array = core.apply_action(rich, "craft_revival_item")
	assert_eq(float(granted[0]["has_revival_item"]), 1.0, "the configured action grants the revival item")
	assert_eq(float(granted[0]["inventory"]["board"]), 0.0, "the action consumes the crafted resource")
	assert_eq(_events_of_type(granted[1], "revival_item_granted").size(), 1, "a successful grant emits its configured event")

	# The granted item preserves ticket 12's world on death.
	var dying: Dictionary = granted[0].duplicate(true)
	dying["hunger"] = 0.0
	dying["health"] = 1.0
	dying["elapsed"] = 42.0
	var result: Array = core.tick(dying, 4.0)
	assert_eq(_events_of_type(result[1], "world_reset").size(), 0, "a granted item prevents the wipe")
	assert_eq(result[0]["is_alive"], true, "the player survives death with the granted item")
	assert_eq(float(result[0]["health"]), 30.0, "the granted item restores the configured health")
	assert_eq(result[0]["has_revival_item"], false, "the granted item is consumed on use")
