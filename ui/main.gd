extends Control

const AndroidDisplays = preload("res://displays/android_displays.gd")
const LinuxDisplays = preload("res://displays/linux_displays.gd")
const DisplayPanels = preload("res://displays/display_panels.gd")
const Workspace = preload("res://spatial/spatial_workspace.gd")
const VrSession = preload("res://xr/vr_session.gd")
const WorkspaceTheme = preload("res://ui/workspace_theme.gd")
const APP_ICON = preload("res://assets/rayliminal.png")
const DemoPanel = preload("res://spatial/demo_panel.gd")
const PoseSimulator = preload("res://tracking/pose_simulator.gd")
const RayNeoUsbPose = preload("res://tracking/rayneo_usb_pose.gd")
const LAYOUT_FIELDS := ["Side °", "Height °", "Distance", "Size", "Yaw °", "Pitch °", "Roll °"]
const LEGACY_PANELS := ["Left", "Center", "Right"]
const LOCALES := ["", "en", "zh_CN"]
var settings_path := "user://layout.cfg"
var language_path := "user://language.cfg"

var workspace := Workspace.new()
var preview := SubViewportContainer.new()
var scene := SubViewport.new()
var panel_ids: Array[int] = []
var demo_surfaces: Array[SubViewport] = []
var next_id := 0
var demo_textures: Array[ViewportTexture] = []
var selected := OptionButton.new()
var language := OptionButton.new()
var image_picker := FileDialog.new()
var status := Label.new()
var source_names: Array[String] = []
var fullscreen := Button.new()
var vr: VrSession
var vr_button := Button.new()
var vr_status := Label.new()
var vr_restart := false
var angles := Vector2.ZERO
var drag_distance := 0.0
var look_touch := -1
var displays: DisplayPanels
var app_touch_start := Vector3(0, 0, -1)
var app_touch_time := 0
var mouse_panel_hit := Vector3(0, 0, -1)
var editing := CheckButton.new()
var inspector := HFlowContainer.new()
var layout_fields: Array[SpinBox] = []
var spacing := HSlider.new()
var save_timer := Timer.new()
var sweep := CheckButton.new()
var rate_choice := OptionButton.new()
var simulator := PoseSimulator.new()
var last_status_time := 0.0
var last_motion_tick := 0
var driver_toggle: CheckButton
var driver_pose: RayNeoUsbPose
var driver_message := ""
var driver_live := false
var driver_error := ""


