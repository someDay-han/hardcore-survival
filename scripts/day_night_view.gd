extends Node2D

# Ticket 06: a playable VIEW of the simulation core. It owns no clock and no
# phase counter. Every frame it hands the engine delta to tick(), keeps the
# returned core state, and paints that state's phase field. All cadence lives
# in config/simulation.json; all colors and labels live in
# config/day_night_visuals.json. Nothing about time or phase is decided here.

const SIM_CONFIG_PATH := "res://config/simulation.json"
const VISUALS_PATH := "res://config/day_night_visuals.json"
const LOADER_PATH := "res://simulation/simulation_config.gd"
const CORE_PATH := "res://simulation/simulation_core.gd"

var _core = null
var _state: Dictionary = {}
var _phase_field: String = "phase"
var _phase_change_event: String = ""
var _visuals: Dictionary = {}
var _displayed_phase: String = ""
var _last_phase_change: Dictionary = {}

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
