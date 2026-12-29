extends SceneTree

const Main = preload("res://ui/main.tscn")
const Workspace = preload("res://spatial/spatial_workspace.gd")


class Displays extends "res://displays/linux_displays.gd":
	var launched: Array = []

	func launch_app_panel(id: int, app: String) -> void:
		launched.append([id, app])

	func is_output_active() -> bool:
		return true

	func has_launch_failed(_id: int) -> bool:
		return false

	func remember_app(_app: String) -> void:
		launched.append("remembered")


var path := "user://screens-%d.cfg" % Time.get_ticks_usec()
var failures: Array[String] = []


func _initialize() -> void:
	run.call_deferred()


func check(name: String, passed: bool) -> void:
	if not passed:
		failures.append(name)


func run() -> void:
	var main := Main.instantiate()
	main.settings_path = path
	root.add_child(main)
	main.set_process(false)
	var original: Node = main.displays
	var displays := Displays.new()
	displays.managed_desktop = true
	displays.panel_ids = main.panel_ids
	displays.allow_tracking = Button.new()
	displays.add_child(displays.allow_tracking)
	main.displays = displays

	# Two quick clicks. The second screen waits until the first one shows a picture.
	main._launch_window(displays.SCREEN, "")
	main._launch_window(displays.SCREEN, "")
	main._restore_next_app()
	main._restore_next_app()
	var ids: Array[int] = main.panel_ids.duplicate()
	check("one at a time", displays.launched == [[ids[0], displays.SCREEN]])
	displays.captured[ids[0]] = null
	main._restore_next_app()
	check("then the next", displays.launched.size() == 2 and displays.launched[1] == [ids[1], displays.SCREEN])
	check("numbered", main._window_title(ids[0]) == "Screen 1" and main._window_title(ids[1]) == "Screen 2")
	main._delete_panel(0)
	main._launch_window(displays.SCREEN, "")
	check("a free number is used again", main._window_title(main.panel_ids[1]) == "Screen 1")
	main._launch_window(displays.DESKTOP_WINDOW, "Share desktop window")
	check("shares stay", main._window_title(main.panel_ids[2]) == "Share desktop window")
	while not main.panel_ids.is_empty():
		main._delete_panel(0)

	var saved := ConfigFile.new()
	saved.set_value("workspace", "panel_count", 3)
	saved.set_value("workspace", "shapes", PackedFloat32Array([16.0 / 9.0, 9.0 / 16.0, 16.0 / 9.0]))
	for index in 3:
		saved.set_value("panels", str(index), PackedFloat32Array(Workspace.DEFAULT_LAYOUT))
	saved.set_value("sources", "0", {"type": "app", "app": "firefox.desktop", "label": "Firefox"})
	saved.set_value("sources", "1", {"type": "app", "app": "kate.desktop", "label": "Kate", "portrait": true})
	saved.set_value("sources", "2", {"type": "app", "app": displays.DESKTOP_MONITOR, "label": "Share entire monitor"})
	saved.save(path)
	main._load_layout()
	check("old workspaces load as screens", main.window_sources == [
		{"type": "app", "app": displays.SCREEN, "label": "Screen 1"},
		{"type": "app", "app": displays.SCREEN, "label": "Screen 2", "portrait": true},
		{"type": "app", "app": displays.DESKTOP_MONITOR, "label": "Share entire monitor"},
	] and main.workspace.is_portrait(1))

	main.displays = original
	displays.free()
	main.save_timer.stop()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	main.queue_free()
	await process_frame
	print("Screens instead of app windows: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)