func _ready() -> void:
	var testing := "--smoke-test" in OS.get_cmdline_user_args()
	if testing:
		settings_path = "user://smoke-layout-%d.cfg" % Time.get_ticks_usec()
	var language_index := _load_language()
	theme = WorkspaceTheme.make()
	var stack := VBoxContainer.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.add_theme_constant_override("separation", 0)
	add_child(stack)

	var header := _bar(stack)
	var brand := HBoxContainer.new()
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.add_theme_constant_override("separation", 7)
	header.add_child(brand)
	var mark := TextureRect.new()
	mark.texture = APP_ICON
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.custom_minimum_size = Vector2(34, 34)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand.add_child(mark)
	var heading := Label.new()
	heading.text = "RayLiminal"
	heading.add_theme_font_size_override("font_size", 22)
	brand.add_child(heading)

	if OS.get_name() in ["Linux", "Android", "Windows"]:
		driver_pose = RayNeoUsbPose.new()
		driver_toggle = CheckButton.new()
		driver_toggle.text = "Glasses tracking"
		driver_toggle.toggled.connect(_set_driver_tracking)
		header.add_child(driver_toggle)
	_button(header, "Recenter", _recenter)
	fullscreen.text = "Fullscreen"
	fullscreen.pressed.connect(_toggle_fullscreen)
	header.add_child(fullscreen)
	var settings := Button.new()
	settings.text = "Settings"
	settings.toggle_mode = true
	header.add_child(settings)

	preview.stretch = true
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.mouse_default_cursor_shape = Control.CURSOR_DRAG
	preview.gui_input.connect(_look_input)
	stack.add_child(preview)
	scene.handle_input_locally = false
	scene.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	preview.add_child(scene)
	scene.add_child(workspace)
	match OS.get_name():
		"Android": displays = AndroidDisplays.new()
		"Linux": displays = LinuxDisplays.new()
	if displays != null:
		add_child(displays)
		displays.setup(scene, func() -> int: return _panel_id(selected.selected), _show_platform_frame, _restore_platform_panel)
		displays.workspace = workspace
		displays.panel_ids = panel_ids
		displays.workspace_action.connect(_workspace_action)

	var footer := _bar(stack)
	selected.item_selected.connect(func(_index: int) -> void: _refresh_inspector())
	selected.fit_to_longest_item = false
	selected.custom_minimum_size.x = 110
	footer.add_child(selected)
	_button(footer, "Add panel", _add_panel_from_ui).theme_type_variation = &"PrimaryButton"
	_button(footer, "Delete panel", _delete_panel.bind(-1))
	if displays != null:
		_button(footer, "Displays", displays.open_menu)
		displays.input_toggle.text = "App input"
		displays.input_toggle.toggled.connect(func(_enabled: bool) -> void: _update_status())
		footer.add_child(displays.input_toggle)
		if displays is AndroidDisplays:
			footer.add_child(displays.trackpad_button)
	_button(footer, "Open image", _open_image)
	_button(footer, "Demo", _restore_demo)
	editing.text = "Edit layout"
	editing.toggled.connect(_set_editing)
	footer.add_child(editing)

	var inspector_row := _bar(stack)
	var layout_controls := VBoxContainer.new()
	layout_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout_controls.add_theme_constant_override("separation", 6)
	inspector_row.add_child(layout_controls)
	layout_controls.add_child(inspector)
	# Keep labels attached to their fields when the inspector wraps.
	inspector.add_theme_constant_override("h_separation", 10)
	for field in range(LAYOUT_FIELDS.size()):
		var column := VBoxContainer.new()
		var label := Label.new()
		label.text = LAYOUT_FIELDS[field]
		label.theme_type_variation = &"QuietLabel"
		column.add_child(label)
		var input := SpinBox.new()
		input.min_value = Workspace.MIN_LAYOUT[field]
		input.max_value = Workspace.MAX_LAYOUT[field]
		input.step = 0.05 if field in [2, 3] else 1.0
		input.custom_minimum_size.x = 76
		input.value_changed.connect(_change_field.bind(field))
		layout_fields.append(input)
		column.add_child(input)
		inspector.add_child(column)
	inspector_row.get_parent().hide()
	editing.toggled.connect(func(enabled: bool) -> void:
		inspector_row.get_parent().visible = enabled
	)

	var settings_row := _bar(stack)
	settings_row.get_parent().hide()
	settings.toggled.connect(func(enabled: bool) -> void: settings_row.get_parent().visible = enabled)
	var language_label := Label.new()
	language_label.text = "Language"
	language_label.theme_type_variation = &"QuietLabel"
	settings_row.add_child(language_label)
	settings_row.add_child(language)
	sweep.text = "Motion sweep"
	sweep.toggled.connect(_set_sweep)
	settings_row.add_child(sweep)
	for hz in PoseSimulator.RATES:
		rate_choice.add_item("", hz)
	rate_choice.select(PoseSimulator.RATES.find(simulator.rate))
	rate_choice.item_selected.connect(_set_rate)
	settings_row.add_child(rate_choice)

	var session_row := _bar(stack)
	status.theme_type_variation = &"QuietLabel"
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.x = 260
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	session_row.add_child(status)
	if OS.get_name() in ["Linux", "Windows"]:
		vr = VrSession.new()
		add_child(vr)
		vr.changed.connect(_vr_changed)
		vr_button.text = "Enter VR"
		vr_button.pressed.connect(_toggle_vr)
		header.add_child(vr_button)
		vr_status.theme_type_variation = &"QuietLabel"
		vr_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vr_status.custom_minimum_size.x = 260
		vr_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		session_row.add_child(vr_status)
		vr_status.hide()
		if "--vr" in OS.get_cmdline_user_args() or "--vr" in OS.get_cmdline_args():
			_start_vr_from_cli.call_deferred()
	else:
		vr_status.free()
		vr_button.free()

	image_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	image_picker.access = FileDialog.ACCESS_FILESYSTEM
	image_picker.use_native_dialog = true
	image_picker.file_selected.connect(_load_image)
	add_child(image_picker)
	spacing.min_value = 42.0
	spacing.max_value = 67.0
	spacing.step = 1.0
	spacing.custom_minimum_size.x = 90
	spacing.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	spacing.tooltip_text = "Angle between adjacent panels"
	save_timer.one_shot = true
	save_timer.wait_time = 0.3
	save_timer.timeout.connect(_save_layout)
	add_child(save_timer)
	_load_layout()
	spacing.value_changed.connect(_set_spacing)
	var spacing_label := Label.new()
	spacing_label.text = "Spacing"
	var layout_actions := HBoxContainer.new()
	layout_controls.add_child(layout_actions)
	layout_actions.add_child(spacing_label)
	layout_actions.add_child(spacing)
	_button(layout_actions, "Reset layout", _reset_layout)
	language.tooltip_text = "Language"
	language.add_item("System language")
	language.add_item("English")
	language.add_item("简体中文")
	language.select(language_index)
	language.item_selected.connect(_change_language)
	status.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_refresh_translation()
	_refresh_inspector()
	if testing:
		_smoke_test.call_deferred()


