extends SceneTree

# External-behavior probe used by tools/verify_simulation_core.sh.
# Loads the real runtime config, drives tick() once and prints the result.

func _init() -> void:
	var loader = load("res://simulation/simulation_config.gd")
	var core_script = load("res://simulation/simulation_core.gd")
	var config: Dictionary = loader.load_config("res://config/simulation.json")
	var core = core_script.new(config)
	var result: Array = core.tick({"elapsed": 0.0}, 2.0)
	print("TICK_PROBE:%.3f" % result[0]["elapsed"])
	quit(0)
