extends GutTest

# Ticket 14: gathering and core-owned inventory. Every expected value below is
# an independent, known-good literal (empty starting inventory, verified gather
# amounts from the ticket) so a test can disagree with the implementation. Only
# the pre-agreed seams are exercised: create_initial_state, apply_action and
# tick on the pure logic core. No nodes, rendering, clock or platform APIs.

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
	assert_not_null(script, "core script must exist at the seam")
	return script

func _shipped_core():
	var script = _core_script()
	if script == null:
		return null
	return script.new(_config())

func _initial():
	var script = _core_script()
	if script == null:
		return {}
	return script.create_initial_state(_config())

func test_a_new_game_starts_with_an_empty_inventory_owned_by_the_core() -> void:
	var state: Dictionary = _initial()
	assert_true(state.has("inventory"), "inventory belongs to the core state shape")
	if not state.has("inventory"):
		return
	assert_true(state["inventory"] is Dictionary, "inventory is a keyed collection in core state")
	assert_eq((state["inventory"] as Dictionary).size(), 0, "a new game has an empty inventory")

func test_gather_action_adds_the_configured_resource_to_inventory() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	assert_true(core.has_method("apply_action"), "the core exposes the config-driven action seam")
	if not core.has_method("apply_action"):
		return
	var state: Dictionary = script.create_initial_state(_config())
	var result: Array = core.apply_action(state, "gather")
	var gathered: Dictionary = result[0]
	var inventory: Dictionary = gathered["inventory"]
	assert_eq(float(inventory.get("wood", 0.0)), 2.0, "one gather adds the configured two wood")
	assert_eq((state["inventory"] as Dictionary).size(), 0, "the action never mutates the caller's inventory")

func test_repeated_gathers_accumulate_in_the_core_inventory() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var state: Dictionary = script.create_initial_state(_config())
	var once: Dictionary = core.apply_action(state, "gather")[0]
	var twice: Dictionary = core.apply_action(once, "gather")[0]
	assert_eq(float((twice["inventory"] as Dictionary).get("wood", 0.0)), 4.0, "a second gather adds another two wood")
	assert_eq(float((once["inventory"] as Dictionary).get("wood", 0.0)), 2.0, "the intermediate state is not mutated by the second gather")

func test_gather_respects_the_configured_inventory_bound() -> void:
	var script = _core_script()
	if script == null:
		return
	var capped_config: Dictionary = _config().duplicate(true)
	var gather: Dictionary = capped_config["actions"]["gather"]
	var add: Dictionary = gather["add"]
	add["max"] = 3.0
	var core = script.new(capped_config)
	var state: Dictionary = script.create_initial_state(capped_config)
	var once: Dictionary = core.apply_action(state, "gather")[0]
	var twice: Dictionary = core.apply_action(once, "gather")[0]
	assert_eq(float((once["inventory"] as Dictionary).get("wood", 0.0)), 2.0, "a first gather lands below the cap")
	assert_eq(float((twice["inventory"] as Dictionary).get("wood", 0.0)), 3.0, "a second gather clamps at the configured cap")

func test_changing_only_config_changes_which_resource_and_amount_gather_adds() -> void:
	var script = _core_script()
	if script == null:
		return
	var shipped: Dictionary = core_gather(script, _config())
	assert_eq(float(shipped.get("wood", 0.0)), 2.0, "shipped config yields two wood")

	var changed: Dictionary = _config().duplicate(true)
	var add: Dictionary = changed["actions"]["gather"]["add"]
	add["key"] = "stone"
	add["amount"] = 7.0
	var tuned: Dictionary = core_gather(script, changed)
	assert_eq(float(tuned.get("stone", 0.0)), 7.0, "config-only key/amount edits change the gathered resource and count")
	assert_eq(float(tuned.get("wood", 0.0)), 0.0, "no code default silently keeps gathering wood")

func core_gather(script, config: Dictionary) -> Dictionary:
	var core = script.new(config)
	var state: Dictionary = script.create_initial_state(config)
	return core.apply_action(state, "gather")[0]["inventory"]

func test_tick_preserves_gathered_inventory_through_the_core_lifecycle() -> void:
	var core = _shipped_core()
	var script = _core_script()
	if core == null or script == null:
		return
	var state: Dictionary = script.create_initial_state(_config())
	var gathered: Dictionary = core.apply_action(state, "gather")[0]
	var advanced: Dictionary = core.tick(gathered, 5.0)[0]
	assert_eq(float((advanced["inventory"] as Dictionary).get("wood", 0.0)), 2.0, "the core keeps inventory through a tick, not just inside an action")
	assert_eq(float((gathered["inventory"] as Dictionary).get("wood", 0.0)), 2.0, "tick does not mutate the caller's inventory")
