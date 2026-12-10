extends SceneTree

# Headless observation seam for ticket 14. Reads the real shipped config,
# drives the single core apply_action()/tick() seam, and prints only externally
# observable values. No window, GPU, pixels or local timer. Values printed here
# are what verify_gathering.sh asserts against. The core alone owns inventory;
# this probe never writes to state directly, it only observes core results.

const LOADER_PATH := "res://simulation/simulation_config.gd"
const SIM_PATH := "res://config/simulation.json"
const CORE_PATH := "res://simulation/simulation_core.gd"

func _count(bucket: Dictionary, key: String) -> float:
	return float(bucket.get(key, 0.0))

func _init() -> void:
	var loader = load(LOADER_PATH)
	var config: Dictionary = loader.load_config(SIM_PATH)
	var script = load(CORE_PATH)
	var core = script.new(config)
	var add: Dictionary = config["actions"]["gather"]["add"]
	var field: String = str(add["field"])
	var key: String = str(add["key"])
	var amount: float = float(add["amount"])

	var initial: Dictionary = script.create_initial_state(config)
	var once: Dictionary = core.apply_action(initial, "gather")[0]
	var twice: Dictionary = core.apply_action(once, "gather")[0]
	var initial_bucket: Dictionary = initial[field]
	var once_bucket: Dictionary = once[field]
	var twice_bucket: Dictionary = twice[field]

	print("GATHER_FIELD:" + field)
	print("GATHER_KEY:" + key)
	print("GATHER_AMOUNT:%.5f" % amount)
	print("GATHER_INITIAL:%.3f" % _count(initial_bucket, key))
	print("GATHER_ONCE:%.3f" % _count(once_bucket, key))
	print("GATHER_TWICE:%.3f" % _count(twice_bucket, key))
	# With a different configured key, the old resource stays at zero.
	print("GATHER_OLD_KEY:%.3f" % _count(twice_bucket, "wood" if key != "wood" else "stone"))

	# The core maintains the same inventory through tick and never mutates the
	# caller's state: the value survives the whole lifecycle at one seam.
	var advanced: Dictionary = core.tick(twice, 5.0)[0]
	print("GATHER_AFTER_TICK:%.3f" % _count(advanced[field], key))
	print("GATHER_CALLER_UNCHANGED:%.3f" % _count(initial_bucket, key))
	quit(0)
