extends "res://display_panels.gd"

const PANEL_SIZE := Vector2i(960, 540)
const SpatialOutput = preload("res://spatial_output.gd")
const HELPER := "res://linux_bridge/panel_host.py"

var menu := AcceptDialog.new()
var command := LineEdit.new()
var status := Label.new()
var touch := CheckButton.new()
var screens := OptionButton.new()
var spatial_output := SpatialOutput.new()
var instance_dir := ""
var pid := -1
var request_id := 0
var frame_ids := [0, 0, 0]
var active: Array = []


func setup(view: SubViewport, selected: Callable, apply: Callable, restore: Callable) -> void:
	super.setup(view, selected, apply, restore)
	menu.title = "Linux displays"
	menu.ok_button_text = "Done"
	menu.exclusive = true
	add_child(menu)
	var contents := VBoxContainer.new()
	contents.custom_minimum_size.x = 440
	contents.add_theme_constant_override("separation", 10)
	menu.add_child(contents)
	var output := HBoxContainer.new()
	contents.add_child(output)
	screens.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	output.add_child(screens)
	add_button(output, "Present 3D scene", _present)
	add_button(output, "Stop output", spatial_output.stop)
	spatial_output.title = "RayLiminal Spatial Output"
	spatial_output.visible = false
	spatial_output.force_native = true
	add_child(spatial_output)
	var row := HBoxContainer.new()
	contents.add_child(row)
	command.placeholder_text = "Linux app command, e.g. xterm"
	command.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(command)
	add_button(row, "Open app", _launch)
	var controls := HBoxContainer.new()
	contents.add_child(controls)
	touch.text = "App input mode"
	controls.add_child(touch)
	add_button(controls, "Stop panel", _stop)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.text = "Pick a panel, then enter an X11 app command."
	contents.add_child(status)
	set_process(false)


func open_menu() -> void:
	screens.clear()
	for index in range(DisplayServer.get_screen_count()):
		var size := DisplayServer.screen_get_size(index)
		screens.add_item("Display %d · %d × %d" % [index + 1, size.x, size.y], index)
	if screens.item_count > 0:
		var control_screen := get_window().current_screen
		var suggested := (control_screen + 1) % screens.item_count
		if spatial_output.visible:
			suggested = spatial_output.current_screen
		screens.select(clampi(suggested, 0, screens.item_count - 1))
	menu.popup_centered()


func _present() -> void:
	var target := screens.get_selected_id()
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


func _launch() -> void:
	if command.text.strip_edges().is_empty():
		status.text = "Enter a Linux app command."
		return
	_command("launch", panel_index.call(), {"command": command.text})


func _stop() -> void:
	if pid > 0:
		_command("stop", panel_index.call())


func touch_enabled() -> bool:
	return touch.button_pressed


func send_gesture(start: Vector3, finish: Vector3, duration: int) -> void:
	var index := int(start.z)
	if index not in active:
		return
	var from := panel_pixel(start, PANEL_SIZE)
	var to := panel_pixel(finish, PANEL_SIZE)
	_command("gesture", index, {"start": [from.x, from.y], "end": [to.x, to.y], "duration": duration})


func send_key(event: InputEventKey) -> bool:
	var index: int = panel_index.call()
	if not touch_enabled() or index not in active or event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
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
				frame_ids[index] = 0
		active = next
		var message := str(state.get("message", ""))
		if status.text != message:
			status.text = message
	for index: int in active:
		var file := FileAccess.open(instance_dir.path_join("panel-%d/frame.rgba" % index), FileAccess.READ)
		if file == null or file.get_length() != 4 + PANEL_SIZE.x * PANEL_SIZE.y * 4:
			continue
		var serial := file.get_32()
		if serial != frame_ids[index]:
			frame_ids[index] = serial
			upload_frame(index, file.get_buffer(PANEL_SIZE.x * PANEL_SIZE.y * 4), PANEL_SIZE)
	if pid > 0 and not OS.is_process_running(pid):
		if not state is Dictionary:
			status.text = "The Linux display worker stopped."
		for index: int in active:
			restore_texture(index)
		active.clear()
		pid = -1
		set_process(false)
