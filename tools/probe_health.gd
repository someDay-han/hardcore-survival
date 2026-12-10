extends SceneTree

# Headless observation seam for ticket 08. Reads the real shipped configs,
# drives the single core tick()/action seam and the real scene's public methods,
# and prints only externally observable values. No window, GPU, pixels or
# local timer. Values printed here are what verify_health.sh asserts against.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/health_visuals.json"
const CORE_PATH := "res://simulation/simulation_core.gd"
const VIEW_PATH := "res://scenes/DayNightView.tscn"

func _rule(config: Dictionary, section: String, field: String) -> Dictionary:
	var list: Variant = config.get(section, [])
	if list is Array:
		for rule in list:
			if rule is Dictionary and str(rule.get("field", "")) == field:
				return rule
	return {}

func _state(script, config: Dictionary, watched: float, value: float) -> Dictionary:
	var state: Dictionary = script.create_initial_state(config)
	state["hunger"] = watched
	state["health"] = value
	return state

func _count(events: Array, type: String) -> int:
	var total: int = 0
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			total += 1
	return total

func _init() -> void:
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var visuals: Dictionary = loader.load_config(VISUALS_PATH)
	var script = load(CORE_PATH)
	var core = script.new(config)
	var field: String = str(visuals["field"])

	var cap_rule := _rule(config, "rates", field)
	var damage_rule := _rule(config, "conditional_rates", field)
	var initial: Dictionary = script.create_initial_state(config)

	print("HEALTH_FIELD:" + field)
	print("HEALTH_INITIAL:%.3f" % float(initial["health"]))
	print("HEALTH_CAP:%.3f" % float(cap_rule.get("max", -1.0)))
	print("HEALTH_DAMAGE_RATE:%.5f" % float(damage_rule.get("per_second", 0.0)))

	# Fed versus starved, through the same tick seam.
	var fed: Dictionary = _state(script, config, 150.0, 100.0)
	print("HEALTH_FED_4S:%.3f" % float(core.tick(fed, 4.0)[0]["health"]))
	var starved: Dictionary = _state(script, config, 0.0, 100.0)
	print("HEALTH_STARVE_1S:%.3f" % float(core.tick(starved, 1.0)[0]["health"]))
	print("HEALTH_STARVE_4S:%.3f" % float(core.tick(starved, 4.0)[0]["health"]))

	# Boundary: hold the watched field fixed by disabling its normal drain.
	var held: Dictionary = config.duplicate(true)
	for rule in held.get("rates", []):
		if rule is Dictionary and str(rule.get("field", "")) == "hunger":
			rule["per_second"] = 0.0
	var held_core = script.new(held)
	var almost: Dictionary = _state(script, held, 0.001, 100.0)
	var zero: Dictionary = _state(script, held, 0.0, 100.0)
	print("HEALTH_BOUNDARY_ABOVE:%.3f" % float(held_core.tick(almost, 4.0)[0]["health"]))
	print("HEALTH_BOUNDARY_ZERO:%.3f" % float(held_core.tick(zero, 4.0)[0]["health"]))

	# The config-driven eat action and the stop-loss after being fed.
	var hungry: Dictionary = _state(script, config, 0.0, 90.0)
	var eaten: Dictionary = core.apply_action(hungry, "eat")[0]
	print("HEALTH_EAT_HUNGER:%.3f" % float(eaten["hunger"]))
	print("HEALTH_EAT_HEALTH:%.3f" % float(eaten["health"]))
	print("HEALTH_AFTER_EAT_4S:%.3f" % float(core.tick(eaten, 4.0)[0]["health"]))

	# Floor and death event emitted exactly once.
	var dying: Dictionary = _state(script, config, 0.0, 1.0)
	var first: Array = core.tick(dying, 4.0)
	print("HEALTH_FLOOR:%.3f" % float(first[0]["health"]))
	print("HEALTH_DEATH_EVENTS:%d" % _count(first[1], "death"))
	var second: Array = core.tick(first[0], 4.0)
	print("HEALTH_DEATH_REPEAT:%d" % _count(second[1], "death"))

	# The real playable scene, driven only through its public seam.
	var view = load(VIEW_PATH).instantiate()
	get_root().add_child(view)
	view.set_process(false)
	view.initialize()
	var half: Dictionary = script.create_initial_state(config)
	half[field] = 50.0
	view.apply_state(half)
	print("HEALTH_BAR_VALUE:%.3f" % view.get_displayed_health())
	print("HEALTH_BAR_RATIO:%.5f" % view.get_health_ratio())
	print("HEALTH_BAR_CAP:%.3f" % view.get_health_cap())
	print("HEALTH_BAR_FILL:%.3f" % view.get_node("HealthFill").size.x)
	print("HEALTH_BAR_LABEL:" + view.get_node("HealthLabel").text)
	quit(0)
