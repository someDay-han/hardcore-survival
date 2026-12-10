extends SceneTree

# Verifies the Android export preset through Godot's own ConfigFile parser.
# Exits non-zero when the preset is missing, not Android, or not AAB.

func _init() -> void:
	var cfg := ConfigFile.new()
	var path := ProjectSettings.globalize_path("res://export_presets.cfg")
	var err := cfg.load(path)
	if err != OK:
		printerr("PRESET_CHECK:FAIL cannot load export_presets.cfg (error %d)" % err)
		quit(2)
		return

	var preset_name: String = cfg.get_value("preset.0", "name", "")
	var platform: String = cfg.get_value("preset.0", "platform", "")
	var export_format: int = cfg.get_value("preset.0.options", "gradle_build/export_format", -1)
	var use_gradle: bool = cfg.get_value("preset.0.options", "gradle_build/use_gradle_build", false)

	if preset_name == "Android" and platform == "Android" and export_format == 1 and use_gradle:
		print("PRESET_CHECK:OK name=%s platform=%s export_format=AAB gradle=true" % [preset_name, platform])
		quit(0)
	else:
		printerr("PRESET_CHECK:FAIL name=%s platform=%s export_format=%d gradle=%s" % [preset_name, platform, export_format, str(use_gradle)])
		quit(3)
