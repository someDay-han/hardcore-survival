extends GutTest

# The single pre-agreed seam: tick(state, delta) -> [new_state, events].
# Tests drive that boundary directly; no nodes, rendering or platform APIs.

const CORE_PATH := "res://simulation/simulation_core.gd"
const CONFIG_PATH := "res://config/simulation.json"
const LOADER_PATH := "res://simulation/simulation_config.gd"
const USER_CONFIG_PATH := "user://simulation_core_ticket04_test.json"

func _make_core(config: Dictionary):
	var script = load(CORE_PATH)
	assert_not_null(script, "simulation_core.gd must exist at the seam")
	if script == null:
		return null
	return script.new(config)

func _delete_user_config() -> void:
	var dir := DirAccess.open("user://")
	if dir != null:
		dir.remove(USER_CONFIG_PATH.get_file())

func test_tick_applies_configured_rate_and_leaves_input_untouched() -> void:
	var config := {
		"rates": [{"field": "elapsed", "per_second": 2.0}],
		"events": []
	}
	var core = _make_core(config)
	assert_not_null(core, "core must construct from a config dictionary")
	if core == null:
		return
	var state := {"elapsed": 0.0, "hunger": 50.0}

	var result: Array = core.tick(state, 3.0)
	var new_state: Dictionary = result[0]
	var events: Array = result[1]

	assert_eq(new_state["elapsed"], 6.0, "configured rate drives the field: 2/s * 3s")
	assert_eq(new_state["hunger"], 50.0, "no concrete survival rule is implemented in this ticket")
	assert_eq(state["elapsed"], 0.0, "tick does not mutate the caller's state")
	assert_eq(events.size(), 0, "no events configured means no events emitted")

func test_changing_a_value_in_config_changes_tick_behavior() -> void:
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "simulation_config.gd loader must exist")
	if loader == null:
		return
	var config: Dictionary = loader.load_config(CONFIG_PATH)
	assert_eq(config.get("version", -1.0), 1.0, "the shipped runtime config file is actually parsed")
	assert_false(config.get("rates", []).is_empty(), "config defines at least one rate")

	var state := {"elapsed": 0.0}
	var shipped_core = _make_core(config)
	assert_not_null(shipped_core, "core builds from loaded config")
	if shipped_core == null:
		return
	var shipped: float = shipped_core.tick(state, 2.0)[0]["elapsed"]

	# Replace one value in the loaded config; the logic is untouched.
	var changed: Dictionary = config.duplicate(true)
	var rates: Array = changed["rates"]
	var first_rate: Dictionary = rates[0]
	first_rate["per_second"] = 7.0
	var changed_core = _make_core(changed)
	assert_not_null(changed_core, "core builds from changed config")
	if changed_core == null:
		return
	var replaced: float = changed_core.tick(state, 2.0)[0]["elapsed"]

	assert_eq(shipped, 2.0, "shipped config drives elapsed at 1.0/s for 2s")
	assert_eq(replaced, 14.0, "changing the config value changes the observed output")

func test_loader_reads_values_from_a_file_instead_of_hardcoding_them() -> void:
	_delete_user_config()
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "simulation_config.gd loader must exist")
	if loader == null:
		return

	var file := FileAccess.open(USER_CONFIG_PATH, FileAccess.WRITE)
	assert_not_null(file, "test config file must be writable")
	if file == null:
		return
	file.store_string(JSON.stringify({
		"version": 99,
		"rates": [{"field": "elapsed", "per_second": 3.5}],
		"events": []
	}))
	file.close()

	var loaded: Dictionary = loader.load_config(USER_CONFIG_PATH)
	assert_eq(loaded.get("version", -1.0), 99.0, "loader returns the value from the file")
	var core = _make_core(loaded)
	assert_not_null(core, "core builds from a file-loaded config")
	if core == null:
		_delete_user_config()
		return
	var result: Array = core.tick({"elapsed": 0.0}, 4.0)
	assert_eq(result[0]["elapsed"], 14.0, "file-provided rate drives the tick output")
	_delete_user_config()

func test_threshold_event_fires_on_crossing_then_stays_quiet() -> void:
	var config := {
		"rates": [{"field": "elapsed", "per_second": 1.0}],
		"events": [{"name": "milestone", "field": "elapsed", "op": "above", "value": 1.0}]
	}
	var core = _make_core(config)
	assert_not_null(core, "core builds")
	if core == null:
		return

	var before: Array = core.tick({"elapsed": 0.0}, 0.5)
	assert_eq(before[1].size(), 0, "no event before threshold")

	var crossing: Array = core.tick({"elapsed": 0.9}, 0.5)
	assert_eq(crossing[0]["elapsed"], 1.4, "rate still advances")
	assert_eq(crossing[1].size(), 1, "exactly one event emitted on crossing")
	var event: Dictionary = crossing[1][0]
	assert_eq(event["type"], "milestone", "event carries the configured name")
	assert_eq(event["field"], "elapsed", "event carries the watched field")
	assert_eq(event["previous"], 0.9, "event carries the previous value")
	assert_eq(event["current"], 1.4, "event carries the new value")

	var after: Array = core.tick({"elapsed": 1.5}, 0.5)
	assert_eq(after[1].size(), 0, "no repeat event while already above threshold")

func test_rates_respect_configured_bounds() -> void:
	var config := {
		"rates": [
			{"field": "low", "per_second": -10.0, "min": 0.0, "max": 100.0},
			{"field": "high", "per_second": 10.0, "min": 0.0, "max": 100.0}
		],
		"events": []
	}
	var core = _make_core(config)
	assert_not_null(core, "core builds")
	if core == null:
		return
	var result: Array = core.tick({"low": 5.0, "high": 95.0}, 1.0)
	assert_eq(result[0]["low"], 0.0, "rate clamps at configured min")
	assert_eq(result[0]["high"], 100.0, "rate clamps at configured max")

func test_initial_state_shape_and_values_come_from_config() -> void:
	var script = load(CORE_PATH)
	assert_not_null(script, "core script must exist")
	if script == null:
		return
	assert_true(script.has_method("create_initial_state"), "core exposes a config-driven state factory")
	if not script.has_method("create_initial_state"):
		return
	var config: Dictionary = {
		"state_fields": ["elapsed", "hunger", "sanity", "is_alive"],
		"initial_state": {"elapsed": 0.0, "hunger": 7.0, "sanity": 9.0, "is_alive": true},
		"rates": [],
		"events": []
	}
	var state: Dictionary = script.create_initial_state(config)
	assert_eq(state.size(), 4, "every configured field exists in the state shape")
	assert_eq(state["hunger"], 7.0, "initial value comes from config")
	assert_eq(state["is_alive"], true, "non-numeric state fields are supported")
