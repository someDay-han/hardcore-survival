extends GutTest

# Ticket 09 view seam: the sanity bar is a VIEW of core state. It owns no
# clock, no sanity counter and no drain rule; every readout must equal whatever
# state the core produced. Light is supplied as an input field and the view
# never decides a rule from it. Observations are limited to public methods and
# node properties -- no pixels, no display, no GPU.
#
# Seam under test: DayNightView.apply_state/advance/set_light_input plus public
# readouts and node properties. What this catches: a local timer or a view that
# paints invented numbers. What it misses: the rule itself (test_sanity.gd).

const VIEW_PATH := "res://scenes/DayNightView.tscn"
const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_CONFIG_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/sanity_visuals.json"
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
			if rate is Dictionary and str(rate.get("field", "")) == "sanity":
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

func test_view_exposes_sanity_readouts_sourced_from_config() -> void:
	var view = _make_view()
	assert_not_null(view, "the playable scene must instantiate")
	if view == null:
		return
	assert_true(view.has_method("get_displayed_sanity"), "view exposes the sanity value it displays")
	assert_true(view.has_method("get_sanity_ratio"), "view exposes the bar fill ratio")
	assert_true(view.has_method("get_sanity_cap"), "view exposes the cap it normalizes against")
	assert_eq(_read(view, "get_sanity_cap"), _cap_from_config(), "the cap comes from config, not a literal")

func test_bar_reflects_the_state_it_is_handed() -> void:
	var view = _make_view()
	if view == null or not view.has_method("apply_state"):
		return
	var field := _field()
	assert_ne(field, "", "sanity visuals config names the state field to display")
	if field == "":
		return
	var visuals := _visuals()
	var full_width := float(visuals.get("full_width", -1.0))
	var label_prefix := str(visuals.get("label", ""))

	view.apply_state({"phase": "day", field: 100.0})
	assert_eq(_read(view, "get_displayed_sanity"), 100.0, "a full state makes the readout full")
	assert_eq(_read(view, "get_sanity_ratio"), 1.0, "a full state fills the bar")
	var fill = view.get_node_or_null("SanityFill")
	assert_not_null(fill, "the scene has a visible sanity fill")
	if fill != null:
		assert_eq(fill.size.x, full_width, "the fill spans the configured full width at full sanity")
	var label = view.get_node_or_null("SanityLabel")
	assert_not_null(label, "the scene has a visible sanity label")
	if label != null:
		assert_eq(label.text, "%s 100 / 100" % label_prefix, "label shows the value against the cap")

	view.apply_state({"phase": "night", field: 50.0})
	assert_eq(_read(view, "get_displayed_sanity"), 50.0, "the readout follows the new state immediately")
	assert_eq(_read(view, "get_sanity_ratio"), 0.5, "half the cap fills half the bar")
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
	if view == null or not view.has_method("advance") or not view.has_method("get_displayed_sanity"):
		return

	for i in range(8):
		state = core.tick(state, 60.0)[0]
		view.advance(60.0)
		assert_eq(view.get_displayed_sanity(), float(state[field]), "tick %d: the bar equals the core sanity, never a local countdown" % i)
		assert_almost_eq(view.get_sanity_ratio(), float(state[field]) / _cap_from_config(), 0.0001, "tick %d: the fill ratio is derived from the core state" % i)

func test_a_state_without_sanity_does_not_break_the_phase_view() -> void:
	var view = _make_view()
	if view == null or not view.has_method("apply_state"):
		return
	view.apply_state({"phase": "day"})
	assert_eq(view.get_displayed_phase(), "day", "phase still paints when no sanity field is supplied")

func test_light_is_an_input_the_view_feeds_to_the_core_without_deciding_a_rule() -> void:
	var script = load(CORE_PATH)
	var config: Dictionary = _loader().load_config(SIM_CONFIG_PATH)
	var field := _field()
	var unlit = _make_view()
	var lit = _make_view()
	if unlit == null or lit == null:
		return
	if not lit.has_method("set_light_input") or not lit.has_method("advance"):
		return
	lit.set_light_input(true, 2.0)
	unlit.advance(60.0)
	lit.advance(60.0)
	assert_eq(unlit.get_displayed_sanity(), 100.0, "no light input means no near-light drain")
	assert_almost_eq(lit.get_displayed_sanity(), 95.0, 0.0001, "the light input feeds the core, which applies the verified -5/min")
