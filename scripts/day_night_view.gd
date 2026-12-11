extends Node2D

# Ticket 06: a playable VIEW of the simulation core. It owns no clock and no
# phase counter. Every frame it hands the engine delta to tick(), keeps the
# returned core state, and paints that state's phase field. All cadence lives
# in config/simulation.json; all colors and labels live in
# config/day_night_visuals.json. Nothing about time or phase is decided here.

const SIM_CONFIG_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/day_night_visuals.json"
const HUNGER_VISUALS_PATH := "res://config/hunger_visuals.json"
const HEALTH_VISUALS_PATH := "res://config/health_visuals.json"
const SANITY_VISUALS_PATH := "res://config/sanity_visuals.json"
const LOADER_PATH := "res://simulation/simulation_config.gd"
const CORE_PATH := "res://simulation/simulation_core.gd"

var _core = null
var _state: Dictionary = {}
var _phase_field: String = "phase"
var _phase_change_event: String = ""
var _visuals: Dictionary = {}
var _displayed_phase: String = ""
var _last_phase_change: Dictionary = {}
var _hunger_field: String = ""
var _hunger_cap: float = 0.0
var _hunger_full_width: float = 0.0
var _hunger_label_prefix: String = ""
var _displayed_hunger: float = 0.0
var _hunger_ratio: float = 0.0
var _health_field: String = ""
var _health_cap: float = 0.0
var _health_full_width: float = 0.0
var _health_label_prefix: String = ""
var _displayed_health: float = 0.0
var _health_ratio: float = 0.0
var _sanity_field: String = ""
var _sanity_cap: float = 0.0
var _sanity_full_width: float = 0.0
var _sanity_label_prefix: String = ""
var _displayed_sanity: float = 0.0
var _sanity_ratio: float = 0.0

func _ready() -> void:
	initialize()

# Explicit setup seam: the main scene calls this from _ready(), while a
# headless SceneTree driver can call it right after instantiating the scene.
func initialize() -> void:
	if _core != null:
		return
	var loader = load(LOADER_PATH)
	var sim_config: Dictionary = loader.load_config(SIM_CONFIG_PATH)
	_visuals = loader.load_config(VISUALS_PATH)

	var sequences: Array = sim_config.get("sequences", [])
	if sequences.is_empty():
		push_error("day/night view needs a phase sequence in the simulation config")
		return
	# The field name is the core's authority, so read it from the same config
	# the core uses instead of duplicating it here.
	_phase_field = str(sequences[0].get("value_field", "phase"))
	_phase_change_event = str(sequences[0].get("change_event", ""))
	_configure_hunger(sim_config)
	_configure_health(sim_config)
	_configure_sanity(sim_config)

	var core_script = load(CORE_PATH)
	_core = core_script.new(sim_config)
	_state = core_script.create_initial_state(sim_config)
	apply_state(_state)

func _process(delta: float) -> void:
	advance(delta)

# The only way this view advances is by asking the core to tick. There is no
# local timer, no modulo, and no counter that could drift from the core.
func advance(delta: float) -> void:
	if _core == null:
		return
	var result: Array = _core.tick(_state, delta)
	_state = result[0]
	# Surface exactly what the core emitted on this tick; never synthesize one.
	_last_phase_change = {}
	for event in result[1]:
		if event is Dictionary and event.get("type", "") == _phase_change_event:
			_last_phase_change = event
	apply_state(_state)

# Paint from a core state. Used by advance() and by tests/probes that hand the
# view a state produced elsewhere; the phase always comes from the state.
func apply_state(state: Dictionary) -> void:
	if not state.has(_phase_field):
		push_error("day/night view received a state without the core phase field")
		return
	render_phase(str(state[_phase_field]))
	_render_hunger(state)
	_render_health(state)
	_render_sanity(state)

