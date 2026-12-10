extends SceneTree

# Headless observation seam for ticket 12. Reads the real shipped config,
# drives only the core tick()/action boundary, and prints externally
# observable values. No window, GPU, save file or local timer. These are the
# exact lines verify_permadeath.sh asserts against.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const CORE_PATH := "res://simulation/simulation_core.gd"

func _count(events: Array, type: String) -> int:
	var total: int = 0
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			total += 1
	return total

func _dying_state(script, config: Dictionary, revival_item: bool) -> Dictionary:
	var state: Dictionary = script.create_initial_state(config)
	state["hunger"] = 0.0
	state["health"] = 1.0
	state["elapsed"] = 42.0
	state["has_revival_item"] = revival_item
	return state

func _init() -> void:
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var script = load(CORE_PATH)
	var core = script.new(config)

	# Default path: death with no revival item wipes the world.
	var dying: Dictionary = _dying_state(script, config, false)
	var first: Array = core.tick(dying, 4.0)
	var wiped: Dictionary = first[0]
	print("PERMADEATH_DEATH_EVENTS:%d" % _count(first[1], "death"))
	print("PERMADEATH_RESET_EVENTS:%d" % _count(first[1], "world_reset"))
	print("PERMADEATH_ALT_RESET_EVENTS:%d" % _count(first[1], "world_wiped"))
	for event in first[1]:
		if event is Dictionary and str(event.get("type", "")) == "world_reset":
			print("PERMADEATH_RESET_TRIGGER:" + str(event.get("triggered_by", "")))
	print("PERMADEATH_ALIVE:" + str(wiped["is_alive"]).to_lower())
	print("PERMADEATH_HEALTH:%.3f" % float(wiped["health"]))
	print("PERMADEATH_HUNGER:%.3f" % float(wiped["hunger"]))
	print("PERMADEATH_ELAPSED:%.3f" % float(wiped["elapsed"]))
	print("PERMADEATH_PHASE:" + str(wiped["phase"]))

	# Irreversible: no tick, no fresh core and no action restores it.
	var again: Array = core.tick(wiped, 4.0)
	print("PERMADEATH_REPEAT_RESET:%d" % _count(again[1], "world_reset"))
	print("PERMADEATH_REPEAT_ALIVE:" + str(again[0]["is_alive"]).to_lower())
	var other = script.new(config)
	var elsewhere: Dictionary = other.tick(wiped, 4.0)[0]
	print("PERMADEATH_FRESH_CORE_ALIVE:" + str(elsewhere["is_alive"]).to_lower())
	print("PERMADEATH_FRESH_CORE_ELAPSED:%.3f" % float(elsewhere["elapsed"]))
	var acted: Dictionary = core.apply_action(wiped, "eat")[0]
	print("PERMADEATH_ACTION_ALIVE:" + str(acted["is_alive"]).to_lower())
	print("PERMADEATH_ACTION_HEALTH:%.3f" % float(acted["health"]))

	# The only exception: a revival item keeps the world.
	var revived_result: Array = core.tick(_dying_state(script, config, true), 4.0)
	var revived: Dictionary = revived_result[0]
	print("PERMADEATH_REVIVAL_RESET_EVENTS:%d" % _count(revived_result[1], "world_reset"))
	print("PERMADEATH_REVIVAL_ALIVE:" + str(revived["is_alive"]).to_lower())
	print("PERMADEATH_REVIVAL_HEALTH:%.3f" % float(revived["health"]))
	print("PERMADEATH_REVIVAL_ITEM:" + str(revived["has_revival_item"]).to_lower())
	print("PERMADEATH_REVIVAL_ELAPSED:%.3f" % float(revived["elapsed"]))
	quit(0)
