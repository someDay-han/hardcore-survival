extends SceneTree

# Headless observation seam for the player light input. Instantiates the real
# Main scene, drives its public toggle seam and reads the view's numeric light
# state. No window, GPU, pixels or key press is needed to verify the wiring.
# Values printed here are what verify_sanity.sh asserts against.

const MAIN_PATH := "res://Main.tscn"
const LIGHT_ACTION := "toggle_light"

func _init() -> void:
	print("LIGHT_INPUT_ACTION:%d" % (1 if InputMap.has_action(LIGHT_ACTION) else 0))
	var main = load(MAIN_PATH).instantiate()
	get_root().add_child(main)
	main.set_process(false)
	var view = main.get_node_or_null("DayNightView")
	if view == null:
		print("LIGHT_INPUT_WIRING:0")
		quit(0)
		return
	view.set_process(false)
	view.initialize()
	print("LIGHT_INPUT_INITIAL:%d" % int(view.get_light_state()["has_light"]))
	main.toggle_light()
	print("LIGHT_INPUT_ON:%d" % int(view.get_light_state()["has_light"]))
	print("LIGHT_INPUT_ON_DISTANCE:%.3f" % float(view.get_light_state()["light_distance"]))
	main.toggle_light()
	print("LIGHT_INPUT_OFF:%d" % int(view.get_light_state()["has_light"]))
	quit(0)
