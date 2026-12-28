extends "res://displays/display_panels.gd"

const PANEL_SIZE := Vector2i(960, 540)
const SpatialOutput = preload("res://displays/spatial_output.gd")
const HELPER := "res://linux_bridge/panel_host.py"

var menu := ColorRect.new()
var apps := OptionButton.new()
var status := Label.new()
var setup_notice := VBoxContainer.new()
var setup_status := Label.new()
var setup_hint := Label.new()
var launch: Button
var copy_setup: Button
var setup_command := ""
var dependency_problem := ""
var missing_dependencies := PackedStringArray()
var screens := ItemList.new()
var spatial_output := SpatialOutput.new()
var instance_dir := ""
var pid := -1
var request_id := 0
var frame_ids: Dictionary[int, int] = {}
var active: Array = []


func setup(view: SubViewport, selected: Callable, apply: Callable, restore: Callable) -> void:
	super.setup(view, selected, apply, restore)
	var overlay := CanvasLayer.new()
	overlay.layer = 3
	add_child(overlay)
	overlay.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.color = Color(0.02, 0.04, 0.08, 0.65)
	menu.hide()

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 480
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#192332")
	style.set_corner_radius_all(12)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 18)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 10)
	panel.add_child(contents)
	var title_row := HBoxContainer.new()
	contents.add_child(title_row)
	var title := Label.new()
	title.text = "Linux displays"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	add_button(title_row, "Done", menu.hide)

	contents.add_child(screens)
	screens.allow_reselect = true
	screens.item_activated.connect(func(_index: int) -> void: _present())
	var output := HBoxContainer.new()
	contents.add_child(output)
	add_button(output, "Present 3D scene", _present)
	add_button(output, "Stop output", spatial_output.stop)
	spatial_output.title = "RayLiminal Spatial Output"
	spatial_output.visible = false
	spatial_output.force_native = true
	spatial_output.controls.adapter = self
	add_child(spatial_output)
	var row := HBoxContainer.new()
	contents.add_child(row)
	apps.fit_to_longest_item = false
	apps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(apps)
	launch = add_button(row, "Open app", _launch)
	var controls := HBoxContainer.new()
	contents.add_child(controls)
	add_button(controls, "Stop panel", _stop)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.text = "Pick a panel, then select an installed app."
	contents.add_child(status)
	for label in [setup_status, setup_hint]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		setup_notice.add_child(label)
	var setup_actions := HBoxContainer.new()
	setup_notice.add_child(setup_actions)
	copy_setup = add_button(setup_actions, "Copy setup command", _copy_setup_command)
	add_button(setup_actions, "Check again", _check_dependencies)
	setup_notice.hide()
	contents.add_child(setup_notice)
	set_process(false)


func open_menu() -> void:
	screens.clear()
	for index in range(DisplayServer.get_screen_count()):
		var size := DisplayServer.screen_get_size(index)
		screens.add_item(tr("Display %d · %d × %d") % [index + 1, size.x, size.y])
	screens.custom_minimum_size.y = 8 + 28 * clampi(screens.item_count, 1, 4)
	if screens.item_count > 0:
		var control_screen := get_window().current_screen
		var suggested := (control_screen + 1) % screens.item_count
		if spatial_output.visible:
			suggested = spatial_output.current_screen
		screens.select(clampi(suggested, 0, screens.item_count - 1))
	_check_dependencies()
	menu.show()
	screens.grab_focus()


func _check_dependencies() -> bool:
	missing_dependencies.clear()
	dependency_problem = ""
	var source := FileAccess.get_file_as_string(HELPER)
	if source.is_empty():
		dependency_problem = "The Linux display worker is missing from this build."
	else:
		var report: Variant = _query_helper(source, "--check")
		if report is int and report in [127, -1]:
			missing_dependencies.append("Python 3.8+")
		elif report is Array:
			missing_dependencies = PackedStringArray(report)
		else:
			dependency_problem = "Could not check Linux app panel dependencies."
	if missing_dependencies.is_empty() and dependency_problem.is_empty():
		_refresh_apps(source)
	_update_setup_notice()
	return not launch.disabled