func _load_language() -> int:
	var config := ConfigFile.new()
	config.load(language_path)
	var code := str(config.get_value("interface", "language", ""))
	var index := maxi(LOCALES.find(code), 0)
	# The option items are added in _ready; initialize the locale before creating controls.
	_apply_language(index)
	return index


func _change_language(index: int) -> void:
	var config := ConfigFile.new()
	config.set_value("interface", "language", LOCALES[index])
	var saved := config.save(language_path) == OK
	_apply_language(index)
	if not saved:
		status.text = tr("Language preference could not be saved.")


func _apply_language(index: int) -> void:
	var code: String = LOCALES[index]
	if code.is_empty():
		code = "zh_CN" if OS.get_locale_language() == "zh" else "en"
	TranslationServer.set_locale(code)


func _refresh_translation() -> void:
	for i in range(rate_choice.item_count):
		rate_choice.set_item_text(i, tr("%d Hz mock") % rate_choice.get_item_id(i))
	image_picker.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp; " + tr("Images")])
	for index in range(selected.item_count):
		selected.set_item_text(index, tr("Panel %d") % (index + 1))
	_update_status()


func _add_panel_from_ui() -> void:
	_add_panel()
	selected.select(selected.item_count - 1)
	_refresh_inspector()
	save_timer.start()


func _panel_id(index: int) -> int:
	return panel_ids[index] if index >= 0 and index < panel_ids.size() else -1


func _to_device_hit(hit: Vector3) -> Vector3:
	return Vector3(hit.x, hit.y, _panel_id(int(hit.z)))


func _workspace_action(action: String, index: int) -> void:
	match action:
		"select": _select_app_panel(index)
		"add": _add_panel_from_ui()
		"delete": _delete_panel(index)
		"edit": _refresh_inspector(); save_timer.start()
		"recenter": _recenter()


func _delete_panel(index: int) -> void:
	if index < 0:
		index = selected.selected
	if index < 0 or index >= panel_ids.size():
		return
	var id := panel_ids[index]
	panel_ids.remove_at(index)
	if displays != null:
		displays.stop_app_panel(id)
		displays.captured.erase(id)
	workspace.remove_panel(index)
	demo_surfaces[index].queue_free()
	demo_surfaces.remove_at(index)
	demo_textures.remove_at(index)
	source_names.remove_at(index)
	selected.remove_item(index)
	if panel_ids.is_empty():
		_add_panel()
	selected.select(mini(index, panel_ids.size() - 1))
	_refresh_translation()
	_refresh_inspector()
	save_timer.start()


