extends SceneTree

const LinuxDisplays = preload("res://displays/linux_displays.gd")


func _initialize() -> void:
	var laptop := Rect2i(0, 0, 1920, 1080)
	var glasses := Rect2i(1920, 0, 1920, 1080)
	var passed := (
		# The scene is on the screen that also has the main window, so it is no candidate.
		not LinuxDisplays.is_output_lost(laptop, laptop, false)
		and not LinuxDisplays.is_output_lost(glasses, glasses, true)
		# The remaining screens moved.
		and not LinuxDisplays.is_output_lost(glasses, laptop, true)
		# The glasses were unplugged and the window landed on the laptop.
		and LinuxDisplays.is_output_lost(glasses, laptop, false)
		and LinuxDisplays.is_output_lost(glasses, Rect2i(0, 0, 2560, 1440), true)
	)
	print("Output stays after closing an app: ", "passed" if passed else "failed")
	quit(0 if passed else 1)
