extends GutTest

# Ticket 08 view seam: the health bar is a VIEW of core state. It owns no
# clock, no health counter and no damage rule; every readout must equal
# whatever state the core produced. Observations are limited to public methods
# and node properties -- no pixels, no display, no GPU.

const VIEW_PATH := "res://scenes/DayNightView.tscn"
const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_CONFIG_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/health_visuals.json"
const CORE_PATH := "res://simulation/simulation_core.gd"

func _loader():
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "config loader must exist")
	return loader

func _visuals() -> Dictionary:
	var loader = _loader()
	if loader == null:
		return {}
	return loader.load_config(VISUALS_PATH)

func _field() -> String:
	return str(_visuals().get("field", ""))

func _cap_from_config() -> float:
	var config: Dictionary = _loader().load_config(SIM_CONFIG_PATH)
	var rates: Variant = config.get("rates", [])
	if rates is Array:
		for rate in rates:
			if rate is Dictionary and str(rate.get("field", "")) == "health":
				return float(rate.get("max", -1.0))
	return -1.0

func _make_view():
	var packed = load(VIEW_PATH)
	if packed == null:
		return null
	var view = packed.instantiate()
	add_child_autofree(view)
	view.set_process(false)
	return view

func _read(view, method: String):
	if view == null or not view.has_method(method):
		return null
	return view.call(method)

func test_view_exposes_health_readouts_sourced_from_config() -> void:
	var view = _make_view()
	assert_not_null(view, "the playable scene must instantiate")
	if view == null:
		return
	assert_true(view.has_method("get_displayed_health"), "view exposes the health value it displays")
	assert_true(view.has_method("get_health_ratio"), "view exposes the bar fill ratio")
	assert_true(view.has_method("get_health_cap"), "view exposes the cap it normalizes against")
	assert_eq(_read(view, "get_health_cap"), _cap_from_config(), "the cap comes from config, not a literal")

func test_bar_reflects_the_state_it_is_handed() -> void:
	var view = _make_view()
	if view == null or not view.has_method("apply_state"):
		return
	var field := _field()
	assert_ne(field, "", "health visuals config names the state field to display")
	if field == "":
		return
	var visuals := _visuals()
	var full_width := float(visuals.get("full_width", -1.0))
	var label_prefix := str(visuals.get("label", ""))

	view.apply_state({"phase": "day", field: 100.0})
	assert_eq(_read(view, "get_displayed_health"), 100.0, "a full state makes the readout full")
	assert_eq(_read(view, "get_health_ratio"), 1.0, "a full state fills the bar")
	var fill = view.get_node_or_null("HealthFill")
	assert_not_null(fill, "the scene has a visible health fill")
	if fill != null:
		assert_eq(fill.size.x, full_width, "the fill spans the configured full width at full health")
	var label = view.get_node_or_null("HealthLabel")
	assert_not_null(label, "the scene has a visible health label")
	if label != null:
		assert_eq(label.text, "%s 100 / 100" % label_prefix, "label shows the value against the cap")

	view.apply_state({"phase": "night", field: 50.0})
	assert_eq(_read(view, "get_displayed_health"), 50.0, "the readout follows the new state immediately")
	assert_eq(_read(view, "get_health_ratio"), 0.5, "half the cap fills half the bar")
	if fill != null:
		assert_almost_eq(fill.size.x, full_width * 0.5, 0.001, "the fill scales with the configured width")
	if label != null:
		assert_eq(label.text, "%s 50 / 100" % label_prefix, "label repaints with the new value")

func test_bar_has_no_timer_and_tracks_the_core_tick_for_tick() -> void:
	var script = load(CORE_PATH)
	var config: Dictionary = _loader().load_config(SIM_CONFIG_PATH)
	var core = script.new(config)
	var state: Dictionary = script.create_initial_state(config)
	var field := _field()
	var view = _make_view()
	if view == null or not view.has_method("advance") or not view.has_method("get_displayed_health"):
		return
	var cap := _cap_from_config()

	for i in range(8):
		state = core.tick(state, 1.0)[0]
		view.advance(1.0)
		assert_eq(view.get_displayed_health(), float(state[field]), "tick %d: a fed state shows core health, never an invented countdown" % i)
		assert_almost_eq(view.get_health_ratio(), float(state[field]) / cap, 0.0001, "tick %d: the fill ratio is derived from the core value" % i)

func test_a_state_without_health_does_not_break_the_phase_view() -> void:
	var view = _make_view()
	if view == null or not view.has_method("apply_state"):
		return
	var field := _field()
	view.apply_state({"phase": "day", field: 75.0})
	# Ticket 06 hands phase-only states to this same view. That must keep working.
	view.apply_state({"phase": "night"})
	assert_eq(_read(view, "get_displayed_health"), 75.0, "a phase-only repaint leaves the health readout intact")
	assert_eq(view.get_displayed_phase(), "night", "the phase view still repaints from its own state field")