func _query_helper(source: String, option: String) -> Variant:
	var output: Array = []
	var encoded := Marshalls.raw_to_base64(source.to_utf8_buffer())
	var bootstrap := "import base64; exec(base64.b64decode('%s'))" % encoded
	var code := OS.execute("python3", PackedStringArray(["-c", bootstrap, option]), output, true)
	var report := JSON.new()
	if code in [0, 1] and not output.is_empty() and report.parse(str(output[0])) == OK:
		return report.data
	return code


func _refresh_apps(source: String) -> void:
	var previous: Variant = apps.get_selected_metadata() if apps.selected >= 0 else null
	apps.clear()
	var entries: Variant = _query_helper(source, "--apps")
	if entries is Array:
		for entry: Dictionary in entries:
			apps.add_item(entry["label"])
			apps.set_item_metadata(apps.item_count - 1, entry["id"])
			if entry["id"] == previous:
				apps.select(apps.item_count - 1)
	if apps.item_count == 0:
		apps.add_item("No launchable apps found")
		apps.set_item_disabled(0, true)


func _update_setup_notice() -> void:
	var missing := not missing_dependencies.is_empty()
	launch.disabled = missing or not dependency_problem.is_empty()
	apps.disabled = launch.disabled
	setup_notice.visible = launch.disabled
	status.visible = not launch.disabled
	setup_status.text = tr("App panel dependencies missing: %s") % ", ".join(missing_dependencies) if missing else tr(dependency_problem)

	setup_command = ""
	var script := OS.get_executable_path().get_base_dir().path_join("setup-linux.sh")
	if not FileAccess.file_exists(script):
		script = ProjectSettings.globalize_path("res://linux_bridge/setup-linux.sh")
	if missing and FileAccess.file_exists(script):
		setup_command = "bash '" + script.replace("'", "'\\''") + "'"
	copy_setup.visible = not setup_command.is_empty()
	setup_hint.visible = missing
	if copy_setup.visible:
		setup_hint.text = "Run the setup command in a terminal, then check again."
	else:
		setup_hint.text = "Install Python 3, Xvfb, Openbox, and the X11 and XTest runtime libraries, then check again."


func _copy_setup_command() -> void:
	DisplayServer.clipboard_set(setup_command)
	setup_hint.text = "Setup command copied. Paste it into a terminal, then check again."


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and launch != null:
		_update_setup_notice()


func _input(event: InputEvent) -> void:
	if menu.visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		menu.hide()
		get_viewport().set_input_as_handled()


func _present() -> void:
	var selection := screens.get_selected_items()
	if selection.is_empty():
		return
	var target := selection[0]
	if target < 0 or target >= DisplayServer.get_screen_count():
		return
	menu.hide()
	spatial_output.present(preview, target)