func _add_panel() -> void:
	var index := workspace.panels.size()
	workspace.add_panel()
	panel_ids.append(next_id)
	next_id += 1
	source_names.append("Demo")
	selected.add_item(tr("Panel %d") % (index + 1))
	if index == 0:
		selected.select(0)
	var surface := SubViewport.new()
	surface.disable_3d = true
	surface.size = DemoPanel.SURFACE
	surface.render_target_update_mode = SubViewport.UPDATE_ONCE
	var demo := DemoPanel.new()
	demo.panel_index = index
	surface.add_child(demo)
	add_child(surface)
	var texture := surface.get_texture()
	demo_surfaces.append(surface)
	demo_textures.append(texture)
	workspace.set_panel_texture(index, texture)


func _bar(stack: VBoxContainer) -> HFlowContainer:
	var frame := PanelContainer.new()
	var chrome := WorkspaceTheme.control_box(WorkspaceTheme.CHROME)
	chrome.set_corner_radius_all(0)
	chrome.content_margin_left = 16
	chrome.content_margin_right = 16
	chrome.content_margin_top = 7
	chrome.content_margin_bottom = 7
	frame.add_theme_stylebox_override("panel", chrome)
	stack.add_child(frame)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 6)
	frame.add_child(row)
	return row


func _button(row: Container, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	row.add_child(button)
	return button


func _look_input(event: InputEvent) -> void:
	if _app_input_enabled():
		if event is InputEventMouseButton:
			if displays is LinuxDisplays:
				var hit := workspace.panel_hit(event.position)
				if event.button_index == MOUSE_BUTTON_LEFT:
					if event.pressed and hit.z >= 0:
						_select_app_panel(int(hit.z))
						mouse_panel_hit = hit
					elif not event.pressed and mouse_panel_hit.z >= 0:
						hit = mouse_panel_hit
						mouse_panel_hit.z = -1
				displays.pointer_input(_to_device_hit(hit), event.button_index, event.pressed)
				preview.accept_event()
			elif event.button_index == MOUSE_BUTTON_LEFT:
				_app_pointer(event.position, event.pressed)
				preview.accept_event()
		elif event is InputEventMouseMotion and displays is LinuxDisplays:
			var hit := workspace.panel_hit(event.position)
			if mouse_panel_hit.z < 0 or mouse_panel_hit.z == hit.z:
				displays.pointer_input(_to_device_hit(hit), 0, false)
				if mouse_panel_hit.z >= 0:
					mouse_panel_hit = hit
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			drag_distance = 0.0
			if editing.button_pressed:
				_select_at(event.position)
		elif drag_distance <= 4.0:
			_select_at(event.position)
		preview.accept_event()
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_drag(event.relative)
		preview.accept_event()


func _input(event: InputEvent) -> void:
	if displays is AndroidDisplays and displays.trackpad_dialog.visible:
		return
	# Touch input arrives at the window. Convert it to preview coordinates before picking.
	if event is InputEventScreenTouch:
		if event.pressed and look_touch == -1 and preview.get_global_rect().has_point(event.position):
			look_touch = event.index
			if _app_input_enabled():
				_app_pointer(event.position - preview.global_position, true)
				get_viewport().set_input_as_handled()
				return
			drag_distance = 0.0
			if editing.button_pressed:
				_select_at(event.position - preview.global_position)
			get_viewport().set_input_as_handled()
		elif not event.pressed and event.index == look_touch:
			look_touch = -1
			if _app_input_enabled():
				if not event.canceled:
					_app_pointer(event.position - preview.global_position, false)
				app_touch_start.z = -1
				get_viewport().set_input_as_handled()
				return
			if drag_distance <= 4.0 and not event.canceled and preview.get_global_rect().has_point(event.position):
				_select_at(event.position - preview.global_position)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == look_touch:
		if not _app_input_enabled():
			_drag(event.relative)
		get_viewport().set_input_as_handled()


func _app_input_enabled() -> bool:
	return displays != null and displays.touch_enabled() and not editing.button_pressed


func _app_pointer(pixel: Vector2, pressed: bool) -> void:
	var hit := workspace.panel_hit(pixel)
	if pressed:
		app_touch_start = hit
		app_touch_time = Time.get_ticks_msec()
		if hit.z >= 0:
			_select_app_panel(int(hit.z))
	else:
		if hit.z >= 0 and hit.z == app_touch_start.z:
			displays.send_gesture(_to_device_hit(app_touch_start), _to_device_hit(hit), Time.get_ticks_msec() - app_touch_time)
		app_touch_start.z = -1


func _select_app_panel(index: int) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
	selected.select(index)
	_refresh_inspector()


func _select_at(pixel: Vector2) -> void:
	var hit := workspace.panel_at(pixel)
	if hit >= 0:
		selected.select(hit)
		_refresh_inspector()


func _drag(relative: Vector2) -> void:
	drag_distance += relative.length()
	if editing.button_pressed:
		var index := selected.selected
		var values := workspace.layouts[index].duplicate()
		values[0] += relative.x * 0.14
		values[1] -= relative.y * 0.14
		workspace.set_layout(index, values)
		_refresh_inspector()
		save_timer.start()
	else:
		_rotate(relative * 0.22)


func _process(_delta: float) -> void:
	if _driver_tracking_enabled():
		_poll_driver_pose()
		return
	if not sweep.button_pressed:
		return
	var now := Time.get_ticks_usec()
	var elapsed := float(now - last_motion_tick) / 1000000.0
	last_motion_tick = now
	if simulator.advance(elapsed) > 0:
		workspace.set_head_pose(simulator.pose)
	if simulator.elapsed - last_status_time >= 0.25:
		last_status_time = simulator.elapsed
		_update_status()


func _driver_tracking_enabled() -> bool:
	return driver_toggle != null and driver_toggle.button_pressed


func _set_driver_tracking(enabled: bool) -> void:
	driver_error = ""
	driver_message = ""
	driver_live = false
	if enabled:
		var error: Error = driver_pose.start()
		if error != OK:
			driver_error = driver_pose.localized_message()
			driver_toggle.set_pressed_no_signal(false)
			_update_status()
			return
		sweep.set_pressed_no_signal(false)
	sweep.disabled = enabled
	rate_choice.disabled = enabled
	if not enabled:
		driver_pose.stop()
		_recenter()
	_update_status()


func _poll_driver_pose() -> void:
	var was_live: bool = driver_pose.is_live()
	var pose: Variant = driver_pose.poll()
	if pose != null:
		workspace.set_head_pose(pose)
		if not was_live:
			workspace.recenter()
	var live: bool = driver_pose.is_live()
	var message := driver_pose.localized_message()
	if live != driver_live or message != driver_message:
		driver_live = live
		driver_message = message
		_update_status()


func _set_sweep(enabled: bool) -> void:
	simulator.reset(simulator.rate)
	last_status_time = 0.0
	last_motion_tick = Time.get_ticks_usec()
	angles = Vector2.ZERO
	workspace.set_head_pose(Quaternion.IDENTITY)
	workspace.recenter()
	if enabled and editing.button_pressed:
		editing.button_pressed = false
	_update_status()


func _set_rate(index: int) -> void:
	simulator.reset(rate_choice.get_item_id(index))
	last_status_time = 0.0
	last_motion_tick = Time.get_ticks_usec()
	angles = Vector2.ZERO
	workspace.set_head_pose(Quaternion.IDENTITY)
	workspace.recenter()
	_update_status()


func _rotate(degrees: Vector2) -> void:
	if _driver_tracking_enabled():
		return
	if sweep.button_pressed:
		sweep.button_pressed = false
	angles.x = wrapf(angles.x + degrees.x, -180.0, 180.0)
	angles.y = clampf(angles.y + degrees.y, -50.0, 50.0)
	var yaw := Quaternion(Vector3.UP, deg_to_rad(angles.x))
	var pitch := Quaternion(Vector3.RIGHT, deg_to_rad(angles.y))
	workspace.set_head_pose(yaw * pitch)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	if _app_input_enabled() and displays.send_key(event):
		get_viewport().set_input_as_handled()
		return
	match event.physical_keycode:
		KEY_A: _rotate(Vector2(4, 0))
		KEY_D: _rotate(Vector2(-4, 0))
		KEY_W: _rotate(Vector2(0, 4))
		KEY_S: _rotate(Vector2(0, -4))
		KEY_R:
			if not event.echo: _recenter()
		KEY_F11:
			if not event.echo: _toggle_fullscreen()
		KEY_ESCAPE:
			if get_window().mode == Window.MODE_FULLSCREEN: _toggle_fullscreen()
		_: return
	get_viewport().set_input_as_handled()


func _start_vr_from_cli() -> void:
	if DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() == "gl_compatibility":
		_restart_for_vr()
	else:
		_enter_vr(false)


func _toggle_vr() -> void:
	if vr.active:
		vr.stop()
	elif vr_restart:
		_restart_for_vr()
	else:
		_enter_vr()


func _enter_vr(allow_restart := true) -> void:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility" and DisplayServer.get_name() != "headless":
		_offer_vr_restart()
		return
	vr.start(scene.find_world_3d())
	if allow_restart and not vr.active and DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has("--vr"):
		_offer_vr_restart()


func _offer_vr_restart() -> void:
	vr_restart = true
	vr_button.text = "Restart in VR"
	vr_status.text = "Restart to enable the Mobile renderer for VR. Open app panels will close."
	vr_status.show()


func _restart_for_vr() -> void:
	_save_layout()
	var args := PackedStringArray()
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--rendering-method", "mobile", "--xr-mode", "on", "--", "--vr"])
	OS.set_restart_on_exit(true, args)
	get_tree().quit()


func _vr_changed(active: bool, message: String) -> void:
	vr_restart = false
	vr_button.text = "Exit VR" if active else "Enter VR"
	vr_status.text = message
	vr_status.visible = not message.is_empty()


func _recenter() -> void:
	if vr != null and vr.active:
		vr.recenter()
	if sweep.button_pressed or _driver_tracking_enabled():
		workspace.recenter()
		return
	# For the simulated pose adapter, reset its input to the nominal straight-ahead pose.
	angles = Vector2.ZERO
	workspace.set_head_pose(Quaternion.IDENTITY)
	workspace.recenter()


func _toggle_fullscreen() -> void:
	var window := get_window()
	var entering := window.mode != Window.MODE_FULLSCREEN
	window.mode = Window.MODE_FULLSCREEN if entering else Window.MODE_WINDOWED
	fullscreen.text = "Exit fullscreen" if entering else "Fullscreen"


func _update_status() -> void:
	if selected.selected < 0:
		return
	var instruction := "Drag to move panel · WASD to look" if editing.button_pressed else "Drag or use WASD to look"
	if _app_input_enabled():
		instruction = "Click or tap a live app panel to interact"
	if sweep.button_pressed:
		instruction = tr("%d simulated samples · %d FPS") % [simulator.samples, Engine.get_frames_per_second()]
	if not driver_message.is_empty():
		instruction = driver_message
	if not driver_error.is_empty():
		instruction = driver_error
	status.text = "%s: %s  ·  %s" % [tr("Panel %d") % (selected.selected + 1), tr(source_names[selected.selected]), tr(instruction)]


func _refresh_inspector() -> void:
	for field in range(layout_fields.size()):
		layout_fields[field].set_value_no_signal(workspace.layouts[selected.selected][field])
	_update_status()


func _set_editing(enabled: bool) -> void:
	if enabled and sweep.button_pressed:
		sweep.button_pressed = false
	_update_status()


func _change_field(value: float, field: int) -> void:
	workspace.set_layout_value(selected.selected, field, value)
	save_timer.start()


func _reset_layout() -> void:
	spacing.set_value_no_signal(47.0)
	workspace.set_spacing(spacing.value)
	workspace.reset_layout()
	_refresh_inspector()
	_save_layout()


func _open_image() -> void:
	image_picker.popup_centered_ratio(0.85)


func _load_image(path: String) -> void:
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		status.text = tr("This image could not be opened.")
		return
	var size := Vector2i(1920, 1080)
	var fit := minf(float(size.x) / image.get_width(), float(size.y) / image.get_height())
	var fitted := (Vector2(image.get_size()) * fit).round()
	image.resize(maxi(1, int(fitted.x)), maxi(1, int(fitted.y)), Image.INTERPOLATE_LANCZOS)
	image.convert(Image.FORMAT_RGBA8)
	var frame := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	frame.fill(Color.BLACK)
	frame.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), (size - image.get_size()) / 2)
	workspace.set_panel_texture(selected.selected, ImageTexture.create_from_image(frame))
	source_names[selected.selected] = "Local image"
	_update_status()


