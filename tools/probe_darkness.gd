extends SceneTree

# Headless observation seam for ticket 10. Reads the real shipped configs,
# drives the single core tick() seam and prints only externally observable
# values. No window, GPU, pixels or local timer. Values printed here are what
# verify_darkness.sh asserts against.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const CORE_PATH := "res://simulation/simulation_core.gd"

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
	state["has_light"] = 1.0 if has_light else 0.0
	state["sanity"] = sanity
	state["health"] = health
	return state

func _read_field(script, config: Dictionary, phase: String, has_light: bool, field: String, seconds: float) -> float:
	var core = script.new(config)
	return float(core.tick(_state(script, config, phase, has_light, 100.0, 100.0), seconds)[0][field])

func _charlie_flag(script, config: Dictionary, phase: String, has_light: bool) -> int:
	var core = script.new(config)
	var events: Array = core.tick(_state(script, config, phase, has_light, 100.0, 100.0), 1.0)[1]
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == "charlie_damage":
			return 1
	return 0

func _init() -> void:
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var script = load(CORE_PATH)

	var rate_rule: Dictionary = _named_rule(config, "conditional_rates", "total_darkness_sanity_drain")
	var event_rule: Dictionary = _named_rule(config, "conditional_events", "charlie_damage")
	var damage: Dictionary = event_rule.get("damage", {})

	print("DARKNESS_RATE_PER_MIN:%.5f" % (float(rate_rule.get("per_second", 0.0)) * 60.0))
	print("DARKNESS_DAMAGE_PER_MIN:%.5f" % (float(damage.get("per_second", 0.0)) * 60.0))

	# One seam, one rule: total darkness is night AND no light.
	print("DARKNESS_NIGHT_60S:%.3f" % _read_field(script, config, "night", false, "sanity", 60.0))
	print("DARKNESS_NIGHT_120S:%.3f" % _read_field(script, config, "night", false, "sanity", 120.0))
	print("DARKNESS_NIGHT_LIGHT_60S:%.3f" % _read_field(script, config, "night", true, "sanity", 60.0))
	print("DARKNESS_DUSK_60S:%.3f" % _read_field(script, config, "dusk", false, "sanity", 60.0))
	print("DARKNESS_DAY_DARK_60S:%.3f" % _read_field(script, config, "day", false, "sanity", 60.0))

	# The Charlie damage event is emitted only in total darkness.
	print("DARKNESS_CHARLIE_NIGHT:%d" % _charlie_flag(script, config, "night", false))
	print("DARKNESS_CHARLIE_NIGHT_LIGHT:%d" % _charlie_flag(script, config, "night", true))
	print("DARKNESS_CHARLIE_DUSK:%d" % _charlie_flag(script, config, "dusk", false))
	print("DARKNESS_CHARLIE_DAY:%d" % _charlie_flag(script, config, "day", false))

	# Charlie's damage is real health loss from the same config-driven rule.
	print("DARKNESS_HEALTH_NIGHT_60S:%.3f" % _read_field(script, config, "night", false, "health", 60.0))
	print("DARKNESS_HEALTH_NIGHT_LIGHT_60S:%.3f" % _read_field(script, config, "night", true, "health", 60.0))

	# Floor and purity: tick never mutates its input.
	var core = script.new(config)
	var nearly_empty: Dictionary = _state(script, config, "night", false, 2.0, 100.0)
	var floored: Dictionary = core.tick(nearly_empty, 60.0)[0]
	print("DARKNESS_FLOOR:%.3f" % float(floored["sanity"]))
	print("DARKNESS_CALLER:%.3f" % float(nearly_empty["sanity"]))
	quit(0)