func _ensure_backend() -> bool:
	if pid > 0:
		return OS.is_process_running(pid)
	instance_dir = ProjectSettings.globalize_path("user://linux-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(instance_dir) != OK:
		status.text = "Could not create the Linux display workspace."
		return false
	var script := FileAccess.open(instance_dir.path_join("panel_host.py"), FileAccess.WRITE)
	if script == null:
		status.text = "Could not prepare the Linux display worker."
		return false
	var source := FileAccess.get_file_as_string(HELPER)
	if source.is_empty():
		status.text = "The Linux display worker is missing from this build."
		return false
	script.store_string(source)
	script.close()
	pid = OS.create_process("python3", PackedStringArray([instance_dir.path_join("panel_host.py"),
		instance_dir, str(OS.get_process_id())]))
	if pid <= 0:
		status.text = "Python 3 is required for Linux app panels."
		return false
	set_process(true)
	return true


func _command(action: String, index: int, values: Dictionary = {}) -> void:
	if not _ensure_backend():
		return
	request_id += 1
	var path := instance_dir.path_join("%012d.request" % request_id)
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		status.text = "Could not send the Linux display command."
		return
	values.merge({"action": action, "index": index})
	file.store_string(JSON.stringify(values))
	file.close()
	if DirAccess.rename_absolute(path + ".tmp", path) != OK:
		status.text = "Could not submit the Linux display command."


func app_entries() -> Array:
	var entries: Variant = _query_helper(FileAccess.get_file_as_string(HELPER), "--apps")
	return entries if entries is Array else []


func launch_app_panel(id: int, app: String) -> void:
	if id >= 0 and (pid > 0 or _check_dependencies()):
		_command("launch", id, {"app_id": app})


func stop_app_panel(id: int) -> void:
	if pid > 0 and id >= 0:
		_command("stop", id)


func output_pointer(hit: Vector3, button: int, pressed: bool) -> void:
	pointer_input(hit, button, pressed)


func _launch() -> void:
	if pid <= 0 and not _check_dependencies():
		return
	if apps.selected >= 0 and not apps.is_item_disabled(apps.selected):
		_command("launch", panel_index.call(), {"app_id": apps.get_selected_metadata()})


func _stop() -> void:
	if pid > 0:
		_command("stop", panel_index.call())



func send_gesture(start: Vector3, finish: Vector3, duration: int) -> void:
	var index := int(start.z)
	if index not in active:
		return
	var from := panel_pixel(start, PANEL_SIZE)
	var to := panel_pixel(finish, PANEL_SIZE)
	_command("gesture", index, {"start": [from.x, from.y], "end": [to.x, to.y], "duration": duration})


func pointer_input(hit: Vector3, button: int, pressed: bool) -> void:
	var index := int(hit.z)
	if index not in active or button < 0 or button > 5:
		return
	var pixel := panel_pixel(hit, PANEL_SIZE)
	var x11_button := button
	if button == MOUSE_BUTTON_RIGHT:
		x11_button = 3
	elif button == MOUSE_BUTTON_MIDDLE:
		x11_button = 2
	_command("pointer", index, {"xy": [pixel.x, pixel.y], "button": x11_button, "pressed": pressed})


func send_key(event: InputEventKey, from_output := false) -> bool:
	var index: int = panel_index.call()
	if (not from_output and (menu.visible or not touch_enabled())) or index not in active or event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return false
	var key: String = {
		KEY_BACKSPACE: "BackSpace", KEY_ENTER: "Return", KEY_TAB: "Tab", KEY_ESCAPE: "Escape",
		KEY_LEFT: "Left", KEY_RIGHT: "Right", KEY_UP: "Up", KEY_DOWN: "Down", KEY_DELETE: "Delete",
	}.get(event.keycode, "")
	if key.is_empty() and event.unicode >= 32 and event.unicode <= 126:
		key = "U%04X" % event.unicode
	if key.is_empty():
		return false
	_command("key", index, {"key": key})
	return true


func _process(_delta: float) -> void:
	var state: Variant
	var state_path := instance_dir.path_join("status.json")
	if FileAccess.file_exists(state_path):
		var content := FileAccess.get_file_as_string(state_path)
		if not content.is_empty():
			state = JSON.parse_string(content)
	if state is Dictionary:
		var next: Array = state.get("panels", []).map(func(id: Variant) -> int: return int(id))
		for index: int in active:
			if index not in next:
				restore_texture(index)
				frame_ids.erase(index)
		active = next
		var message := tr(str(state.get("message_template", state.get("message", ""))))
		var args: Array = state.get("message_args", [])
		if not args.is_empty():
			message = message % args
		if status.text != message:
			status.text = message
	for index: int in active:
		var file := FileAccess.open(instance_dir.path_join("panel-%d/frame.rgba" % index), FileAccess.READ)
		if file == null or file.get_length() != 4 + PANEL_SIZE.x * PANEL_SIZE.y * 4:
			continue
		var serial := file.get_32()
		if serial != frame_ids.get(index, 0):
			frame_ids[index] = serial
			upload_frame(index, file.get_buffer(PANEL_SIZE.x * PANEL_SIZE.y * 4), PANEL_SIZE)
	if pid > 0 and not OS.is_process_running(pid):
		if not state is Dictionary:
			status.text = "The Linux display worker stopped. Check that Python 3 is installed."
		for index: int in active:
			restore_texture(index)
		active.clear()
		pid = -1
		set_process(false)


func output_status() -> String:
	return status.text
