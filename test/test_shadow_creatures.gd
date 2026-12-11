extends GutTest

# Ticket 11: shadow creatures materialize at <= 15% of the sanity cap and
# disperse only at >= 17.5%. Tested only at the public tick(state, delta) seam.
# Every expected number is an independent literal from the verified research
# baseline, never recomputed the way the core computes it. No clock, node or
# rendering is involved.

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

func _named_rule(config: Dictionary, section: String, name: String) -> Dictionary:
	var list: Variant = config.get(section, [])
	if list is Array:
		for rule in list:
			if rule is Dictionary and (str(rule.get("name", "")) == name or str(rule.get("field", "")) == name):
				return rule
	return {}

func _state(script, config: Dictionary, sanity: float, health: float) -> Dictionary:
	var state: Dictionary = script.create_initial_state(config)
	# Day and no light isolate the shadow rule from the darkness/Charlie rules.
	state["phase"] = "day"
	state["has_light"] = 0.0
	state["light_distance"] = -1.0
	state["sanity"] = sanity
	state["health"] = health
	return state

func _shadow_after(script, config: Dictionary, sanity: float, shadow: float) -> float:
	var core = script.new(config)
	var state: Dictionary = _state(script, config, sanity, 100.0)
	state["shadow_creatures"] = shadow
	return float(core.tick(state, 1.0)[0]["shadow_creatures"])

func _events_after(script, config: Dictionary, sanity: float, shadow: float) -> Array:
	var core = script.new(config)
	var state: Dictionary = _state(script, config, sanity, 100.0)
	state["shadow_creatures"] = shadow
	return core.tick(state, 1.0)[1]

func _has_event(events: Array, type: String) -> bool:
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			return true
	return false

func test_new_game_has_no_shadow_creatures() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var state: Dictionary = script.create_initial_state(config)
	assert_true(state.has("shadow_creatures"), "shadow state belongs to the core state shape")
	assert_eq(float(state["shadow_creatures"]), 0.0, "a new game has no shadow creatures")

func test_shadow_creatures_materialize_and_attack_at_the_appear_threshold() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var spec: Dictionary = _named_rule(config, "derived_fields", "shadow_creatures")
	var hyst: Dictionary = spec.get("hysteresis", {})
	assert_false(hyst.is_empty(), "a config-driven shadow threshold rule must exist")
	if hyst.is_empty():
		return
	# 15% of the verified 100 sanity cap is exactly 15.
	assert_almost_eq(float(hyst.get("cap", 0.0)) * float(hyst.get("set_ratio", 0.0)), 15.0, 0.0001, "the appear threshold is 15% of the cap")
	assert_eq(_shadow_after(script, config, 15.0, 0.0), 1.0, "sanity at 15 materializes shadow creatures")
	assert_eq(_shadow_after(script, config, 14.5, 0.0), 1.0, "sanity below 15 keeps them materialized")
	assert_true(_has_event(_events_after(script, config, 15.0, 0.0), "shadow_attack"), "materialized shadows emit an attack event")

func test_shadow_creatures_disperse_at_the_clear_threshold() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var spec: Dictionary = _named_rule(config, "derived_fields", "shadow_creatures")
	var hyst: Dictionary = spec.get("hysteresis", {})
	assert_false(hyst.is_empty(), "a config-driven shadow threshold rule must exist")
	if hyst.is_empty():
		return
	# 17.5% of the verified 100 sanity cap is exactly 17.5.
	assert_almost_eq(float(hyst.get("cap", 0.0)) * float(hyst.get("clear_ratio", 0.0)), 17.5, 0.0001, "the clear threshold is 17.5% of the cap")
	assert_eq(_shadow_after(script, config, 17.5, 1.0), 0.0, "sanity at 17.5 disperses shadow creatures")
	assert_false(_has_event(_events_after(script, config, 17.5, 1.0), "shadow_attack"), "dispersed shadows emit no attack event")

func test_shadow_creatures_persist_inside_the_hysteresis_band() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	# Between the two thresholds the previous state is retained, so a player
	# cannot flicker shadows by hovering on one value.
	assert_eq(_shadow_after(script, config, 16.0, 1.0), 1.0, "shadows stay while sanity is between the thresholds")
	assert_eq(_shadow_after(script, config, 16.0, 0.0), 0.0, "shadows do not appear early inside the band")

func test_shadow_attack_costs_the_configured_health_per_second() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var attack: Dictionary = _named_rule(config, "conditional_events", "shadow_attack")
	var damage: Dictionary = attack.get("damage", {})
	assert_false(damage.is_empty(), "the shadow attack carries a config-driven damage rule")
	if damage.is_empty():
		return
	var core = script.new(config)
	var state: Dictionary = _state(script, config, 15.0, 100.0)
	var after: Dictionary = core.tick(state, 1.0)[0]
	assert_almost_eq(float(after["health"]), 99.5, 0.0001, "one second of shadow attack costs the configured 0.5 health")
	assert_eq(float(state["health"]), 100.0, "tick leaves the caller state untouched")

func test_only_a_config_edit_moves_both_shadow_thresholds() -> void:
	var script = _core_script()
	if script == null:
		return
	var shipped: Dictionary = _config()
	assert_eq(_shadow_after(script, shipped, 15.0, 0.0), 1.0, "baseline appears at 15")

	# RED 1: only the ratios change; both thresholds follow the config.
	var changed: Dictionary = shipped.duplicate(true)
	var spec: Dictionary = _named_rule(changed, "derived_fields", "shadow_creatures")
	var hyst: Dictionary = spec["hysteresis"]
	hyst["set_ratio"] = 0.1
	hyst["clear_ratio"] = 0.125
	assert_eq(_shadow_after(script, changed, 8.0, 0.0), 1.0, "a config-only appear-ratio edit moves the appear threshold to 10")
	assert_eq(_shadow_after(script, changed, 11.0, 1.0), 1.0, "shadows persist below the edited clear threshold of 12.5")
	assert_eq(_shadow_after(script, changed, 12.5, 1.0), 0.0, "a config-only clear-ratio edit moves the clear threshold to 12.5")
	assert_eq(_shadow_after(script, changed, 15.0, 0.0), 0.0, "the old appear value no longer triggers shadows")

	# GREEN: restoring the shipped config restores the original behavior.
	assert_eq(_shadow_after(script, _config(), 15.0, 0.0), 1.0, "shipped config still appears at 15")
