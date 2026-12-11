extends SceneTree

# Headless observation seam for ticket 13. Reads the real shipped config,
# drives only the public save/load boundary and the core tick/action boundary,
# and prints externally observable values. No window, GPU, network or paid
# service. These are the exact lines verify_save_load.sh asserts against.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const CORE_PATH := "res://simulation/simulation_core.gd"
const SAVE_PATH := "res://simulation/save_load.gd"

var _dir: String = "/tmp"
var _counter: int = 0

func _path(name: String) -> String:
	_counter += 1
	return _dir.path_join("hs13_probe_%d_%d_%s.save" % [OS.get_process_id(), _counter, name])

func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()

func _count(events: Array, type: String) -> int:
	var total: int = 0
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			total += 1
	return total

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_dir = str(args[0])
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var script = load(CORE_PATH)
	var core = script.new(config)
	var savelib = load(SAVE_PATH)
	if savelib == null:
		print("SAVELOAD_FATAL:no save module")
		quit(0)
		return
	var saver = savelib.new(config)

	# AC1: a fully populated world round trips through the boundary.
	var world: Dictionary = {
		"elapsed": 42.0,
		"day_time": 12.0,
		"segment": 3,
		"phase": "night",
		"hunger": 33.5,
		"health": 77.0,
		"sanity": 12.25,
		"is_alive": true,
		"in_darkness": 1.0,
		"has_light": 0.0,
		"light_distance": -1.0,
		"near_light": 0.0,
		"shadow_creatures": 0.0,
		"has_revival_item": true,
		"inventory": {"wood": 3.0, "stone": 2.0},
		"structures": []
	}
	var path := _path("roundtrip")
	print("SAVELOAD_SAVE_OK:" + str(saver.save(world, path)).to_lower())
	var loaded: Variant = saver.load(path)
	if typeof(loaded) == TYPE_DICTIONARY:
		print("SAVELOAD_ROUNDTRIP_EQUAL:" + str(loaded == world).to_lower())
		print("SAVELOAD_ELAPSED:%.3f" % float(loaded["elapsed"]))
		print("SAVELOAD_SEGMENT_TYPE:" + ("int" if typeof(loaded["segment"]) == TYPE_INT else "float"))
		print("SAVELOAD_PHASE:" + str(loaded["phase"]))
		print("SAVELOAD_IS_ALIVE:" + str(loaded["is_alive"]).to_lower())
		print("SAVELOAD_WOOD:%.3f" % float(loaded["inventory"]["wood"]))
	else:
		print("SAVELOAD_ROUNDTRIP_EQUAL:false")
		print("SAVELOAD_ELAPSED:error")
		print("SAVELOAD_SEGMENT_TYPE:error")
		print("SAVELOAD_PHASE:error")
		print("SAVELOAD_IS_ALIVE:error")
		print("SAVELOAD_WOOD:error")

	# AC2: a world wiped by permadeath stays dead and inert after reload.
	var dying: Dictionary = script.create_initial_state(config)
	dying["hunger"] = 0.0
	dying["health"] = 1.0
	dying["elapsed"] = 42.0
	dying["has_revival_item"] = false
	var wiped: Dictionary = core.tick(dying, 4.0)[0]
	var dead_path := _path("dead")
	print("SAVELOAD_DEAD_SAVE_OK:" + str(saver.save(wiped, dead_path)).to_lower())
	var dead: Variant = saver.load(dead_path)
	if typeof(dead) == TYPE_DICTIONARY:
		print("SAVELOAD_DEAD_EQUAL:" + str(dead == wiped).to_lower())
		print("SAVELOAD_DEAD_ALIVE:" + str(dead["is_alive"]).to_lower())
		print("SAVELOAD_DEAD_HEALTH:%.3f" % float(dead["health"]))
		print("SAVELOAD_DEAD_ELAPSED:%.3f" % float(dead["elapsed"]))
		print("SAVELOAD_DEAD_PHASE:" + str(dead["phase"]))
		var again: Array = core.tick(dead, 4.0)
		print("SAVELOAD_DEAD_TICK_ALIVE:" + str(again[0]["is_alive"]).to_lower())
		print("SAVELOAD_DEAD_RESET_EVENTS:%d" % _count(again[1], "world_reset"))
		var acted: Dictionary = core.apply_action(dead, "eat")[0]
		print("SAVELOAD_DEAD_ACTION_HEALTH:%.3f" % float(acted["health"]))
	else:
		print("SAVELOAD_DEAD_EQUAL:false")
		print("SAVELOAD_DEAD_ALIVE:error")
		print("SAVELOAD_DEAD_HEALTH:error")
		print("SAVELOAD_DEAD_ELAPSED:error")
		print("SAVELOAD_DEAD_PHASE:error")
		print("SAVELOAD_DEAD_TICK_ALIVE:error")
		print("SAVELOAD_DEAD_RESET_EVENTS:-1")
		print("SAVELOAD_DEAD_ACTION_HEALTH:error")

	# AC3: bad saves are explicit errors, never a fresh living world.
	var missing := _path("missing")
	DirAccess.remove_absolute(missing)
	print("SAVELOAD_MISSING_NULL:" + str(saver.load(missing) == null).to_lower())

	var corrupt := _path("corrupt")
	_write(corrupt, "{\"version\":1,\"state\":")
	print("SAVELOAD_CORRUPT_NULL:" + str(saver.load(corrupt) == null).to_lower())

	var foreign := _path("foreign")
	_write(foreign, "{\"version\":1,\"state\":{\"t\":\"d\",\"v\":{}}}")
	print("SAVELOAD_FOREIGN_NULL:" + str(saver.load(foreign) == null).to_lower())

	var wrongtype := _path("wrongtype")
	_write(wrongtype, "{\"version\":1,\"state\":{\"t\":\"d\",\"v\":{\"health\":{\"t\":\"s\",\"v\":\"dead\"}}}}")
	print("SAVELOAD_WRONGTYPE_NULL:" + str(saver.load(wrongtype) == null).to_lower())

	var unwritable := _path("unwritable")
	DirAccess.make_dir_absolute(unwritable)
	print("SAVELOAD_UNWRITABLE_FALSE:" + str(not saver.save({"health": 100.0}, unwritable)).to_lower())
	DirAccess.remove_absolute(unwritable)

	quit(0)
