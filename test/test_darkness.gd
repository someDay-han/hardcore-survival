extends GutTest

# Ticket 10: total darkness (night phase AND no light source) is a hard
# penalty. These tests test only the public tick(state, delta) seam with the
# real shipped config, plus config-only mutations for the RED->GREEN proof.
# Every expected number is an independent literal from the verified research
# baseline (-50 sanity per minute): none is recomputed the way the core does.
#
# Seam under test: SimulationCore.tick(state, delta) and
# SimulationCore.create_initial_state(config). What this catches: a wrong
# rate, a wrong light/phase gate, a second clock, a hidden hardcode, or the
# slow dusk/light rule double-applying. What it misses: rendering (other
# tickets own that).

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
			if rule is Dictionary and str(rule.get("name", "")) == name:
				return rule
	return {}

func _derived_spec(config: Dictionary, field: String) -> Dictionary:
	var list: Variant = config.get("derived_fields", [])
	if list is Array:
		for spec in list:
			if spec is Dictionary and str(spec.get("field", "")) == field:
				return spec
	return {}

func _state(script, config: Dictionary, phase: String, has_light: bool, sanity: float, health: float) -> Dictionary:
	var state: Dictionary = script.create_initial_state(config)
	state["phase"] = phase
	state["has_light"] = 1.0 if has_light else 0.0
	state["sanity"] = sanity
	state["health"] = health
	return state

func _state_with_distance(script, config: Dictionary, phase: String, has_light: bool, distance: float, sanity: float, health: float) -> Dictionary:
	var state: Dictionary = _state(script, config, phase, has_light, sanity, health)
	state["light_distance"] = distance
	return state

func _sanity_after(script, config: Dictionary, phase: String, has_light: bool, seconds: float) -> float:
	var core = script.new(config)
	var state: Dictionary = _state(script, config, phase, has_light, 100.0, 100.0)
	return float(core.tick(state, seconds)[0]["sanity"])

func _health_after(script, config: Dictionary, phase: String, has_light: bool, seconds: float) -> float:
	var core = script.new(config)
	var state: Dictionary = _state(script, config, phase, has_light, 100.0, 100.0)
	return float(core.tick(state, seconds)[0]["health"])

func _events_after(script, config: Dictionary, phase: String, has_light: bool, seconds: float) -> Array:
	var core = script.new(config)
	var state: Dictionary = _state(script, config, phase, has_light, 100.0, 100.0)
	return core.tick(state, seconds)[1]

func _has_event(events: Array, type: String) -> bool:
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			return true
	return false

func test_total_darkness_drains_sanity_at_the_verified_fifty_per_minute() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var rule: Dictionary = _named_rule(config, "conditional_rates", "total_darkness_sanity_drain")
	assert_false(rule.is_empty(), "a config-driven total-darkness sanity rate must exist")
	if rule.is_empty():
		return
	assert_almost_eq(float(rule.get("per_second", 0.0)) * 60.0, -50.0, 0.0001, "the shipped rate is the verified -50 per minute")
	assert_almost_eq(_sanity_after(script, config, "night", false, 60.0), 50.0, 0.0001, "one dark minute costs exactly 50 sanity")
	assert_eq(_sanity_after(script, config, "night", false, 120.0), 0.0, "two dark minutes floor sanity at zero")

func test_charlie_damage_event_fires_only_in_total_darkness() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var rule: Dictionary = _named_rule(config, "conditional_events", "charlie_damage")
	assert_false(rule.is_empty(), "a config-driven Charlie damage event must exist")
	if rule.is_empty():
		return
	assert_true(_has_event(_events_after(script, config, "night", false, 1.0), "charlie_damage"), "a dark night emits a Charlie damage event")
	assert_false(_has_event(_events_after(script, config, "night", true, 1.0), "charlie_damage"), "holding a light stops the Charlie damage event")
	assert_false(_has_event(_events_after(script, config, "day", false, 1.0), "charlie_damage"), "an unlit day emits no Charlie damage event")
	assert_false(_has_event(_events_after(script, config, "dusk", false, 1.0), "charlie_damage"), "dusk emits no Charlie damage event")

