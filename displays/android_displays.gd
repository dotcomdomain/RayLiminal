extends "res://displays/display_panels.gd"

const HUD = preload("res://displays/glasses_controls.gd")
const Trackpad = preload("res://displays/phone_trackpad.gd")

var output_controls := HUD.new()
var trackpad_button := Button.new()
var trackpad_dialog := AcceptDialog.new()
var pad := Trackpad.new()
var output_was_active := false
const PANEL_SIZE := Vector2i(640, 360)

var java: Variant
var menu := AcceptDialog.new()
var displays := OptionButton.new()
var apps := OptionButton.new()
var status := Label.new()
var text_entry := LineEdit.new()


func setup(view: SubViewport, selected: Callable, apply: Callable, restore: Callable) -> void:
	super.setup(view, selected, apply, restore)
	if Engine.has_singleton("AndroidRuntime"):
		var runtime: Variant = Engine.get_singleton("AndroidRuntime")
		var bridge_class := JavaClassWrapper.wrap("io.github.rikkachunibyo.rayliminal.DisplayBridge")
		if bridge_class:
			java = bridge_class.DisplayBridge(runtime.getActivity())
	menu.title = "Android displays"
	menu.ok_button_text = "Done"
	menu.exclusive = true
	add_child(menu)
	var contents := VBoxContainer.new()
	contents.custom_minimum_size.x = 440
	contents.add_theme_constant_override("separation", 10)
	menu.add_child(contents)
	var external := HBoxContainer.new()
	contents.add_child(external)
	displays.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	external.add_child(displays)
	_button(external, "Refresh", _refresh)
	_button(contents, "Present on selected display", _present)
	_button(contents, "Stop external output", func() -> void: java.stopOutput())
	var virtual := HBoxContainer.new()
	contents.add_child(virtual)
	_button(virtual, "Start test panel", func() -> void: java.startPanel(panel_index.call()))
	_button(virtual, "Stop panel", _stop_panel)
	var launch := HBoxContainer.new()
	contents.add_child(launch)
	apps.fit_to_longest_item = false
	apps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	launch.add_child(apps)
	_button(launch, "Open app", _launch_app)
	var controls := HBoxContainer.new()
	contents.add_child(controls)
	_button(controls, "Connect Shizuku", func() -> void: java.connectShizuku())
	input_toggle.disabled = java == null
	_button(controls, "App Back", func() -> void: java.panelKey(panel_index.call(), 4))
	_button(controls, "Enter", func() -> void: java.panelKey(panel_index.call(), 66))
	var typing := HBoxContainer.new()
	contents.add_child(typing)
	text_entry.placeholder_text = "Text for the focused app field"
	text_entry.max_length = 160
	text_entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	typing.add_child(text_entry)
	_button(typing, "Send text", _send_text)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(status)
	if java == null:
		displays.add_item("Native Android bridge unavailable", -1)
		status.text = "This build does not include the Android display bridge."
	output_controls.adapter = self
	output_controls.camera = preview.get_camera_3d()
	preview.add_child(output_controls)
	output_controls.hide()
	_setup_trackpad()
	set_process(java != null)


func _setup_trackpad() -> void:
	trackpad_button.text = "Trackpad"
	trackpad_button.hide()
	trackpad_button.pressed.connect(func() -> void: trackpad_dialog.popup_centered())
	trackpad_dialog.title = "Trackpad"
	trackpad_dialog.ok_button_text = "Done"
	trackpad_dialog.visibility_changed.connect(func() -> void:
		if not trackpad_dialog.visible:
			pad.clear()
	)
	add_child(trackpad_dialog)
	var stack := VBoxContainer.new()
	stack.custom_minimum_size.x = 420
	trackpad_dialog.add_child(stack)
	pad.controls = output_controls
	pad.custom_minimum_size.y = 200
	stack.add_child(pad)
	var caption := Label.new()
	caption.text = "Swipe to move · Tap to click"
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(caption)
	var tools := HFlowContainer.new()
	stack.add_child(tools)
	_button(tools, "App", func() -> void: output_controls.fire_action(0))
	_button(tools, "Layout", func() -> void: output_controls.fire_action(1))
	_button(tools, "Drag", func() -> void: pad._toggle_drag(MOUSE_BUTTON_LEFT))
	_button(tools, "Rotate", func() -> void:
		if output_controls.arranging:
			pad._toggle_drag(MOUSE_BUTTON_RIGHT)
	)
	_button(tools, "Recenter", func() -> void: output_controls.fire_action(6))
	_button(tools, "App Back", func() -> void: java.panelKey(panel_index.call(), 4))
	var keyboard := HBoxContainer.new()
	stack.add_child(keyboard)
	var typing := LineEdit.new()
	typing.placeholder_text = "Text for the focused app field"
	typing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	typing.max_length = 160
	keyboard.add_child(typing)
	_button(keyboard, "Send text", func() -> void:
		if not typing.text.is_empty():
			java.panelText(panel_index.call(), typing.text)
			typing.clear()
	)


