extends GutTest

# Ticket 09: sanity rules live in the single tick core and its config-driven
# rule set. Every expected value below is an independent, known-good literal
# from the verified research baseline (100 cap, -5 per minute = 95 after 60s
# and 90 after 120s); none is recomputed the way the implementation computes it,
# so a test can disagree with the core. No clock, node or rendering is involved.
#
# Seam under test: SimulationCore.tick(state, delta) and
# SimulationCore.create_initial_state(config), with config-only mutations.
# What this catches: a wrong rate, a wrong gate, a second clock, or a hidden
# hardcode. What it misses: how the number is painted (test_sanity_bar.gd).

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

func _rule(config: Dictionary, field: String) -> Dictionary:
	var rules: Variant = config.get("conditional_rates", [])
	if rules is Array:
		for rule in rules:
			if rule is Dictionary and str(rule.get("field", "")) == field:
				return rule
	return {}

func _state(script, config: Dictionary, phase: String, has_light: bool, sanity: float) -> Dictionary:
	var state: Dictionary = script.create_initial_state(config)
	state["phase"] = phase
	state["has_light"] = 1.0 if has_light else 0.0
	state["sanity"] = sanity
	return state

func _state_with_distance(script, config: Dictionary, phase: String, has_light: bool, distance: float, sanity: float) -> Dictionary:
	var state: Dictionary = _state(script, config, phase, has_light, sanity)
	state["light_distance"] = distance
	return state

func _drain(script, config: Dictionary, phase: String, has_light: bool, sanity: float, seconds: float) -> float:
	var core = script.new(config)
	var state: Dictionary = _state(script, config, phase, has_light, sanity)
	return float(core.tick(state, seconds)[0]["sanity"])

func test_new_game_starts_with_full_sanity_from_config() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var state: Dictionary = script.create_initial_state(config)
	assert_true(state.has("sanity"), "sanity belongs to the core state shape")
	assert_true(state.has("has_light"), "light is a core input field, not a render concern")
	assert_true(state.has("light_distance"), "distance to light is a core input field")
	assert_eq(float(state["sanity"]), 100.0, "a new game begins with full sanity")
	var rule: Dictionary = _rule(config, "sanity")
	assert_almost_eq(float(rule.get("max", -1.0)), 100.0, 0.0001, "the sanity cap comes from config")

func test_dusk_drains_sanity_at_the_verified_five_per_minute() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	assert_almost_eq(_drain(script, config, "dusk", false, 100.0, 60.0), 95.0, 0.0001, "one dusk minute costs exactly 5 sanity")
	assert_almost_eq(_drain(script, config, "dusk", false, 100.0, 120.0), 90.0, 0.0001, "two dusk minutes cost exactly 10 sanity")

func test_near_light_drains_sanity_at_the_verified_five_per_minute() -> void:
	var script = _core_script()
	if script == null:
		return
	assert_almost_eq(_drain(script, _config(), "day", true, 100.0, 60.0), 95.0, 0.0001, "one minute near a light costs exactly 5 sanity")

func test_a_light_source_within_distance_drains_at_the_slow_rate() -> void:
	var script = _core_script()
	if script == null:
		return
	var core = script.new(_config())
	var state: Dictionary = _state_with_distance(script, _config(), "day", false, 2.0, 100.0)
	assert_almost_eq(float(core.tick(state, 60.0)[0]["sanity"]), 95.0, 0.0001, "within the configured distance counts as near a light source")

func test_a_light_source_beyond_distance_does_not_drain_sanity() -> void:
	var script = _core_script()
	if script == null:
		return
	var core = script.new(_config())
	var state: Dictionary = _state_with_distance(script, _config(), "day", false, 50.0, 100.0)
	assert_eq(float(core.tick(state, 60.0)[0]["sanity"]), 100.0, "beyond the configured distance does not count as near")

