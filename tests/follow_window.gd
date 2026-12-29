extends SceneTree

const Main = preload("res://ui/main.tscn")
const Workspace = preload("res://spatial/spatial_workspace.gd")
const LinuxDisplays = preload("res://displays/linux_displays.gd")
const STEP := 1.0 / 60.0

var path := "user://follow-window-%d.cfg" % Time.get_ticks_usec()
var failures: Array[String] = []


func _initialize() -> void:
	run.call_deferred()


func check(name: String, passed: bool) -> void:
	if not passed:
		failures.append(name)


func look(space: Workspace, yaw: float, pitch := 0.0) -> void:
	space.set_head_pose(Quaternion(Vector3.UP, deg_to_rad(-yaw)) * Quaternion(Vector3.RIGHT, deg_to_rad(pitch)))


## Direction of a window relative to where the head points, in degrees.
func seen(space: Workspace, index: int) -> Vector2:
	var local: Vector3 = space.camera.global_transform.affine_inverse() * space.panels[index].global_position
	return Vector2(rad_to_deg(atan2(local.x, -local.z)), rad_to_deg(asin(local.normalized().y)))


## Run for some time and return the largest turn within one frame.
func settle(space: Workspace, seconds := 3.0) -> float:
	var largest := 0.0
	for frame in range(roundi(seconds / STEP)):
		largest = maxf(largest, tick(space))
	return largest


func tick(space: Workspace) -> float:
	var before: Array = space.panels.map(func(panel: Node3D) -> Vector3: return panel.global_position.normalized())
	space.update_follow(space.camera.global_basis, STEP)
	var largest := 0.0
	for index in before.size():
		largest = maxf(largest, rad_to_deg((before[index] as Vector3).angle_to(space.panels[index].global_position.normalized())))
	return largest


