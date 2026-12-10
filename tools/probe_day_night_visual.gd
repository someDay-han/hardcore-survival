extends SceneTree

# Headless observation seam for ticket 06. Instantiates the real playable
# scene, drives it with the core cadence from config, and prints the scene's
# node properties. No window, no GPU, no pixels: only node state is read.

const VIEW_PATH := "res://scenes/DayNightView.tscn"
const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_CONFIG_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/day_night_visuals.json"

func _make_view():
	var view = load(VIEW_PATH).instantiate()
	get_root().add_child(view)
	view.set_process(false)
	# A SceneTree script's _init() runs before queued _ready() callbacks, so
	# initialize the view synchronously through its public seam.
	view.initialize()
	return view

func _init() -> void:
	var loader = load(LOADER_PATH)
	var sim_config: Dictionary = loader.load_config(SIM_CONFIG_PATH)
	var sequence: Dictionary = sim_config["sequences"][0]
	var field: String = str(sequence["value_field"])
	var segment_seconds: float = float(sequence["seconds_per_segment"])
	var segments: int = int(sequence["segments"])

	# Drive one full day through the scene's own advance() (core-driven).
	var order_view = _make_view()
	var order: Array = []
	for i in range(segments):
		order_view.advance(segment_seconds)
		order.append(order_view.get_displayed_phase())
	print("VISUAL_ORDER:" + ",".join(PackedStringArray(order)))
	# One-based segment index, matching how a player counts "the 12th step".
	print("VISUAL_NIGHT_SEGMENT:%d" % (order.find("night") + 1))

	# Ask the scene to paint each phase it actually visited, then read the
	# public node properties that a phone would display.
	var map_view = _make_view()
	var seen: Array = []
	for phase in order:
		if seen.has(phase):
			continue
		seen.append(phase)
		map_view.apply_state({field: phase})
		var color: Color = map_view.get_node("Background").color
		var label: String = map_view.get_node("PhaseLabel").text
		print("VISUAL_%s:%s|%s" % [phase, color.to_html(), label])
	quit(0)