func _show_platform_frame(id: int, texture: Texture2D) -> void:
	var index := panel_ids.find(id)
	if index < 0:
		return
	workspace.set_panel_texture(index, texture)
	if source_names[index] != "Live display":
		source_names[index] = "Live display"
		if selected.selected == index:
			_update_status()


func _restore_platform_panel(id: int) -> void:
	var index := panel_ids.find(id)
	if index >= 0:
		_restore_panel(index)


func _restore_demo() -> void:
	_restore_panel(selected.selected)


func _restore_panel(index: int) -> void:
	workspace.set_panel_texture(index, demo_textures[index])
	source_names[index] = "Demo"
	if selected.selected == index:
		_update_status()


func _load_layout() -> void:
	var config := ConfigFile.new()
	config.load(settings_path)
	spacing.value = float(config.get_value("workspace", "spacing", 47.0))
	workspace.set_spacing(spacing.value)
	var legacy := not config.has_section_key("workspace", "panel_count") and config.has_section("panels")
	var count := LEGACY_PANELS.size() if legacy else maxi(int(config.get_value("workspace", "panel_count", 1)), 1)
	while workspace.panels.size() < count:
		_add_panel()
	var slots: Variant = config.get_value("workspace", "layout_slots", [])
	if slots is Array and slots.size() == workspace.panels.size():
		var unique := {}
		for slot in slots:
			if slot is int and slot >= 0:
				unique[slot] = true
		if unique.size() == slots.size():
			workspace.layout_slots.assign(slots)
	for index in range(count):
		var source: int = [1, 0, 2][index] if legacy else index
		var key: String = LEGACY_PANELS[source] if legacy else str(source)
		var values: Variant = config.get_value("panels", key, PackedFloat32Array())
		if values is PackedFloat32Array:
			workspace.set_layout(index, values)


