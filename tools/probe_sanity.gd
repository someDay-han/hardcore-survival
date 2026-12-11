extends SceneTree

# Headless observation seam for ticket 09. Reads the real shipped configs,
# drives the single core tick() seam and the real scene's public methods, and
# prints only externally observable values. No window, GPU, pixels or local
# timer. Values printed here are what verify_sanity.sh asserts against.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/sanity_visuals.json"
const CORE_PATH := "res://simulation/simulation_core.gd"
const VIEW_PATH := "res://scenes/DayNightView.tscn"

func _rule(config: Dictionary, section: String, field: String) -> Dictionary:
	var list: Variant = config.get(section, [])
	if list is Array:
		for rule in list:
			if rule is Dictionary and str(rule.get("field", "")) == field:
				return rule
	return {}

func _state(script, config: Dictionary, phase: String, has_light: bool, sanity: float) -> Dictionary:
	var state: Dictionary = script.create_initial_state(config)
	state["phase"] = phase
	state["has_light"] = 1.0 if has_light else 0.0
	state["sanity"] = sanity
	return state

func _read_sanity(script, config: Dictionary, phase: String, has_light: bool, sanity: float, seconds: float) -> float:
	var core = script.new(config)
	return float(core.tick(_state(script, config, phase, has_light, sanity), seconds)[0]["sanity"])

func _init() -> void:
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var visuals: Dictionary = loader.load_config(VISUALS_PATH)
	var script = load(CORE_PATH)
	var field: String = str(visuals["field"])

	var cap_rule := _rule(config, "rates", field)
	var drain_rule := _rule(config, "conditional_rates", field)
	var initial: Dictionary = script.create_initial_state(config)

	print("SANITY_FIELD:" + field)
	print("SANITY_INITIAL:%.3f" % float(initial["sanity"]))
	print("SANITY_CAP:%.3f" % float(cap_rule.get("max", -1.0)))
	print("SANITY_RATE_PER_MIN:%.5f" % (float(drain_rule.get("per_second", 0.0)) * 60.0))

	# One seam, one rule: dusk and light are alternative gates for the rate.
	print("SANITY_DUSK_60S:%.3f" % _read_sanity(script, config, "dusk", false, 100.0, 60.0))
	print("SANITY_DUSK_120S:%.3f" % _read_sanity(script, config, "dusk", false, 100.0, 120.0))
	print("SANITY_LIGHT_60S:%.3f" % _read_sanity(script, config, "day", true, 100.0, 60.0))
	print("SANITY_DAY_DARK_60S:%.3f" % _read_sanity(script, config, "day", false, 100.0, 60.0))
	print("SANITY_BOTH_60S:%.3f" % _read_sanity(script, config, "dusk", true, 100.0, 60.0))
	print("SANITY_NIGHT_60S:%.3f" % _read_sanity(script, config, "night", false, 100.0, 60.0))

	# Floor and purity: tick never mutates its input.
	var core = script.new(config)
	var nearly_empty: Dictionary = _state(script, config, "dusk", false, 2.0)
	var floored: Dictionary = core.tick(nearly_empty, 60.0)[0]
	print("SANITY_FLOOR:%.3f" % float(floored["sanity"]))
	print("SANITY_CALLER:%.3f" % float(nearly_empty["sanity"]))

	# The real playable scene, driven only through its public seam.
	var view = load(VIEW_PATH).instantiate()
	get_root().add_child(view)
	view.set_process(false)
	view.initialize()
	var half: Dictionary = script.create_initial_state(config)
	half[field] = 50.0
	view.apply_state(half)
	print("SANITY_BAR_VALUE:%.3f" % view.get_displayed_sanity())
	print("SANITY_BAR_RATIO:%.5f" % view.get_sanity_ratio())
	print("SANITY_BAR_CAP:%.3f" % view.get_sanity_cap())
	print("SANITY_BAR_FILL:%.3f" % view.get_node("SanityFill").size.x)
	print("SANITY_BAR_LABEL:" + view.get_node("SanityLabel").text)

	# Light is supplied as input; the core alone applies the rule.
	var unlit = load(VIEW_PATH).instantiate()
	get_root().add_child(unlit)
	unlit.set_process(false)
	unlit.initialize()
	unlit.advance(60.0)
	print("SANITY_UNLIT_INPUT_60S:%.3f" % unlit.get_displayed_sanity())
	var lit = load(VIEW_PATH).instantiate()
	get_root().add_child(lit)
	lit.set_process(false)
	lit.initialize()
	lit.set_light_input(true, 2.0)
	lit.advance(60.0)
	print("SANITY_LIGHT_INPUT_60S:%.3f" % lit.get_displayed_sanity())
	quit(0)