func test_charlie_damage_costs_the_configured_health_per_dark_minute() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var rule: Dictionary = _named_rule(config, "conditional_events", "charlie_damage")
	var damage: Dictionary = rule.get("damage", {})
	assert_false(damage.is_empty(), "the Charlie event carries a config-driven damage rule")
	if damage.is_empty():
		return
	assert_almost_eq(float(damage.get("per_second", 0.0)) * 60.0, -15.0, 0.0001, "shipped damage is 15 health per dark minute")
	assert_almost_eq(_health_after(script, config, "night", false, 60.0), 85.0, 0.0001, "one dark minute costs exactly 15 health")
	assert_eq(_health_after(script, config, "night", true, 60.0), 100.0, "holding a light prevents all Charlie health loss")

func test_getting_light_stops_both_total_darkness_effects_but_keeps_the_slow_rule() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	# With light the -50 penalty and the Charlie event both stop; the ticket 09
	# -5/min near-light rule is still intact, so sanity ends at 95, not 100.
	assert_almost_eq(_sanity_after(script, config, "night", true, 60.0), 95.0, 0.0001, "light stops the -50 penalty, leaving only the slow -5/min drain")
	assert_false(_has_event(_events_after(script, config, "night", true, 1.0), "charlie_damage"), "light stops the Charlie event")

func test_slow_dusk_rule_is_intact_and_never_stacks_with_darkness() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	assert_almost_eq(_sanity_after(script, config, "dusk", false, 60.0), 95.0, 0.0001, "dusk still drains only the slow -5/min")
	assert_almost_eq(_sanity_after(script, config, "day", true, 60.0), 95.0, 0.0001, "near light still drains only the slow -5/min")
	assert_almost_eq(_sanity_after(script, config, "night", false, 60.0), 50.0, 0.0001, "a dark night drains only the -50/min, never -55/min")

func test_a_light_source_within_configured_distance_counts_as_near() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var core = script.new(config)
	var state: Dictionary = _state_with_distance(script, config, "night", false, 2.0, 100.0, 100.0)
	var after: Dictionary = core.tick(state, 60.0)[0]
	assert_almost_eq(float(after["sanity"]), 95.0, 0.0001, "a nearby light source leaves only the slow -5/min drain")
	assert_eq(float(after["in_darkness"]), 0.0, "a nearby light source means the core is not in darkness")
	assert_false(_has_event(core.tick(state, 1.0)[1], "charlie_damage"), "a nearby light source stops the Charlie event")

func test_a_light_source_beyond_configured_distance_does_not_count_as_near() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var core = script.new(config)
	var state: Dictionary = _state_with_distance(script, config, "night", false, 50.0, 100.0, 100.0)
	var after: Dictionary = core.tick(state, 60.0)[0]
	assert_eq(float(after["sanity"]), 50.0, "a distant light source still costs the full -50/min")
	assert_eq(float(after["in_darkness"]), 1.0, "a distant light source leaves the core in darkness")
	assert_true(_has_event(core.tick(state, 1.0)[1], "charlie_damage"), "a distant light source does not stop Charlie")

func test_in_darkness_is_derived_from_phase_and_near_light_not_phase_alone() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var core = script.new(config)
	var night_dark: Dictionary = _state(script, config, "night", false, 100.0, 100.0)
	var night_lit: Dictionary = _state(script, config, "night", true, 100.0, 100.0)
	var dusk_dark: Dictionary = _state(script, config, "dusk", false, 100.0, 100.0)
	var day_dark: Dictionary = _state(script, config, "day", false, 100.0, 100.0)
	assert_eq(float(core.tick(night_dark, 1.0)[0]["in_darkness"]), 1.0, "an unlit night is darkness")
	assert_eq(float(core.tick(night_lit, 1.0)[0]["in_darkness"]), 0.0, "a lit night is not darkness")
	assert_eq(float(core.tick(dusk_dark, 1.0)[0]["in_darkness"]), 0.0, "dusk is not darkness")
	assert_eq(float(core.tick(day_dark, 1.0)[0]["in_darkness"]), 0.0, "day is not darkness")

func test_changing_only_the_configured_near_distance_moves_the_light_gate() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var near_spec: Dictionary = _derived_spec(config, "near_light")
	assert_false(near_spec.is_empty(), "a derived near-light field exists to be tuned")
	if near_spec.is_empty():
		return
	var alternatives: Array = near_spec["when"]["any_of"]
	var bounds: Array = (alternatives[1] as Dictionary)["all_of"]
	var core = script.new(config)
	var near_state: Dictionary = _state_with_distance(script, config, "night", false, 2.0, 100.0, 100.0)
	assert_eq(float(core.tick(near_state, 60.0)[0]["sanity"]), 95.0, "baseline treats distance 2 as near")
	# Config-only edit: shrink the near radius so distance 2 is now far away.
	(bounds[1] as Dictionary)["value"] = 1.0
	var tighter_core = script.new(config)
	assert_eq(float(tighter_core.tick(near_state, 60.0)[0]["sanity"]), 50.0, "the same distance is now darkness after a config-only edit")