func _set_spacing(value: float) -> void:
	workspace.set_spacing(value)
	save_timer.start()


func _exit_tree() -> void:
	if _driver_tracking_enabled():
		driver_pose.stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		# Drop a previously formatted error and refresh the active tracking status.
		driver_error = ""
		if _driver_tracking_enabled():
			driver_message = driver_pose.localized_message()
		_refresh_translation()
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not save_timer.is_stopped():
		_save_layout()


func _save_layout() -> void:
	save_timer.stop()
	var config := ConfigFile.new()
	config.set_value("workspace", "spacing", spacing.value)
	config.set_value("workspace", "panel_count", workspace.panels.size())
	config.set_value("workspace", "layout_slots", workspace.layout_slots)
	for index in range(workspace.panels.size()):
		config.set_value("panels", str(index), workspace.layouts[index])
	if config.save(settings_path) != OK:
		status.text = tr("Layout could not be saved.")


func _smoke_test() -> void:
	await get_tree().process_frame
	var center := Vector2(scene.size) / 2.0
	var starts_with_one := workspace.panels.size() == 1
	for i in range(4):
		_add_panel()
	var hit := workspace.panel_hit(center)
	var straight := int(hit.z) == 0 and Vector2(hit.x, hit.y).is_equal_approx(Vector2(0.5, 0.5))
	var side_angle := atan2(workspace.panels[1].position.x, -workspace.panels[1].position.z)
	_rotate(Vector2(-rad_to_deg(side_angle), 0))
	var left := workspace.panel_at(center) == 1
	_recenter()
	var reset := workspace.panel_at(center) == 0
	_drag(Vector2(40, 20))
	var reversed_pan := angles.x > 0.0 and angles.y > 0.0
	_recenter()
	var test_image := Image.create_empty(32, 64, false, Image.FORMAT_RGBA8)
	test_image.fill(Color.DARK_CYAN)
	var test_path := "user://smoke-image-%d.png" % Time.get_ticks_usec()
	var saved := test_image.save_png(test_path) == OK
	_load_image(test_path)
	var loaded: bool = source_names[0] == "Local image" and workspace.materials[0].albedo_texture is ImageTexture
	_restore_demo()
	var restored := workspace.materials[0].albedo_texture == demo_textures[0]
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))
	var edited := _test_layout(center)
	var timed := _test_sample_rates()
	var survivor := panel_ids[2]
	var position_before_delete := workspace.panels[2].position
	_delete_panel(1)
	var deleted_cleanly := panel_ids.size() == 4 and panel_ids[1] == survivor and workspace.panels[1].position.is_equal_approx(position_before_delete)
	save_timer.stop()
	var rendered := true
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var frame := scene.get_texture().get_image()
		var pixel := frame.get_pixel(frame.get_width() / 2, frame.get_height() / 2)
		var corner := frame.get_pixel(0, 0)
		rendered = Vector3(pixel.r, pixel.g, pixel.b).distance_to(Vector3(corner.r, corner.g, corner.b)) > 0.04
	var passed: bool = starts_with_one and straight and left and reset and reversed_pan and saved and loaded and restored and edited and timed and deleted_cleanly and rendered
	print("RayLiminal smoke test: ", "passed" if passed else [straight, left, reset, reversed_pan, saved, loaded, restored, edited, timed, deleted_cleanly, rendered])
	get_tree().quit(0 if passed else 1)



