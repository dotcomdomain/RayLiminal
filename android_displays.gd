extends Node

const PANEL_SIZE := Vector2i(640, 360)

var java: Variant
var preview: SubViewport
var panel_index: Callable
var apply_frame: Callable
var restore_panel: Callable
var menu := AcceptDialog.new()
var displays := OptionButton.new()
var package_name := LineEdit.new()
var status := Label.new()
var touch := CheckButton.new()
var text_entry := LineEdit.new()
var captured: Array[ImageTexture] = [null, null, null]


func setup(view: SubViewport, selected: Callable, apply: Callable, restore: Callable) -> void:
	preview = view
	panel_index = selected
	apply_frame = apply
	restore_panel = restore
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
	package_name.placeholder_text = "Android app package, e.g. com.android.settings"
	package_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	launch.add_child(package_name)
	_button(launch, "Open app", _launch_app)
	var controls := HBoxContainer.new()
	contents.add_child(controls)
	_button(controls, "Connect Shizuku", func() -> void: java.connectShizuku())
	touch.text = "App touch mode"
	touch.disabled = java == null
	controls.add_child(touch)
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
	set_process(java != null)


func _button(parent: Control, label: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = label
	button.disabled = java == null
	button.pressed.connect(callback)
	parent.add_child(button)


func open_menu() -> void:
	if java != null:
		_refresh()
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
	captured[index] = null
	restore_panel.call(index)


func _launch_app() -> void:
	var name := package_name.text.strip_edges()
	if not name.is_empty():
		java.launchApp(panel_index.call(), name)


func touch_enabled() -> bool:
	return touch.button_pressed


func send_gesture(start: Vector3, finish: Vector3, duration: int) -> void:
	if java == null or not java.isAppPanel(int(start.z)):
		return
	var from := _panel_pixel(start)
	var to := _panel_pixel(finish)
	java.panelTouch(int(start.z), from.x, from.y, to.x, to.y, duration)


func _panel_pixel(hit: Vector3) -> Vector2i:
	return Vector2i(clampi(int(hit.x * PANEL_SIZE.x), 0, PANEL_SIZE.x - 1),
		clampi(int(hit.y * PANEL_SIZE.y), 0, PANEL_SIZE.y - 1))


func _send_text() -> void:
	if not text_entry.text.is_empty():
		java.panelText(panel_index.call(), text_entry.text)


func _process(_delta: float) -> void:
	if menu.visible:
		var message := str(java.status())
		if status.text != message:
			status.text = message
	for index in range(captured.size()):
		if not java.isPanelActive(index):
			continue
		var pixels: Variant = java.pollPanelFrame(index)
		if pixels == null or pixels.size() != PANEL_SIZE.x * PANEL_SIZE.y * 4:
			continue
		var image := Image.create_from_data(PANEL_SIZE.x, PANEL_SIZE.y, false, Image.FORMAT_RGBA8, pixels)
		if captured[index] == null:
			captured[index] = ImageTexture.create_from_image(image)
		else:
			captured[index].update(image)
		apply_frame.call(index, captured[index])
	if java.isPresenting():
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