func app_entries() -> Array:
	var entries: Array = []
	if java != null:
		if not java.isShizukuConnected():
			java.connectShizuku()
		for entry: String in java.installedApps():
			var parts := entry.split(":", true, 1)
			if parts.size() == 2:
				entries.append({"id": parts[0], "label": parts[1]})
	return entries


func launch_app_panel(id: int, app: String) -> void:
	if java != null and id >= 0:
		java.launchApp(id, app)


func stop_app_panel(id: int) -> void:
	if java != null and id >= 0:
		java.stopPanel(id)
		restore_texture(id)


func is_live_panel(id: int) -> bool:
	return java != null and java.isAppPanel(id)


func finish_output_gesture(start: Vector3, finish: Vector3, button: int, duration: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		send_gesture(start, finish, duration)


func scroll_output(hit: Vector3, steps: int) -> void:
	var start := Vector3(hit.x, 0.5, hit.z)
	var finish := Vector3(hit.x, clampf(0.5 + steps * 0.12, 0.1, 0.9), hit.z)
	send_gesture(start, finish, 180)


func _button(parent: Control, label: String, callback: Callable) -> void:
	add_button(parent, label, callback, java != null)

func open_menu() -> void:
	if java != null:
		_refresh()
		apps.clear()
		for entry: String in java.installedApps():
			var parts := entry.split(":", true, 1)
			apps.add_item(parts[1])
			apps.set_item_metadata(apps.item_count - 1, parts[0])
		if apps.item_count == 0:
			apps.add_item("No launchable apps found")
			apps.set_item_disabled(0, true)
	menu.popup_centered()


func _refresh() -> void:
	displays.clear()
	var available: Variant = java.externalDisplays()
	for item: String in available:
		var parts := item.split(":", true, 1)
		if parts.size() == 2:
			displays.add_item(parts[1], int(parts[0]))
	if displays.item_count == 0:
		displays.add_item("No separate display exposed by Android", -1)


func _present() -> void:
	var id := displays.get_selected_id()
	if id >= 0:
		java.startOutput(id)
	else:
		_refresh()


func _stop_panel() -> void:
	var index: int = panel_index.call()
	java.stopPanel(index)
	restore_texture(index)


func _launch_app() -> void:
	if apps.selected >= 0 and not apps.is_item_disabled(apps.selected):
		java.launchApp(panel_index.call(), str(apps.get_selected_metadata()))



func send_gesture(start: Vector3, finish: Vector3, duration: int) -> void:
	if java == null or not java.isAppPanel(int(start.z)):
		return
	var from := panel_pixel(start, PANEL_SIZE)
	var to := panel_pixel(finish, PANEL_SIZE)
	java.panelTouch(int(start.z), from.x, from.y, to.x, to.y, duration)


func send_key(event: InputEventKey, _from_output := false) -> bool:
	var index: int = panel_index.call()
	if menu.visible or java == null or not java.isAppPanel(index) or event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return false
	var code: int = {KEY_ENTER: 66, KEY_BACKSPACE: 67, KEY_TAB: 61}.get(event.keycode, 0)
	if code != 0:
		java.panelKey(index, code)
	elif event.unicode >= 32 and event.unicode <= 126:
		java.panelText(index, String.chr(event.unicode))
	else:
		return false
	return true


func _send_text() -> void:
	if not text_entry.text.is_empty():
		java.panelText(panel_index.call(), text_entry.text)


func _process(_delta: float) -> void:
	if menu.visible:
		status.text = output_status()
	for index in java.activePanels():
		if not java.isPanelActive(index):
			continue
		var pixels: Variant = java.pollPanelFrame(index)
		if pixels == null or pixels.size() != PANEL_SIZE.x * PANEL_SIZE.y * 4:
			continue
		upload_frame(index, pixels, PANEL_SIZE)
	var presenting: bool = java.isPresenting()
	if presenting != output_was_active:
		output_was_active = presenting
		trackpad_button.visible = presenting
		output_controls.visible = presenting
		if presenting:
			output_controls.reset_pointer.call_deferred()
		else:
			trackpad_dialog.hide()
	if presenting:
		var image := preview.get_texture().get_image()
		if image == null or image.is_empty():
			return
		var reduction := minf(1.0, 960.0 / maxf(image.get_width(), image.get_height()))
		var size := Vector2i(Vector2(image.get_size()) * reduction)
		if size != image.get_size():
			image.resize(maxi(1, size.x), maxi(1, size.y), Image.INTERPOLATE_BILINEAR)
		image.convert(Image.FORMAT_RGBA8)
		java.presentFrame(image.get_data(), image.get_width(), image.get_height())


func _exit_tree() -> void:
	if java != null:
		java.close()



func output_status() -> String:
	if java == null:
		return ""
	var parts: PackedStringArray = java.status()
	if parts.is_empty():
		return ""
	var message := tr(parts[0])
	if parts.size() > 1:
		message = message % Array(parts.slice(1)).map(func(value: String) -> String: return tr(value))
	return message