func _test_layout(center: Vector2) -> bool:
	editing.button_pressed = true
	var before := workspace.panels[0].position
	_drag(Vector2(100, -50))
	layout_fields[2].value = 3.0
	layout_fields[3].value = 1.5
	layout_fields[4].value = 18.0
	layout_fields[5].value = -12.0
	layout_fields[6].value = 25.0
	var panel := workspace.panels[0]
	var pose_matches := panel.position.distance_to(before) > 0.5 and is_equal_approx(panel.position.length(), 3.0)
	var size_matches := is_equal_approx(panel.scale.x, 1.5)
	var rotated := absf(panel.global_basis.x.y) > 0.1
	var picked := workspace.panel_at(workspace.camera.unproject_position(panel.position)) == 0
	var expected := workspace.layouts[0].duplicate()
	_save_layout()
	workspace.reset_layout()
	_load_layout()
	var restored := workspace.layouts[0] == expected
	_reset_layout()
	editing.button_pressed = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_path))
	return pose_matches and size_matches and rotated and picked and restored and workspace.panel_at(center) == 0


func _test_sample_rates() -> bool:
	var clock := PoseSimulator.new()
	for hz in PoseSimulator.RATES:
		for fps in [30, 60, 120]:
			clock.reset(hz)
			var count := 0
			for frame in range(fps):
				count += clock.advance(1.0 / fps)
			if count != hz or not clock.pose.is_equal_approx(PoseSimulator.attitude(1.0)):
				return false
			if clock.advance(0.0) != 0:
				return false
	_set_rate(PoseSimulator.RATES.find(118))
	sweep.button_pressed = true
	last_motion_tick -= 500000
	_process(0.0)
	var moved := workspace.camera.quaternion.angle_to(Quaternion.IDENTITY) > 0.2
	sweep.button_pressed = false
	return moved
