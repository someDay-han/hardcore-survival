extends GutTest

# Ticket 06: the playable scene is a VIEW of the simulation core. These tests
# observe only the scene's public behavior and node properties -- never pixels,
# never a display/GPU. The phase authority stays in tick(); the scene merely
# renders the state the core returns.

const VIEW_PATH := "res://scenes/DayNightView.tscn"
const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_CONFIG_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/day_night_visuals.json"
const CORE_PATH := "res://simulation/simulation_core.gd"

func _loader():
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "JSON config loader must exist")
	return loader

func _phase_field() -> String:
	var loader = _loader()
	if loader == null:
		return "phase"
	var config: Dictionary = loader.load_config(SIM_CONFIG_PATH)
	var sequences: Array = config.get("sequences", [])
	if sequences.is_empty():
		return "phase"
	return str(sequences[0].get("value_field", "phase"))

func _visuals() -> Dictionary:
	var loader = _loader()
	if loader == null:
		return {}
	return loader.load_config(VISUALS_PATH)

func _make_view():
	var packed = load(VIEW_PATH)
	if packed == null:
		return null
	var view = packed.instantiate()
	add_child_autofree(view)
	# The main scene advances itself; tests drive advance() explicitly so a
	# frame boundary can never repaint the view mid-assertion.
	view.set_process(false)
	return view

func test_each_core_phase_paints_a_distinct_background_and_label() -> void:
	var view = _make_view()
	assert_not_null(view, "the day/night view scene must exist and instantiate")
	if view == null:
		return
	var phases: Array = _visuals().get("phases", {}).keys()
	assert_eq(phases.size(), 3, "visuals config maps each of the three phases")
	var field := _phase_field()

	var seen_colors := {}
	var seen_labels := {}
	for phase in phases:
		view.apply_state({field: phase})
		var color: Color = view.get_node("Background").color
		var label: String = view.get_node("PhaseLabel").text
		assert_false(seen_colors.has(color), "phase '%s' uses a background color no other phase uses" % phase)
		assert_false(seen_labels.has(label), "phase '%s' shows a label no other phase uses" % phase)
		seen_colors[color] = phase
		seen_labels[label] = phase

func _change_event() -> String:
	var loader = _loader()
	if loader == null:
		return ""
	var config: Dictionary = loader.load_config(SIM_CONFIG_PATH)
	var sequences: Array = config.get("sequences", [])
	if sequences.is_empty():
		return ""
	return str(sequences[0].get("change_event", ""))

func _sim_sequence() -> Dictionary:
	var loader = _loader()
	var config: Dictionary = loader.load_config(SIM_CONFIG_PATH)
	var sequences: Array = config.get("sequences", [])
	return sequences[0] if not sequences.is_empty() else {}

func test_view_surfaces_only_the_phase_change_event_emitted_by_the_core() -> void:
	var view = _make_view()
	assert_true(view.has_method("get_last_phase_change"), "the view must expose the core phase-change event it consumed")
	if not view.has_method("get_last_phase_change"):
		return
	var sequence := _sim_sequence()
	var segment_seconds := float(sequence.get("seconds_per_segment", 0.0))
	var change_event := _change_event()

	# A tick that stays inside the first phase emits no event.
	view.advance(segment_seconds)
	assert_eq(view.get_last_phase_change(), {}, "no core event means no event surfaced by the view")
	assert_eq(view.get_displayed_phase(), "day", "the view stays on the core's initial phase")

	# The tick that reaches segment 8 crosses day -> dusk in the core.
	view.advance(segment_seconds * 7.0)
	var event: Dictionary = view.get_last_phase_change()
	assert_eq(event.get("type", ""), change_event, "event type is the configured change_event, not a local guess")
	assert_eq(event.get("previous", ""), "day", "event names the phase the core left")
	assert_eq(event.get("current", ""), "dusk", "event names the phase the core entered")
	assert_eq(view.get_displayed_phase(), "dusk", "the view repaints to the phase the core entered on that very tick")

	# Another tick inside dusk emits nothing; the view must not invent one.
	view.advance(segment_seconds)
	assert_eq(view.get_last_phase_change(), {}, "a core-quiet tick surfaces no event and keeps the view on dusk")
	assert_eq(view.get_displayed_phase(), "dusk", "the view does not change phase without a core change")

func test_view_sequence_over_one_day_matches_an_independent_core_run() -> void:
	var loader = _loader()
	var sim_config: Dictionary = loader.load_config(SIM_CONFIG_PATH)
	var sequence := _sim_sequence()
	var segment_seconds := float(sequence.get("seconds_per_segment", 0.0))
	var segments := int(sequence.get("segments", 0))
	var field := _phase_field()

	var core_script = load(CORE_PATH)
	var core = core_script.new(sim_config)
	var state: Dictionary = core_script.create_initial_state(sim_config)
	var expected: Array = []
	for i in range(segments):
		state = core.tick(state, segment_seconds)[0]
		expected.append(str(state[field]))

	var view = _make_view()
	var observed: Array = []
	var observed_colors: Array = []
	var observed_labels: Array = []
	for i in range(segments):
		view.advance(segment_seconds)
		observed.append(view.get_displayed_phase())
		observed_colors.append(view.get_node("Background").color)
		observed_labels.append(view.get_node("PhaseLabel").text)
	assert_eq(observed, expected, "the view's phase at every tick equals the core's phase")
	assert_eq(observed_colors.front(), observed_colors.back(), "after a full day the scene is back to the first phase's color")

	# The properties painted at each tick must be exactly the config values for
	# the core phase at that tick -- the config is the single source of the look.
	var phases: Dictionary = _visuals().get("phases", {})
	for i in range(observed.size()):
		var spec: Dictionary = phases[expected[i]]
		var rgba: Array = spec["color"]
		var expected_color := Color(float(rgba[0]), float(rgba[1]), float(rgba[2]), float(rgba[3]))
		assert_eq(observed_colors[i], expected_color, "tick %d paints the configured color for '%s'" % [i, expected[i]])
		assert_eq(observed_labels[i], str(spec["label"]), "tick %d paints the configured label for '%s'" % [i, expected[i]])

func test_view_repaints_immediately_from_a_core_state_without_a_frame() -> void:
	var view = _make_view()
	var loader = _loader()
	var sim_config: Dictionary = loader.load_config(SIM_CONFIG_PATH)
	var core_script = load(CORE_PATH)
	var core = core_script.new(sim_config)
	var sequence := _sim_sequence()
	# Drive the core alone to a night state, then hand that state to the view.
	var state: Dictionary = core_script.create_initial_state(sim_config)
	for i in range(int(sequence.get("segments", 0))):
		state = core.tick(state, float(sequence.get("seconds_per_segment", 0.0)))[0]
		if str(state[_phase_field()]) == "night":
			break
	assert_eq(str(state[_phase_field()]), "night", "the independent core reaches night on its own")
	view.apply_state(state)
	assert_eq(view.get_displayed_phase(), "night", "the view reflects the handed-in core state at once")
	var spec: Dictionary = _visuals()["phases"]["night"]
	var rgba: Array = spec["color"]
	assert_eq(view.get_node("Background").color, Color(float(rgba[0]), float(rgba[1]), float(rgba[2]), float(rgba[3])), "repaint uses the configured night color")
	assert_eq(view.get_node("PhaseLabel").text, str(spec["label"]), "repaint uses the configured night label")