# The hunger bar is configured, not hardwired: the field name and its cap come
# from the same config the core uses, so a tuning change needs no view edit.
func _configure_hunger(sim_config: Dictionary) -> void:
	var loader = load(LOADER_PATH)
	var visuals: Dictionary = loader.load_config(HUNGER_VISUALS_PATH)
	_hunger_field = str(visuals.get("field", ""))
	_hunger_full_width = float(visuals.get("full_width", 0.0))
	_hunger_label_prefix = str(visuals.get("label", ""))
	if _hunger_field == "":
		push_error("hunger bar needs a state field in hunger_visuals.json")
		return
	for rule in sim_config.get("rates", []):
		if rule is Dictionary and str(rule.get("field", "")) == _hunger_field:
			_hunger_cap = float(rule["max"])
			break
	if _hunger_cap <= 0.0:
		push_error("hunger bar field has no positive cap in simulation.json")
		return
	var background: ColorRect = get_node("HungerBackground")
	var fill: ColorRect = get_node("HungerFill")
	var bg_rgba: Array = visuals["background_color"]
	var fill_rgba: Array = visuals["fill_color"]
	background.color = Color(float(bg_rgba[0]), float(bg_rgba[1]), float(bg_rgba[2]), float(bg_rgba[3]))
	fill.color = Color(float(fill_rgba[0]), float(fill_rgba[1]), float(fill_rgba[2]), float(fill_rgba[3]))

# Paint the hunger bar from a core state only. A state without the configured
# field is left alone (ticket 06 hands phase-only states to this same view).
func _render_hunger(state: Dictionary) -> void:
	if _hunger_field == "" or _hunger_cap <= 0.0 or not state.has(_hunger_field):
		return
	_displayed_hunger = float(state[_hunger_field])
	_hunger_ratio = clampf(_displayed_hunger / _hunger_cap, 0.0, 1.0)
	var fill: ColorRect = get_node("HungerFill")
	fill.size = Vector2(_hunger_full_width * _hunger_ratio, fill.size.y)
	get_node("HungerLabel").text = "%s %d / %d" % [_hunger_label_prefix, int(_displayed_hunger), int(_hunger_cap)]

# The health bar is configured the same way as the other bar: the field name
# comes from health_visuals.json and the cap from the simulation config the
# core uses. No damage rate or death rule lives in this view.
func _configure_health(sim_config: Dictionary) -> void:
	var loader = load(LOADER_PATH)
	var visuals: Dictionary = loader.load_config(HEALTH_VISUALS_PATH)
	_health_field = str(visuals.get("field", ""))
	_health_full_width = float(visuals.get("full_width", 0.0))
	_health_label_prefix = str(visuals.get("label", ""))
	if _health_field == "":
		push_error("health bar needs a state field in health_visuals.json")
		return
	for rule in sim_config.get("rates", []):
		if rule is Dictionary and str(rule.get("field", "")) == _health_field:
			_health_cap = float(rule["max"])
			break
	if _health_cap <= 0.0:
		push_error("health bar field has no positive cap in simulation.json")
		return
	var background: ColorRect = get_node("HealthBackground")
	var fill: ColorRect = get_node("HealthFill")
	var bg_rgba: Array = visuals["background_color"]
	var fill_rgba: Array = visuals["fill_color"]
	background.color = Color(float(bg_rgba[0]), float(bg_rgba[1]), float(bg_rgba[2]), float(bg_rgba[3]))
	fill.color = Color(float(fill_rgba[0]), float(fill_rgba[1]), float(fill_rgba[2]), float(fill_rgba[3]))

# Paint the health bar from a core state only. A state without the configured
# field is left alone, so phase-only states from earlier tickets still work.
func _render_health(state: Dictionary) -> void:
	if _health_field == "" or _health_cap <= 0.0 or not state.has(_health_field):
		return
	_displayed_health = float(state[_health_field])
	_health_ratio = clampf(_displayed_health / _health_cap, 0.0, 1.0)
	var fill: ColorRect = get_node("HealthFill")
	fill.size = Vector2(_health_full_width * _health_ratio, fill.size.y)
	get_node("HealthLabel").text = "%s %d / %d" % [_health_label_prefix, int(_displayed_health), int(_health_cap)]