func run() -> void:
	check_motion()
	await check_app()
	print("Window that follows the head: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)


func check_motion() -> void:
	var space := Workspace.new()
	root.add_child(space)
	for index in 3:
		space.add_panel()
	var home := space.panels[0].transform
	var neighbour := space.panels[1].transform
	space.follow(0)
	check("no jump when switched on", space.panels[0].transform.is_equal_approx(home) and settle(space) < 0.01)
	check("same size in view, in front", is_equal_approx(space.panels[0].scale.x / space.panels[0].position.length(),
		space.panels[1].scale.x / space.panels[1].position.length())
		and space.panels[0].position.length() < 0.8 * space.panels[1].position.length())

	var resting := space.panels[0].transform
	for frame in 120:
		look(space, 3.0 * sin(frame * 0.4), 2.0 * sin(frame * 0.7))
		tick(space)
	check("small movements leave it still", space.panels[0].transform.is_equal_approx(resting))

	look(space, 70.0, 12.0)
	var start := tick(space)
	check("glides after a large turn", start < 2.0 and settle(space) < 8.0 and seen(space, 0).length() < 1.5)
	check("others stay", space.panels[1].transform.is_equal_approx(neighbour))
	look(space, 175.0)
	settle(space)
	look(space, -175.0)
	check("takes the short way behind the user", settle(space) < 3.0)

	var before := seen(space, 0)
	space.recenter()
	space.update_follow(space.camera.global_basis, STEP)
	check("recenter keeps it in view", seen(space, 0).distance_to(before) < 0.01)

	before = seen(space, 0)
	space.set_spacing(60.0)
	check("spacing does not move it", seen(space, 0).distance_to(before) < 0.01)
	space.set_layout(0, PackedFloat32Array([30.0, 5.0, 2.05, 0.4, 0.0, 0.0, 0.0]))
	check("a new place does not move it", seen(space, 0).distance_to(before) < 0.01)
	space.move_follow(Vector2(10.0, -5.0))
	check("dragging moves it in view", seen(space, 0).distance_to(before + Vector2(10.0, -5.0)) < 0.5)
	var spot := seen(space, 0)
	look(space, 40.0)
	settle(space)
	check("it keeps the chosen spot", seen(space, 0).distance_to(spot) < 1.0)
	space.move_follow(Vector2(90.0, 90.0))
	check("it cannot leave the view", seen(space, 0).x < 23.5 and seen(space, 0).y < 13.8)

	space.follow(1)
	check("another window takes over smoothly", tick(space) < 2.0 and space.followed() == 1)
	settle(space)
	check("the first one is back in its place", space.glides.size() == 1 and is_equal_approx(space.panels[0].position.length(), 2.05))
	space.follow(-1)
	check("no jump when switched off", tick(space) < 2.0)
	settle(space)
	check("nothing left over", space.glides.is_empty())
	space.follow(2)
	space.remove_panel(2)
	space.update_follow(space.camera.global_basis, STEP)
	check("closing ends it", space.followed() == -1 and space.glides.is_empty())
	space.free()


func check_app() -> void:
	var saved := ConfigFile.new()
	saved.set_value("workspace", "panel_count", 3)
	saved.set_value("workspace", "follow", 2)
	saved.set_value("workspace", "follow_anchor", Vector2(1.0, 0.5))
	for index in 3:
		saved.set_value("panels", str(index), PackedFloat32Array(Workspace.DEFAULT_LAYOUT))
		saved.set_value("sources", str(index), {"type": "app", "app": "app-%d" % index, "label": "App"})
	saved.set_value("sources", "1", {"type": "image", "path": "user://missing.png", "label": "Gone"})
	saved.save(path)
	var main := Main.instantiate()
	main.settings_path = path
	root.add_child(main)
	main.set_process(false)
	var space: Workspace = main.workspace
	check("restored with a workspace", space.followed() == 1 and space.follow_anchor == Vector2(1.0, 0.5))
	settle(space)

	main._toggle_zoom(1)
	check("maximizes in view", settle(space) < 2.0 and seen(space, 1).length() < 3.0 and not space.panels[0].visible)
	main._workspace_action("select", 0)
	check("next window", settle(space) < 2.0 and space.panels[0].visible and space.followed() == 1)

	main._save_layout()
	saved.load(path)
	check("saved", saved.get_value("workspace", "follow") == 1
		and saved.get_value("panels", "1") == PackedFloat32Array(Workspace.DEFAULT_LAYOUT))

	var toolbar := preload("res://displays/glasses_controls.gd").new()
	toolbar.adapter = main.displays
	toolbar.camera = space.camera
	main.scene.add_child(toolbar)
	await process_frame
	await process_frame
	var button: Rect2 = toolbar.title_bars.filter(func(bar: Dictionary) -> bool: return bar["index"] == 1)[0]["follow"]
	var bar_top := button.position.y
	check("title bar and toolbar are free", bar_top >= 0.0 and toolbar.buttons[0].position.y > button.end.y
		and toolbar.title_bars[0]["resize"].position.y < toolbar.buttons[0].position.y)
	check("nearest title bar is hit first", toolbar.title_bars[0]["index"] == 1)
	var targets := LinuxDisplays.title_targets(toolbar.title_bars, toolbar.size)
	check("desktop pointer stays on title bars", targets.size() == 2 * toolbar.title_bars.size()
		and targets[0]["output"] == "" and targets[0]["corners"][0][0] < targets[0]["corners"][1][0])
	toolbar.set_cursor(button.get_center())
	toolbar.click(MOUSE_BUTTON_LEFT, true)
	check("title bar switches it off", space.followed() == -1)
	settle(space)
	main.selected = 0
	toolbar.fire_action(6)
	check("offered in window tools", toolbar.entries[0]["id"] == "follow")
	main._workspace_action("follow", 0)
	check("switched on", space.followed() == 0)
	main._reset_layout()
	settle(space)
	check("reset ends it", space.followed() == -1 and space.glides.is_empty())
	main.save_timer.stop()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
