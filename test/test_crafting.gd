extends GutTest

# Ticket 15: config-driven crafting and building on the shared core.
# Every expected value below is an independent, known-good literal (the
# verified gather amount from ticket 14 and the recipe/structure defined by
# this ticket). Nothing is recomputed from the config under test, so a test
# can disagree with the implementation. No nodes, rendering, local clock or
# second authority: all actions and time run through the single simulation
# core boundary (apply_action / tick).

const CORE_PATH := "res://simulation/simulation_core.gd"
const CONFIG_PATH := "res://config/simulation.json"
const LOADER_PATH := "res://simulation/simulation_config.gd"

func _config() -> Dictionary:
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "config loader must exist")
	if loader == null:
		return {}
	return loader.load_config(CONFIG_PATH)

func _core_script():
	var script = load(CORE_PATH)
	assert_not_null(script, "simulation_core.gd must exist at the seam")
	return script

func _shipped_core():
	var script = _core_script()
	if script == null:
		return null
	return script.new(_config())

func _count(bucket: Dictionary, key: String) -> float:
	return float(bucket.get(key, 0.0))

func _events_of_type(events: Array, type: String) -> Array:
	var found: Array = []
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			found.append(event)
	return found

func test_craft_consumes_configured_material_and_creates_the_product() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var state: Dictionary = script.create_initial_state(_config())
	var gathered: Dictionary = core.apply_action(state, "gather")[0]
	assert_eq(_count(gathered["inventory"], "wood"), 2.0, "one gather yields two wood (ticket 14 baseline)")

	var result: Array = core.apply_action(gathered, "craft_board")
	var crafted: Dictionary = result[0]
	assert_eq(float(crafted["inventory"]["wood"]), 0.0, "craft consumes both configured wood")
	assert_eq(float(crafted["inventory"].get("board", 0.0)), 1.0, "craft produces one configured board")
	assert_eq(float(gathered["inventory"]["wood"]), 2.0, "craft does not mutate the caller's inventory")
	assert_eq(_events_of_type(result[1], "crafted").size(), 1, "craft emits its configured outcome event at the core boundary")

func test_build_consumes_crafted_item_and_adds_structure_to_world_state() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var state: Dictionary = script.create_initial_state(_config())
	var gathered: Dictionary = core.apply_action(state, "gather")[0]
	var crafted: Dictionary = core.apply_action(gathered, "craft_board")[0]
	assert_eq(float(crafted["inventory"]["board"]), 1.0, "board exists before building")

	var result: Array = core.apply_action(crafted, "build_campfire")
	var built: Dictionary = result[0]
	assert_eq(float(built["inventory"]["board"]), 0.0, "building consumes the crafted board")
	var structures: Array = built["structures"]
	assert_eq(structures.size(), 1, "exactly one structure is added to world state")
	if structures.size() == 1:
		var structure: Dictionary = structures[0]
		assert_eq(str(structure.get("type", "")), "campfire", "the structure type comes from config")
	assert_eq(float(crafted["inventory"]["board"]), 1.0, "build does not mutate the caller's inventory")
	assert_eq((crafted["structures"] as Array).size(), 0, "build does not mutate the caller's structure list")
	assert_eq(_events_of_type(result[1], "built").size(), 1, "build emits its configured outcome event")

func test_craft_and_build_are_atomic_when_materials_are_insufficient() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var state: Dictionary = script.create_initial_state(_config())

	# One wood is below the configured two-wood recipe; nothing may happen.
	state["inventory"] = {"wood": 1.0}
	var short_craft: Array = core.apply_action(state, "craft_board")
	var after_short: Dictionary = short_craft[0]
	assert_eq(float(after_short["inventory"]["wood"]), 1.0, "insufficient material is not consumed")
	assert_eq(float(after_short["inventory"].get("board", 0.0)), 0.0, "no free product from an unaffordable recipe")
	assert_eq(_events_of_type(short_craft[1], "crafted").size(), 0, "no craft event when the recipe cannot be afforded")

	# No board means no campfire; no free structure may appear.
	var no_board: Array = core.apply_action(state, "build_campfire")
	var after_no_board: Dictionary = no_board[0]
	assert_eq((after_no_board["structures"] as Array).size(), 0, "no structure without the crafted material")
	assert_eq(_events_of_type(no_board[1], "built").size(), 0, "no build event without the crafted material")

