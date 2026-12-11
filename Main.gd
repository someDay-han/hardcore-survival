extends Node2D

# Minimal player input: holding a light source at night is player-controlled.
# This script only supplies the two light inputs through the view's public
# seam; the core still owns every survival rule and its own clock.

const LIGHT_ACTION := "toggle_light"
const HELD_LIGHT_DISTANCE := 0.0
const NO_LIGHT_DISTANCE := -1.0

var _light_on := false
var _view = null

func _ready() -> void:
	print("MAIN_SCENE_READY")
	_view = get_node_or_null("DayNightView")

func _process(_delta: float) -> void:
	if Input.is_action_just_pressed(LIGHT_ACTION):
		toggle_light()

# Public seam so a headless probe can prove the input reaches the core state.
func toggle_light() -> void:
	_light_on = not _light_on
	if _view == null:
		_view = get_node_or_null("DayNightView")
	if _view == null or not _view.has_method("set_light_input"):
		return
	_view.set_light_input(_light_on, HELD_LIGHT_DISTANCE if _light_on else NO_LIGHT_DISTANCE)
