extends GutTest

# Ticket 13: the save/load boundary is the only way world state crosses
# serialization. Tests assert external behavior only: round-trip equality,
# permadeath surviving serialization, and explicit errors for bad saves.
# Expected values are known-good literals from the spec, never recomputed
# from the module under test. No rendering, clock or network is involved.

const CORE_PATH := "res://simulation/simulation_core.gd"
const CONFIG_PATH := "res://config/simulation.json"
const LOADER_PATH := "res://simulation/simulation_config.gd"
const SAVE_PATH := "res://simulation/save_load.gd"

var _paths: Array = []

func _config() -> Dictionary:
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "config loader must exist")
	if loader == null:
		return {}
	return loader.load_config(CONFIG_PATH)

func _save_module():
	var script = load(SAVE_PATH)
	assert_not_null(script, "save/load module must exist at the isolated boundary")
	return script

func _shipped_save():
	var script = _save_module()
	if script == null:
		return null
	return script.new(_config())

func _core_script():
	var script = load(CORE_PATH)
	assert_not_null(script, "core script must exist")
	return script

func _tmp_path(name: String) -> String:
	var dir: String = OS.get_environment("TMPDIR")
	if dir.is_empty():
		dir = "/tmp"
	var path: String = dir.path_join("hs13_%d_%s.save" % [OS.get_process_id(), name])
	if not _paths.has(path):
		_paths.append(path)
	return path

func after_each() -> void:
	for path in _paths:
		DirAccess.remove_absolute(path)
	_paths.clear()

func _write_raw(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert_not_null(file, "the test must be able to write a raw fixture")
	if file != null:
		file.store_string(text)
		file.close()

func test_save_then_load_round_trips_the_world_state_exactly() -> void:
	var saver = _shipped_save()
	if saver == null:
		return
	# A fully populated world with every config state field, including an
	# inventory (nested data) and a revival item. All values are literals.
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
	var path := _tmp_path("roundtrip")
	var saved: bool = saver.save(world, path)
	assert_true(saved, "save reports success for a valid world")
	if not saved:
		return
	var loaded: Variant = saver.load(path)
	assert_true(loaded is Dictionary, "load returns the saved world")
	if not (loaded is Dictionary):
		return
	assert_eq(loaded, world, "every field survives the serialization round trip")
	assert_eq(float(loaded["elapsed"]), 42.0, "elapsed is the saved literal")
	assert_eq(int(loaded["segment"]), 3, "segment is the saved literal")
	assert_eq(str(loaded["phase"]), "night", "phase is the saved literal")
	assert_eq(loaded["is_alive"], true, "the living flag is the saved literal")
	assert_eq(float(loaded["inventory"]["wood"]), 3.0, "nested inventory data survives")

func _count(events: Array, type: String) -> int:
	var total: int = 0
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == type:
			total += 1
	return total

func test_reloading_a_reset_world_keeps_it_dead_and_inert() -> void:
	var saver = _shipped_save()
	var script = _core_script()
	if saver == null or script == null:
		return
	var config := _config()
	var core = script.new(config)
	var dying: Dictionary = script.create_initial_state(config)
	dying["hunger"] = 0.0
	dying["health"] = 1.0
	dying["elapsed"] = 42.0
	dying["has_revival_item"] = false
	var wiped: Dictionary = core.tick(dying, 4.0)[0]
	assert_eq(wiped["is_alive"], false, "precondition: a death without a revival item wipes the world")
	assert_eq(float(wiped["health"]), 0.0, "precondition: health is cleared")

	var path := _tmp_path("dead")
	assert_true(saver.save(wiped, path), "the dead world can be saved")
	var loaded: Variant = saver.load(path)
	assert_true(loaded is Dictionary, "the dead world can be loaded")
	if not (loaded is Dictionary):
		return
	assert_eq(loaded, wiped, "reload reproduces the dead world exactly")
	assert_eq(loaded["is_alive"], false, "reloading never resurrects the player")
	assert_eq(float(loaded["health"]), 0.0, "reloading never restores health")
	assert_eq(float(loaded["elapsed"]), 0.0, "reloading never restores elapsed time")
	assert_eq(str(loaded["phase"]), "day", "reloading never restores a phase")

	var again: Array = core.tick(loaded, 4.0)
	assert_eq(again[0]["is_alive"], false, "the reloaded dead world stays inert on tick")
	assert_eq(float(again[0]["health"]), 0.0, "a tick cannot restore health to the reloaded world")
	assert_eq(_count(again[1], "world_reset"), 0, "the reset event never repeats after reload")
	var acted: Dictionary = core.apply_action(loaded, "eat")[0]
	assert_eq(acted["is_alive"], false, "an action cannot resurrect the reloaded world")
	assert_eq(float(acted["health"]), 0.0, "an action cannot restore health to the reloaded world")

	# A second save/load instance holds no hidden living world either.
	var other = _save_module().new(config)
	var reloaded_again: Variant = other.load(path)
	assert_true(reloaded_again is Dictionary, "a fresh boundary loads the same save")
	if reloaded_again is Dictionary:
		assert_eq(reloaded_again["is_alive"], false, "a fresh boundary cannot resurrect the world")
		assert_eq(float(reloaded_again["elapsed"]), 0.0, "no hidden time survives in another instance")

func test_missing_save_is_an_explicit_error_not_a_fresh_world() -> void:
	var saver = _shipped_save()
	if saver == null:
		return
	var path := _tmp_path("missing")
	DirAccess.remove_absolute(path)
	var result: Variant = saver.load(path)
	assert_null(result, "a missing save yields an explicit error, not a default world")

func test_corrupt_and_foreign_saves_are_explicit_errors() -> void:
	var saver = _shipped_save()
	if saver == null:
		return
	var cases: Dictionary = {
		"truncated": "{\"version\":1,\"state\":",
		"not_object": "[]",
		"empty_object": "{}",
		"wrong_version": "{\"version\":99,\"state\":{}}",
		"no_fields": "{\"version\":1,\"state\":{\"t\":\"d\",\"v\":{}}}",
		"wrong_type": "{\"version\":1,\"state\":{\"t\":\"d\",\"v\":{\"health\":{\"t\":\"s\",\"v\":\"dead\"}}}}"
	}
	for name in cases:
		var path := _tmp_path(str(name))
		_write_raw(path, str(cases[name]))
		var result: Variant = saver.load(path)
		assert_null(result, "%s save is rejected explicitly instead of silently falling back" % str(name))

func test_unwritable_save_path_is_reported_not_silently_ignored() -> void:
	var saver = _shipped_save()
	if saver == null:
		return
	var path := _tmp_path("unwritable")
	DirAccess.make_dir_absolute(path)
	var saved: bool = saver.save({"health": 100.0}, path)
	assert_false(saved, "a save that cannot be written reports failure")
	DirAccess.remove_absolute(path)
