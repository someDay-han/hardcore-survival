extends SceneTree

# External-behavior probe used by tools/verify_day_night_phase.sh.
# Loads the real shipped config, drives tick() through one full cycle and
# prints only values observable at the public seam.

func _init() -> void:
	var loader = load("res://simulation/simulation_config.gd")
	var core_script = load("res://simulation/simulation_core.gd")
	var config: Dictionary = loader.load_config("res://config/simulation.json")
	var core = core_script.new(config)

	var sequence: Dictionary = config["sequences"][0]
	var segment_seconds: float = float(sequence["seconds_per_segment"])
	var segments: int = int(sequence["segments"])
	var event_name: String = str(sequence["change_event"])
	print("PHASE_DAY_SECONDS:%.3f" % (segment_seconds * float(segments)))

	var state: Dictionary = core_script.create_initial_state(config)
	var names: Array = []
	var crossings: Array = []
	for i in range(segments):
		var result: Array = core.tick(state, segment_seconds)
		state = result[0]
		names.append(str(state["phase"]))
		for event in result[1]:
			if event is Dictionary and event["type"] == event_name:
				crossings.append(str(event["previous"]) + "->" + str(event["current"]))
	print("PHASE_SEQUENCE:" + ",".join(names))
	print("PHASE_EVENT_COUNT:" + str(crossings.size()))
	print("PHASE_EVENT_ORDER:" + ",".join(crossings))
	quit(0)
