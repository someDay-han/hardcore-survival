extends SceneTree

# Headless observation seam for ticket 15. Reads the real shipped config and
# drives only the single SimulationCore apply_action()/tick() boundary. It
# prints externally observable values only; verify_crafting.sh asserts against
# them. No window, GPU, pixels, local timer or second value authority.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const CORE_PATH := "res://simulation/simulation_core.gd"

func _count(bucket: Dictionary, key: String) -> float:
	return float(bucket.get(key, 0.0))

func _structure_type(structures: Array) -> String:
	if structures.is_empty():
		return ""
	var first: Variant = structures[0]
	if first is Dictionary:
		return str(first.get("type", ""))
	return ""

func _events_of_type(events: Array, type: String) -> int:
	var found: int = 0
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			found += 1
	return found

func _init() -> void:
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var script = load(CORE_PATH)
	var core = script.new(config)

	var actions: Dictionary = config["actions"]
	var craft_need: Dictionary = (actions["craft_board"]["consume"] as Array)[0]
	var craft_add: Dictionary = actions["craft_board"]["add"]
	var build_need: Dictionary = (actions["build_campfire"]["consume"] as Array)[0]
	var build_append: Dictionary = actions["build_campfire"]["append"]
	var product_key: String = str(craft_add["key"])
	var craft_event: String = str(actions["craft_board"]["emit_event"])
	var build_event: String = str(actions["build_campfire"]["emit_event"])

	print("CRAFT_NEED_FIELD:" + str(craft_need["field"]))
	print("CRAFT_NEED_KEY:" + str(craft_need["key"]))
	print("CRAFT_NEED_AMOUNT:%.5f" % float(craft_need["amount"]))
	print("CRAFT_ADD_KEY:" + product_key)
	print("CRAFT_ADD_AMOUNT:%.5f" % float(craft_add["amount"]))
	print("CRAFT_EVENT:" + craft_event)
	print("BUILD_NEED_KEY:" + str(build_need["key"]))
	print("BUILD_NEED_AMOUNT:%.5f" % float(build_need["amount"]))
	print("BUILD_APPEND_FIELD:" + str(build_append["field"]))
	print("BUILD_STRUCT_CONFIGURED:" + str((build_append["value"] as Dictionary).get("type", "")))
	print("BUILD_EVENT:" + build_event)

	var initial: Dictionary = script.create_initial_state(config)
	var gathered: Dictionary = core.apply_action(initial, "gather")[0]
	var crafted_pair: Array = core.apply_action(gathered, "craft_board")
	var crafted: Dictionary = crafted_pair[0]
	var gathered_twice: Dictionary = core.apply_action(gathered, "gather")[0]
	var crafted_twice: Dictionary = core.apply_action(gathered_twice, "craft_board")[0]
	var built_pair: Array = core.apply_action(crafted, "build_campfire")
	var built: Dictionary = built_pair[0]
	var structures: Array = built["structures"]

	# Material consumption and product creation at the one action boundary.
	print("CRAFT_ONCE_WOOD:%.3f" % _count(crafted["inventory"], "wood"))
	print("CRAFT_ONCE_PRODUCT:%.3f" % _count(crafted["inventory"], product_key))
	print("CRAFT_BOARD_LEGACY:%.3f" % _count(crafted["inventory"], "board"))
	print("CRAFT_TWICE_WOOD:%.3f" % _count(crafted_twice["inventory"], "wood"))
	print("CRAFT_TWICE_PRODUCT:%.3f" % _count(crafted_twice["inventory"], product_key))
	print("CRAFT_EVENTS:%d" % _events_of_type(crafted_pair[1], craft_event))

	# The crafted item is consumed and a structure appears in world state.
	print("BUILD_BOARD:%.3f" % _count(built["inventory"], "board"))
	print("BUILD_STRUCTURES:%d" % structures.size())
	print("BUILD_STRUCT_TYPE:" + _structure_type(structures))
	print("BUILD_EVENTS:%d" % _events_of_type(built_pair[1], build_event))
	print("CALLER_WOOD:%.3f" % _count(gathered["inventory"], "wood"))
	print("CALLER_STRUCTURES:%d" % (crafted["structures"] as Array).size())

	# One core authority: actions add no clock, only tick advances it; state
	# survives the tick and a fresh core reproduces the loop without hidden
	# state or a second numeric authority.
	print("LOOP_ELAPSED_AFTER_ACTIONS:%.3f" % float(built["elapsed"]))
	var advanced: Dictionary = core.tick(built, 5.0)[0]
	print("LOOP_ELAPSED_AFTER_TICK:%.3f" % float(advanced["elapsed"]))
	print("LOOP_STRUCTURES_AFTER_TICK:%d" % (advanced["structures"] as Array).size())
	var fresh_core = script.new(config)
	var replay: Dictionary = script.create_initial_state(config)
	replay = fresh_core.apply_action(replay, "gather")[0]
	replay = fresh_core.apply_action(replay, "craft_board")[0]
	replay = fresh_core.apply_action(replay, "build_campfire")[0]
	print("LOOP_FRESH_STRUCTURES:%d" % (replay["structures"] as Array).size())

	# Insufficient materials grant nothing: no free product and no structure.
	var poor: Dictionary = script.create_initial_state(config)
	poor["inventory"] = {"wood": 1.0}
	var poor_pair: Array = core.apply_action(poor, "craft_board")
	var poor_craft: Dictionary = poor_pair[0]
	print("SHORT_WOOD:%.3f" % _count(poor_craft["inventory"], "wood"))
	print("SHORT_PRODUCT:%.3f" % _count(poor_craft["inventory"], product_key))
	print("SHORT_EVENTS:%d" % _events_of_type(poor_pair[1], craft_event))
	var no_board: Dictionary = script.create_initial_state(config)
	var poor_build: Dictionary = core.apply_action(no_board, "build_campfire")[0]
	print("SHORT_BUILD_STRUCTURES:%d" % (poor_build["structures"] as Array).size())

	# Structures belong to the world that permadeath clears.
	var doomed: Dictionary = built.duplicate(true)
	doomed["hunger"] = 0.0
	doomed["health"] = 1.0
	var wiped: Dictionary = core.tick(doomed, 4.0)[0]
	print("WIPE_STRUCTURES:%d" % (wiped["structures"] as Array).size())
	quit(0)