func test_full_gather_craft_build_loop_runs_on_one_core_authority() -> void:
	var script = _core_script()
	if script == null:
		return
	var config: Dictionary = _config()
	var core = script.new(config)
	if core == null:
		return
	var state: Dictionary = script.create_initial_state(config)

	# Every transformation goes through the same apply_action seam.
	state = core.apply_action(state, "gather")[0]
	state = core.apply_action(state, "craft_board")[0]
	state = core.apply_action(state, "build_campfire")[0]
	assert_eq(float(state["inventory"]["wood"]), 0.0, "the loop consumes all gathered wood")
	assert_eq(float(state["inventory"]["board"]), 0.0, "the loop consumes the crafted board")
	assert_eq((state["structures"] as Array).size(), 1, "the loop ends with one structure in world state")
	assert_eq(float(state["elapsed"]), 0.0, "actions advance no clock of their own")

	# Time advances only through the one tick() boundary, and state survives it.
	var advanced: Dictionary = core.tick(state, 5.0)[0]
	assert_eq(float(advanced["elapsed"]), 5.0, "only tick advances the single shared clock")
	assert_eq((advanced["structures"] as Array).size(), 1, "the structure persists through the same core's tick")
	assert_eq(float(advanced["inventory"]["wood"]), 0.0, "inventory is owned by the same core across tick")

	# A fresh core from the same config reproduces the result: no hidden
	# second value authority lives inside any core instance.
	var other_core = script.new(config)
	assert_not_null(other_core, "a second core builds from the same config")
	if other_core == null:
		return
	var replay: Dictionary = script.create_initial_state(config)
	replay = other_core.apply_action(replay, "gather")[0]
	replay = other_core.apply_action(replay, "craft_board")[0]
	replay = other_core.apply_action(replay, "build_campfire")[0]
	assert_eq((replay["structures"] as Array).size(), 1, "a fresh core reproduces the same structure without hidden state")
	assert_eq(float(replay["inventory"].get("board", 0.0)), 0.0, "a fresh core reproduces the same product consumption")

func test_config_only_edits_retarget_the_recipe_and_the_structure() -> void:
	var script = _core_script()
	if script == null:
		return
	var base: Dictionary = _config()

	# Change only the craft product key/amount; the same action must follow it.
	var tuned_craft: Dictionary = base.duplicate(true)
	var craft: Dictionary = tuned_craft["actions"]["craft_board"]
	var add: Dictionary = craft["add"]
	add["key"] = "plank"
	add["amount"] = 3.0
	var craft_core = script.new(tuned_craft)
	assert_not_null(craft_core, "core builds from tuned craft config")
	if craft_core == null:
		return
	var state: Dictionary = script.create_initial_state(tuned_craft)
	state["inventory"] = {"wood": 6.0}
	var crafted: Dictionary = craft_core.apply_action(state, "craft_board")[0]
	assert_eq(float(crafted["inventory"]["wood"]), 4.0, "the unchanged recipe still consumes two wood from six")
	assert_eq(float(crafted["inventory"]["plank"]), 3.0, "config-only product key/amount are honored")
	assert_eq(float(crafted["inventory"].get("board", 0.0)), 0.0, "no hardcoded product name survives a config edit")

	# Change only the structure type; the build action must follow it.
	var tuned_build: Dictionary = base.duplicate(true)
	var build: Dictionary = tuned_build["actions"]["build_campfire"]
	var append: Dictionary = build["append"]
	append["value"] = {"type": "stone_pit"}
	var build_core = script.new(tuned_build)
	assert_not_null(build_core, "core builds from tuned build config")
	if build_core == null:
		return
	var with_board: Dictionary = script.create_initial_state(tuned_build)
	with_board["inventory"] = {"board": 1.0}
	var built: Dictionary = build_core.apply_action(with_board, "build_campfire")[0]
	var structures: Array = built["structures"]
	assert_eq(structures.size(), 1, "the tuned build still adds exactly one structure")
	if structures.size() == 1:
		var structure: Dictionary = structures[0]
		assert_eq(str(structure.get("type", "")), "stone_pit", "the structure type comes from config, not code")

func test_built_structures_are_part_of_the_world_that_a_wipe_clears() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var state: Dictionary = script.create_initial_state(_config())
	state = core.apply_action(state, "gather")[0]
	state = core.apply_action(state, "craft_board")[0]
	state = core.apply_action(state, "build_campfire")[0]
	assert_eq((state["structures"] as Array).size(), 1, "a structure exists before the wipe")

	state["hunger"] = 0.0
	state["health"] = 1.0
	var wiped: Dictionary = core.tick(state, 4.0)[0]
	assert_eq((wiped["structures"] as Array).size(), 0, "permadeath clears built structures with the world")
	assert_eq(float((wiped["inventory"] as Dictionary).get("wood", 0.0)), 0.0, "permadeath clears the inventory too")
