extends SceneTree

const LinuxDisplays = preload("res://displays/linux_displays.gd")


func _initialize() -> void:
	var panel := Vector2i(1920, 1080)
	var passed := (
		LinuxDisplays.picture_share(panel, {}) == Vector2.ONE
		and LinuxDisplays.picture_share(panel, {"monitor": null}) == Vector2.ONE
		and LinuxDisplays.picture_share(panel, {"monitor": [1280.0, 720.0]}).is_equal_approx(Vector2.ONE)
		and LinuxDisplays.picture_share(panel, {"monitor": [1080.0, 1920.0]}).is_equal_approx(Vector2(0.31640625, 1.0))
		and LinuxDisplays.picture_share(panel, {"monitor": [2560.0, 1080.0]}).is_equal_approx(Vector2(1.0, 0.75))
	)
	print("Pointer area of a monitor with borders: ", "passed" if passed else "failed")
	quit(0 if passed else 1)
