extends SceneTree

# Headless observation seam for ticket 07. Reads the real shipped configs,
# drives the single core tick() and the real scene's public methods, and prints
# only externally observable values. No window, GPU, pixels or local timer.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/hunger_visuals.json"
const CORE_PATH := "res://simulation/simulation_core.gd"
const VIEW_PATH := "res://scenes/DayNightView.tscn"

func _hunger_rate(config: Dictionary, field: String) -> Dictionary:
	var rates: Variant = config.get("rates", [])
	if rates is Array:
		for rate in rates:
			if rate is Dictionary and str(rate.get("field", "")) == field:
				return rate
	return {}

func _init() -> void:
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var visuals: Dictionary = loader.load_config(VISUALS_PATH)
	var core_script = load(CORE_PATH)
	var core = core_script.new(config)
	var field: String = str(visuals["field"])
	var rate := _hunger_rate(config, field)
	var cap := float(rate.get("max", -1.0))
	var state: Dictionary = core_script.create_initial_state(config)
	var initial := float(state[field])

	var minute: Dictionary = core.tick(state, 60.0)[0]
	var day: Dictionary = core.tick(state, 480.0)[0]
	var drained: Dictionary = state
	for i in range(5):
		drained = core.tick(drained, 480.0)[0]
	var floored_again: Dictionary = core.tick(drained, 60.0)[0]

	print("HUNGER_FIELD:" + field)
	print("HUNGER_RATE:%.5f" % float(rate.get("per_second", 0.0)))
	print("HUNGER_CAP:%.3f" % cap)
	print("HUNGER_INITIAL:%.3f" % initial)
	print("HUNGER_AFTER_MINUTE:%.3f" % float(minute[field]))
	print("HUNGER_AFTER_DAY:%.3f" % float(day[field]))
	print("HUNGER_MINUTE_DRAIN:%.3f" % (initial - float(minute[field])))
	print("HUNGER_DAY_DRAIN:%.3f" % (initial - float(day[field])))
	print("HUNGER_FLOOR:%.3f" % float(drained[field]))
	print("HUNGER_FLOOR_AGAIN:%.3f" % float(floored_again[field]))
	print("HUNGER_HEALTH_AT_ZERO:%.3f" % float(floored_again["health"]))

	# The real playable scene, driven only through its public seam.
	var view = load(VIEW_PATH).instantiate()
	get_root().add_child(view)
	view.set_process(false)
	view.initialize()
	var half_state: Dictionary = state.duplicate(true)
	half_state[field] = initial * 0.5
	view.apply_state(half_state)
	print("HUNGER_BAR_VALUE:%.3f" % view.get_displayed_hunger())
	print("HUNGER_BAR_RATIO:%.5f" % view.get_hunger_ratio())
	print("HUNGER_BAR_CAP:%.3f" % view.get_hunger_cap())
	print("HUNGER_BAR_FILL:%.3f" % view.get_node("HungerFill").size.x)
	print("HUNGER_BAR_LABEL:" + view.get_node("HungerLabel").text)

	# Advance the view in lockstep with an independent core: no local countdown.
	var advanced: Dictionary = state
	for i in range(8):
		advanced = core.tick(advanced, 30.0)[0]
		view.advance(30.0)
	print("HUNGER_BAR_AFTER_STEPS:%.3f" % view.get_displayed_hunger())
	print("HUNGER_BAR_EXPECTED_STEPS:%.3f" % float(advanced[field]))
	quit(0)