# The sanity bar is configured like the other bars: the field name comes from
# sanity_visuals.json and the cap from the simulation config the core uses. No
# drain rate or gate lives in this view.
func _configure_sanity(sim_config: Dictionary) -> void:
	var loader = load(LOADER_PATH)
	var visuals: Dictionary = loader.load_config(SANITY_VISUALS_PATH)
	_sanity_field = str(visuals.get("field", ""))
	_sanity_full_width = float(visuals.get("full_width", 0.0))
	_sanity_label_prefix = str(visuals.get("label", ""))
	if _sanity_field == "":
		push_error("sanity bar needs a state field in sanity_visuals.json")
		return
	for rule in sim_config.get("rates", []):
		if rule is Dictionary and str(rule.get("field", "")) == _sanity_field:
			_sanity_cap = float(rule["max"])
			break
	if _sanity_cap <= 0.0:
		push_error("sanity bar field has no positive cap in simulation.json")
		return
	var background: ColorRect = get_node("SanityBackground")
	var fill: ColorRect = get_node("SanityFill")
	var bg_rgba: Array = visuals["background_color"]
	var fill_rgba: Array = visuals["fill_color"]
	background.color = Color(float(bg_rgba[0]), float(bg_rgba[1]), float(bg_rgba[2]), float(bg_rgba[3]))
	fill.color = Color(float(fill_rgba[0]), float(fill_rgba[1]), float(fill_rgba[2]), float(fill_rgba[3]))

# Paint the sanity bar from a core state only. A state without the configured
# field is left alone, so states from earlier tickets still work here.
func _render_sanity(state: Dictionary) -> void:
	if _sanity_field == "" or _sanity_cap <= 0.0 or not state.has(_sanity_field):
		return
	_displayed_sanity = float(state[_sanity_field])
	_sanity_ratio = clampf(_displayed_sanity / _sanity_cap, 0.0, 1.0)
	var fill: ColorRect = get_node("SanityFill")
	fill.size = Vector2(_sanity_full_width * _sanity_ratio, fill.size.y)
	get_node("SanityLabel").text = "%s %d / %d" % [_sanity_label_prefix, int(_displayed_sanity), int(_sanity_cap)]

# Light is an INPUT to the core state, not a rule decided here. Writing these
# fields into the state the core already owns adds no clock and no second
# value authority; the core's next tick reads them and applies its own rule.
func set_light_input(has_light: bool, light_distance: float) -> void:
	if _core == null:
		return
	# The core owns one numeric 0/1 representation for this input; never write
	# a bool into a state whose gates compare numerically.
	if _state.has("has_light"):
		_state["has_light"] = 1.0 if has_light else 0.0
	if _state.has("light_distance"):
		_state["light_distance"] = light_distance

# Read-only mirror of the numeric light input, so an input handler can be
# verified headlessly without reaching into the view's private state.
func get_light_state() -> Dictionary:
	return {
		"has_light": float(_state.get("has_light", 0.0)),
		"light_distance": float(_state.get("light_distance", -1.0))
	}

# Pure mapping from a phase label to node properties. Unknown phases are an
# error, never a silent fallback to some default color.
func render_phase(phase: String) -> void:
	var phases: Dictionary = _visuals.get("phases", {})
	if not phases.has(phase):
		push_error("no visual mapping configured for phase: %s" % phase)
		return
	var spec: Dictionary = phases[phase]
	var rgba: Array = spec["color"]
	var background: ColorRect = get_node("Background")
	var label: Label = get_node("PhaseLabel")
	background.color = Color(float(rgba[0]), float(rgba[1]), float(rgba[2]), float(rgba[3]))
	label.text = str(spec["label"])
	_displayed_phase = phase

# Read-only mirror of the last painted phase, derived only from core state.
func get_displayed_phase() -> String:
	return _displayed_phase

# The phase-change event from the core's most recent tick (empty if none).
func get_last_phase_change() -> Dictionary:
	return _last_phase_change.duplicate()

# Read-only hunger mirrors, derived only from the last core state painted.
func get_displayed_hunger() -> float:
	return _displayed_hunger

func get_hunger_ratio() -> float:
	return _hunger_ratio

func get_hunger_cap() -> float:
	return _hunger_cap

# Read-only health mirrors, derived only from the last core state painted.
func get_displayed_health() -> float:
	return _displayed_health

func get_health_ratio() -> float:
	return _health_ratio

func get_health_cap() -> float:
	return _health_cap

# Read-only sanity mirrors, derived only from the last core state painted.
func get_displayed_sanity() -> float:
	return _displayed_sanity

func get_sanity_ratio() -> float:
	return _sanity_ratio

func get_sanity_cap() -> float:
	return _sanity_cap
