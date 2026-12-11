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

func _state(script, config: Dictionary, phase: String, has_light: bool, sanity: float, health: float) -> Dictionary:
	var state: Dictionary = script.create_initial_state(config)
	state["phase"] = phase
	state["has_light"] = has_light
	state["sanity"] = sanity
	state["health"] = health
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

	# RED 2: change only the phase gate; night stops draining and day starts.
	var regated: Dictionary = shipped.duplicate(true)
	var gate_rule: Dictionary = _named_rule(regated, "conditional_rates", "total_darkness_sanity_drain")
	var gates: Array = gate_rule["when"]["all_of"]
	(gates[0] as Dictionary)["value"] = "day"
	assert_eq(_sanity_after(script, regated, "night", false, 60.0), 100.0, "a config-only phase edit stops the night drain")
	assert_almost_eq(_sanity_after(script, regated, "day", false, 60.0), 50.0, 0.0001, "the same edit moves the drain to the configured phase")

	# RED 3: change only the light gate; holding light no longer stops the -50.
	var relit: Dictionary = shipped.duplicate(true)
	var light_rule: Dictionary = _named_rule(relit, "conditional_rates", "total_darkness_sanity_drain")
	var light_gates: Array = light_rule["when"]["all_of"]
	(light_gates[1] as Dictionary)["value"] = 1.0
	assert_almost_eq(_sanity_after(script, relit, "night", true, 60.0), 45.0, 0.0001, "a config-only light-gate edit applies the -50 even with light (plus the slow -5)")
	assert_eq(_sanity_after(script, relit, "night", false, 60.0), 100.0, "the same edit stops the drain when no light is held")

	# RED 4: change only the Charlie event's light gate; the event follows it.
	var revent: Dictionary = shipped.duplicate(true)
	var event_rule: Dictionary = _named_rule(revent, "conditional_events", "charlie_damage")
	assert_false(event_rule.is_empty(), "a Charlie event rule exists to be tuned")
	if event_rule.is_empty():
		return
	var event_gates: Array = event_rule["when"]["all_of"]
	(event_gates[1] as Dictionary)["value"] = 1.0
	assert_false(_has_event(_events_after(script, revent, "night", false, 1.0), "charlie_damage"), "a config-only event-gate edit stops the dark-night event")
	assert_true(_has_event(_events_after(script, revent, "night", true, 1.0), "charlie_damage"), "the same edit moves the event to the lit condition")

	# RED 5: change only the damage rate; the health cost follows the config.
	var redamaged: Dictionary = shipped.duplicate(true)
	var damage_rule: Dictionary = _named_rule(redamaged, "conditional_events", "charlie_damage")
	damage_rule["damage"]["per_second"] = -0.5
	assert_almost_eq(_health_after(script, redamaged, "night", false, 60.0), 70.0, 0.0001, "a config-only damage edit doubles the dark-minute health cost")
