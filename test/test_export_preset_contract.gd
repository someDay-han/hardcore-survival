extends GutTest

# External contract from the spec: the only export target is an Android AAB.
# Expected values are independent literals from the spec, not derived from
# the file contents.
func test_android_preset_exports_aab() -> void:
	var cfg := ConfigFile.new()
	assert_eq(cfg.load("res://export_presets.cfg"), OK, "export preset file parses")
	assert_eq(cfg.get_value("preset.0", "name", ""), "Android", "preset name")
	assert_eq(cfg.get_value("preset.0", "platform", ""), "Android", "preset platform")
	assert_eq(cfg.get_value("preset.0.options", "gradle_build/export_format", -1), 1, "export format is AAB")