func test_full_day_without_light_does_not_drain_sanity() -> void:
	var script = _core_script()
	if script == null:
		return
	assert_eq(_drain(script, _config(), "day", false, 100.0, 60.0), 100.0, "daylight without light input keeps sanity full")

func test_dusk_is_an_alternative_to_light_not_an_addition() -> void:
	var script = _core_script()
	if script == null:
		return
	# The verified rule is an OR: dusk OR near light is -5/min, never -10/min.
	assert_almost_eq(_drain(script, _config(), "dusk", true, 100.0, 60.0), 95.0, 0.0001, "dusk plus light still drains only one -5/min")

func test_sanity_floors_at_the_configured_minimum_and_caller_state_is_untouched() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var core = script.new(config)
	var state: Dictionary = _state(script, config, "dusk", false, 2.0)
	var after: Dictionary = core.tick(state, 60.0)[0]
	assert_eq(float(after["sanity"]), 0.0, "sanity stops at the configured floor, never negative")
	assert_eq(float(state["sanity"]), 2.0, "tick leaves the caller state untouched")

func test_changing_only_config_changes_the_rate_and_the_gate() -> void:
	var script = _core_script()
	if script == null:
		return
	var shipped: Dictionary = _config()
	var shipped_dusk: float = _drain(script, shipped, "dusk", false, 100.0, 60.0)
	var shipped_light: float = _drain(script, shipped, "day", true, 100.0, 60.0)
	assert_almost_eq(shipped_dusk, 95.0, 0.0001, "shipped dusk drains 5 per minute")
	assert_almost_eq(shipped_light, 95.0, 0.0001, "shipped light drains 5 per minute")

	# RED 1: only the rate changes, so the same dusk minute drains twice as fast.
	var faster: Dictionary = shipped.duplicate(true)
	var faster_rule: Dictionary = _rule(faster, "sanity")
	assert_false(faster_rule.is_empty(), "a config-driven sanity rule exists to be tuned")
	if faster_rule.is_empty():
		return
	assert_almost_eq(float(faster_rule["per_second"]) * 60.0, -5.0, 0.0001, "the shipped rate is the verified -5 per minute")
	faster_rule["per_second"] = float(faster_rule["per_second"]) * 2.0
	assert_almost_eq(_drain(script, faster, "dusk", false, 100.0, 60.0), 90.0, 0.0001, "a config-only rate edit drains 10 in one dusk minute")

	# RED 2: only the phase gate changes, so dusk stops and night starts.
	var regated: Dictionary = shipped.duplicate(true)
	var regated_rule: Dictionary = _rule(regated, "sanity")
	var alternatives: Array = regated_rule["when"]["any_of"]
	(alternatives[0] as Dictionary)["value"] = "night"
	assert_eq(_drain(script, regated, "dusk", false, 100.0, 60.0), 100.0, "a config-only phase-gate edit stops the dusk drain")
	# Ticket 10 adds an independent -50/min total-darkness rule. With the slow
	# rule re-gated to night, a dark night now takes both rates (-5 and -50),
	# so the correct observation is 100 - 5 - 50 = 45, not 95.
	assert_almost_eq(_drain(script, regated, "night", false, 100.0, 60.0), 45.0, 0.0001, "the same edit moves the slow drain to the configured phase, which also takes the darkness penalty")

	# RED 3: only the light gate changes, so light stops and unlit day starts.
	var relighted: Dictionary = shipped.duplicate(true)
	var relighted_rule: Dictionary = _rule(relighted, "sanity")
	var relit_alternatives: Array = relighted_rule["when"]["any_of"]
	(relit_alternatives[1] as Dictionary)["value"] = 0.0
	assert_eq(_drain(script, relighted, "day", true, 100.0, 60.0), 100.0, "a config-only light-gate edit stops the near-light drain")
	assert_almost_eq(_drain(script, relighted, "day", false, 100.0, 60.0), 95.0, 0.0001, "the same edit drains an unlit day instead")
