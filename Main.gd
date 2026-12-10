extends Node2D

# Minimal heartbeat so headless verification can prove the main scene ran.
func _ready() -> void:
	print("MAIN_SCENE_READY")