func test_darkness_drain_floors_sanity_and_tick_leaves_caller_untouched() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var core = script.new(config)
	var state: Dictionary = _state(script, config, "night", false, 2.0, 100.0)
	var result: Array = core.tick(state, 60.0)
	assert_eq(float(result[0]["sanity"]), 0.0, "darkness sanity stops at the configured floor")
	assert_eq(float(state["sanity"]), 2.0, "tick leaves the caller state untouched")

func test_only_config_edits_change_the_darkness_rate_gates_and_damage() -> void:
	var script = _core_script()
	if script == null:
		return
	var shipped: Dictionary = _config()
	assert_almost_eq(_sanity_after(script, shipped, "night", false, 60.0), 50.0, 0.0001, "baseline is the shipped -50/min")

	# RED 1: change only the rate; the same dark minute costs half as much.
	var faster: Dictionary = shipped.duplicate(true)
	var rate_rule: Dictionary = _named_rule(faster, "conditional_rates", "total_darkness_sanity_drain")
	assert_false(rate_rule.is_empty(), "a darkness rate exists to be tuned")
	if rate_rule.is_empty():
		return
	rate_rule["per_second"] = -0.4166666666666667
	assert_almost_eq(_sanity_after(script, faster, "night", false, 60.0), 75.0, 0.0001, "a config-only rate edit drains 25 in one dark minute")

	# RED 2: change only the derived darkness phase gate; night stops, day starts.
	var regated: Dictionary = shipped.duplicate(true)
	var dark_spec: Dictionary = _derived_spec(regated, "in_darkness")
	assert_false(dark_spec.is_empty(), "a derived darkness field exists to be tuned")
	if dark_spec.is_empty():
		return
	var gates: Array = dark_spec["when"]["all_of"]
	(gates[0] as Dictionary)["value"] = "day"
	assert_eq(_sanity_after(script, regated, "night", false, 60.0), 100.0, "a config-only phase edit stops the night drain")
	assert_almost_eq(_sanity_after(script, regated, "day", false, 60.0), 50.0, 0.0001, "the same edit moves the drain to the configured phase")

	# RED 3: change only the derived near-light gate; light no longer stops -50.
	var relit: Dictionary = shipped.duplicate(true)
	var lit_spec: Dictionary = _derived_spec(relit, "in_darkness")
	var light_gates: Array = lit_spec["when"]["all_of"]
	(light_gates[1] as Dictionary)["value"] = 1.0
	assert_almost_eq(_sanity_after(script, relit, "night", true, 60.0), 45.0, 0.0001, "a config-only light-gate edit applies the -50 even with light (plus the slow -5)")
	assert_eq(_sanity_after(script, relit, "night", false, 60.0), 100.0, "the same edit stops the drain when no light is held")

	# RED 4: change only the Charlie event's darkness gate; the event follows it.
	var revent: Dictionary = shipped.duplicate(true)
	var event_rule: Dictionary = _named_rule(revent, "conditional_events", "charlie_damage")
	assert_false(event_rule.is_empty(), "a Charlie event rule exists to be tuned")
	if event_rule.is_empty():
		return
	event_rule["when"]["value"] = 0.0
	assert_false(_has_event(_events_after(script, revent, "night", false, 1.0), "charlie_damage"), "a config-only event-gate edit stops the dark-night event")
	assert_true(_has_event(_events_after(script, revent, "night", true, 1.0), "charlie_damage"), "the same edit moves the event to the lit condition")

	# RED 5: change only the damage rate; the health cost follows the config.
	var redamaged: Dictionary = shipped.duplicate(true)
	var damage_rule: Dictionary = _named_rule(redamaged, "conditional_events", "charlie_damage")
	damage_rule["damage"]["per_second"] = -0.5
	assert_almost_eq(_health_after(script, redamaged, "night", false, 60.0), 70.0, 0.0001, "a config-only damage edit doubles the dark-minute health cost")
