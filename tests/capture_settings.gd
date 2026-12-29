extends SceneTree

const DisplayPanels = preload("res://displays/display_panels.gd")


func _initialize() -> void:
	var passed := (
		rate({}) == 60
		and rate({"rate": 0}) == 20
		and rate({"rate": 1}) == 60
		and rate({"rate": 2}) == 60
		and rate({"rate": 1, "fps": 30}) == 30
		and rate({"fps": 20}) == 20
		and rate({"fps": 120}) == 120
		and rate({"rate": 0, "fps": 120}) == 120
		and rate({"fps": 999}) == 60
		and rate({"rate": "broken"}) == 60
	)
	print("Capture rate default and saved choices: ", "passed" if passed else "failed")
	quit(0 if passed else 1)


func rate(values: Dictionary) -> int:
	var preferences := ConfigFile.new()
	for key: String in values:
		preferences.set_value("capture", key, values[key])
	return DisplayPanels.saved_rate(preferences)
