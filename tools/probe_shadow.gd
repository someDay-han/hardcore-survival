extends SceneTree

# Headless observation seam for ticket 11. Reads the real shipped config,
# drives only the public tick(state, delta) seam and prints externally
# observable values. No window, GPU, pixels or local timer. These are the exact
# lines verify_shadow_creatures.sh asserts against.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const CORE_PATH := "res://simulation/simulation_core.gd"

func _named_rule(config: Dictionary, section: String, name: String) -> Dictionary:
	var list: Variant = config.get(section, [])
	if list is Array:
		for rule in list:
			if rule is Dictionary and (str(rule.get("name", "")) == name or str(rule.get("field", "")) == name):
				return rule
	return {}

func _state(script, config: Dictionary, sanity: float, health: float, shadow: float) -> Dictionary:
	var state: Dictionary = script.create_initial_state(config)
	state["phase"] = "day"
	state["has_light"] = 0.0
	state["light_distance"] = -1.0
	state["sanity"] = sanity
	state["health"] = health
	state["shadow_creatures"] = shadow
	return state

func _shadow(script, config: Dictionary, sanity: float, shadow: float) -> float:
	var core = script.new(config)
	return float(core.tick(_state(script, config, sanity, 100.0, shadow), 1.0)[0]["shadow_creatures"])

func _attack(script, config: Dictionary, sanity: float, shadow: float) -> int:
	var core = script.new(config)
	var events: Array = core.tick(_state(script, config, sanity, 100.0, shadow), 1.0)[1]
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == "shadow_attack":
			return 1
	return 0

func _health(script, config: Dictionary, sanity: float, shadow: float) -> float:
	var core = script.new(config)
	return float(core.tick(_state(script, config, sanity, 100.0, shadow), 1.0)[0]["health"])

func _init() -> void:
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var script = load(CORE_PATH)
	var spec: Dictionary = _named_rule(config, "derived_fields", "shadow_creatures")
	var hyst: Dictionary = spec.get("hysteresis", {})
	var attack: Dictionary = _named_rule(config, "conditional_events", "shadow_attack")
	var damage: Dictionary = attack.get("damage", {})

	print("SHADOW_APPEAR_THRESHOLD:%.5f" % (float(hyst.get("cap", 0.0)) * float(hyst.get("set_ratio", 0.0))))
	print("SHADOW_CLEAR_THRESHOLD:%.5f" % (float(hyst.get("cap", 0.0)) * float(hyst.get("clear_ratio", 0.0))))
	print("SHADOW_ATTACK_PER_MIN:%.5f" % (float(damage.get("per_second", 0.0)) * 60.0))
	print("SHADOW_APPEAR_AT_15:%d" % int(_shadow(script, config, 15.0, 0.0)))
	print("SHADOW_APPEAR_BELOW_15:%d" % int(_shadow(script, config, 14.5, 0.0)))
	print("SHADOW_PERSIST_IN_BAND:%d" % int(_shadow(script, config, 16.0, 1.0)))
	print("SHADOW_EARLY_IN_BAND:%d" % int(_shadow(script, config, 16.0, 0.0)))
	print("SHADOW_CLEAR_AT_17_5:%d" % int(_shadow(script, config, 17.5, 1.0)))
	print("SHADOW_ATTACK_WHEN_ACTIVE:%d" % _attack(script, config, 15.0, 0.0))
	print("SHADOW_ATTACK_WHEN_GONE:%d" % _attack(script, config, 17.5, 1.0))
	print("SHADOW_HEALTH_1S:%.3f" % _health(script, config, 15.0, 0.0))
	quit(0)
