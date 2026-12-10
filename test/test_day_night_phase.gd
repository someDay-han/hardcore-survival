extends GutTest

# Ticket 05: day/night phase advancement through the pre-agreed seam
# tick(state, delta) -> [new_state, events]. No nodes, rendering or platform
# APIs: every assertion observes the public return value of tick().

const CORE_PATH := "res://simulation/simulation_core.gd"
const CONFIG_PATH := "res://config/simulation.json"
const LOADER_PATH := "res://simulation/simulation_config.gd"

func _shipped_config() -> Dictionary:
	var loader = load(LOADER_PATH)
	assert_not_null(loader, "config loader must exist")
	if loader == null:
		return {}
	return loader.load_config(CONFIG_PATH)

func _sequences(config: Dictionary) -> Array:
	var value: Variant = config.get("sequences", [])
	return value if value is Array else []

func test_shipped_config_defines_an_eight_minute_day_in_sixteen_thirty_second_segments() -> void:
	var config := _shipped_config()
	var sequences := _sequences(config)
	assert_eq(sequences.size(), 1, "shipped config defines exactly one time sequence")
	if sequences.is_empty():
		return
	var seq: Dictionary = sequences[0]
	assert_eq(int(seq.get("segments", -1)), 16, "one day is 16 segments")
	assert_eq(float(seq.get("seconds_per_segment", -1.0)), 30.0, "each segment lasts 30 seconds")
	assert_eq(float(seq.get("segments", -1)) * float(seq.get("seconds_per_segment", -1.0)), 480.0, "16 x 30s = 480s = 8 minutes")

func _make_core(config: Dictionary):
	var script = load(CORE_PATH)
	assert_not_null(script, "core script must exist at the seam")
	if script == null:
		return null
	return script.new(config)

func test_tick_advances_phase_in_configured_order_across_segment_boundaries() -> void:
	var config := _shipped_config()
	var core = _make_core(config)
	assert_not_null(core, "core builds from shipped config")
	if core == null:
		return
	var script = load(CORE_PATH)
	var state: Dictionary = script.create_initial_state(config)
	assert_eq(state["phase"], "day", "a new day starts in the first configured phase")

	# 16 ticks of 30s: day[0..7], dusk[8..11], night[12..15], then day again.
	var seen: Array = []
	for i in range(16):
		var result: Array = core.tick(state, 30.0)
		state = result[0]
		seen.append(state["phase"])

	assert_eq(seen, [
		"day", "day", "day", "day", "day", "day", "day",
		"dusk", "dusk", "dusk", "dusk",
		"night", "night", "night", "night",
		"day"
	], "phase order is day -> dusk -> night -> day across the 16 segments")
	assert_eq(float(state["segment"]), 0.0, "the segment index wraps after a full day")
	assert_eq(float(state["day_time"]), 0.0, "the wrapped clock wraps after a full day")

func _phase_events(events: Array) -> Array:
	var matches: Array = []
	for event in events:
		if event is Dictionary and event["type"] == "phase_changed":
			matches.append(event)
	return matches

func test_phase_change_event_fires_on_crossing_and_stays_quiet_inside_a_phase() -> void:
	var config := _shipped_config()
	var core = _make_core(config)
	assert_not_null(core, "core builds from shipped config")
	if core == null:
		return
	var script = load(CORE_PATH)
	var state: Dictionary = script.create_initial_state(config)

	var inside: Array = core.tick(state, 30.0)
	assert_eq(_phase_events(inside[1]).size(), 0, "no phase event while staying in the first segment")
	state = inside[0]

	var crossing: Array = core.tick(state, 210.0)
	var changes: Array = _phase_events(crossing[1])
	assert_eq(changes.size(), 1, "exactly one phase event when the boundary is crossed")
	if changes.is_empty():
		return
	var event: Dictionary = changes[0]
	assert_eq(event["type"], "phase_changed", "event type comes from the configured change_event")
	assert_eq(event["field"], "phase", "event names the watched field")
	assert_eq(event["previous"], "day", "event names the phase being left")
	assert_eq(event["current"], "dusk", "event names the phase being entered")
	assert_eq(float(event["index"]), 8.0, "event carries the segment where the change happened")

	state = crossing[0]
	var after: Array = core.tick(state, 30.0)
	assert_eq(_phase_events(after[1]).size(), 0, "no repeated phase event after the crossing")

func test_one_full_day_emits_one_event_per_boundary_in_order() -> void:
	var config := _shipped_config()
	var core = _make_core(config)
	assert_not_null(core, "core builds from shipped config")
	if core == null:
		return
	var script = load(CORE_PATH)
	var state: Dictionary = script.create_initial_state(config)
	var result: Array = core.tick(state, 480.0)
	var changes: Array = _phase_events(result[1])
	assert_eq(changes.size(), 3, "day -> dusk, dusk -> night and night -> day are three crossings")
	var pairs: Array = []
	for event in changes:
		pairs.append(str(event["previous"]) + "->" + str(event["current"]))
	assert_eq(pairs, ["day->dusk", "dusk->night", "night->day"], "crossings are reported in temporal order")

func test_changing_only_config_proportions_moves_the_phase_boundary() -> void:
	var config := _shipped_config()
	var core = _make_core(config)
	assert_not_null(core, "core builds from shipped config")
	if core == null:
		return
	var script = load(CORE_PATH)
	var shipped: Dictionary = core.tick(script.create_initial_state(config), 240.0)[0]
	assert_eq(shipped["phase"], "dusk", "shipped config puts dusk at segment 8 (240s)")

	# Same logic, different numbers: day 8 -> 10, dusk 4 -> 2 (still 16 total).
	var changed: Dictionary = config.duplicate(true)
	var steps: Array = changed["sequences"][0]["steps"]
	steps[0]["segments"] = 10
	steps[1]["segments"] = 2
	var changed_core = _make_core(changed)
	assert_not_null(changed_core, "core builds from changed config")
	if changed_core == null:
		return
	var early: Dictionary = changed_core.tick(script.create_initial_state(changed), 240.0)[0]
	var late: Dictionary = changed_core.tick(script.create_initial_state(changed), 300.0)[0]
	assert_eq(early["phase"], "day", "changed config keeps day at segment 8")
	assert_eq(late["phase"], "dusk", "changed config moves dusk to segment 10")

func test_tick_with_sequences_does_not_mutate_the_caller_state() -> void:
	var config := _shipped_config()
	var core = _make_core(config)
	assert_not_null(core, "core builds from shipped config")
	if core == null:
		return
	var script = load(CORE_PATH)
	var state: Dictionary = script.create_initial_state(config)
	var original: Dictionary = state.duplicate(true)
	var result: Array = core.tick(state, 240.0)
	assert_eq(result[0]["phase"], "dusk", "the returned state has advanced")
	assert_eq(state, original, "caller state is untouched even when a phase changes")
