extends Control
## Input and on-screen controls for a presented workspace.

const BUTTONS := ["App", "Layout", "Open app", "Close app", "Add panel", "Delete panel", "Recenter", "Panel %d", "Panel tools"]
const MINT := Color("#36ecc7")
const INK := Color("#0d151e")
const TEXT := Color("#e8edf2")
var adapter: Node
var camera: Camera3D
var cursor := Vector2.ZERO
var arranging := false
var show_apps := false
var showing_tools := false
var looking := false
var entries: Array = []
var window_choice: Dictionary = {}
var handled_choice := ""
var first_app := 0
var buttons: Array[Rect2] = []
var app_rows: Array[Rect2] = []
var dragging := 0
var start_hit := Vector3(0, 0, -1)
var last_hit := Vector3(0, 0, -1)
var pressed_at := 0
var captured_id := -1
var started := false
var draw_cursor := true
var message := ""
var show_status_until := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func _process(_delta: float) -> void:
	if not visible or not is_instance_valid(adapter):
		return
	var pending: Dictionary = adapter.pending_window_choice()
	if pending.is_empty() or pending.get("token") != handled_choice:
		if pending != window_choice:
			if window_choice.is_empty() and not pending.is_empty():
				cancel_drag()
			window_choice = pending
			showing_tools = false
			show_apps = not pending.is_empty()
			if show_apps:
				entries = pending["entries"].duplicate()
				entries.append({"id": "", "label": tr("Cancel")})
				first_app = 0
			queue_redraw()
	var current: String = adapter.output_status() if Time.get_ticks_msec() < show_status_until else ""
	if current != message:
		message = current
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		queue_redraw()


func reset_pointer() -> void:
	cancel_drag()
	cursor = size / 2.0
	started = true
	queue_redraw()


func set_cursor(point: Vector2) -> void:
	if size.x <= 0 or size.y <= 0:
		return
	var old := cursor
	cursor = point.clamp(Vector2.ZERO, size - Vector2.ONE)
	var delta := cursor - old
	started = true
	if looking:
		adapter.look_requested.emit(delta * 0.22)
	elif dragging != 0 and captured_id in adapter.panel_ids:
		if arranging:
			_adjust_panel(adapter.panel_ids.find(captured_id), delta)
		else:
			var hit: Vector3 = adapter.workspace.panel_coordinates(cursor, camera, adapter.panel_ids.find(captured_id))
			if hit.z >= 0:
				last_hit = Vector3(clampf(hit.x, 0, 1), clampf(hit.y, 0, 1), captured_id)
			adapter.output_pointer(last_hit, 0, false)
	elif not show_apps and not arranging and _button_at() < 0:
		adapter.output_pointer(_device_hit(_hit()), 0, false)
	queue_redraw()


func move_cursor(delta: Vector2) -> void:
	if not started:
		reset_pointer()
	set_cursor(cursor + delta)


func handle_event(event: InputEvent) -> bool:
	if not visible:
		return false
	if event is InputEventMouseMotion:
		set_cursor(event.position)
		return true
	if event is InputEventMouseButton:
		set_cursor(event.position)
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				scroll(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1, event.shift_pressed)
		else:
			click(event.button_index, event.pressed)
		return true
	if event is InputEventKey and event.pressed:
		if not event.echo and event.keycode == KEY_F2:
			toggle_mode()
		elif not event.echo and event.keycode == KEY_F3:
			fire_action(6)
		elif event.keycode == KEY_ESCAPE and show_apps:
			if window_choice.is_empty():
				show_apps = false
				queue_redraw()
			else:
				_select_window("")
		elif event.keycode == KEY_ESCAPE and arranging:
			toggle_mode()
		elif not arranging and not show_apps and adapter.send_key(event, true):
			return true
		elif not show_apps and not adapter.is_live_panel(adapter.panel_index.call()):
			var direction: Vector2 = {
				KEY_A: Vector2(4, 0), KEY_D: Vector2(-4, 0),
				KEY_W: Vector2(0, 4), KEY_S: Vector2(0, -4),
			}.get(event.physical_keycode, Vector2.ZERO)
			if direction == Vector2.ZERO:
				return false
			adapter.look_requested.emit(direction)
		else:
			return false
		return true
	return false


func click(button: int, pressed: bool) -> void:
	if not pressed:
		if button == MOUSE_BUTTON_LEFT:
			looking = false
		if dragging == button:
			cancel_drag()
		return
	if dragging != 0 or button not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		return
	if button == MOUSE_BUTTON_LEFT and _button_at() >= 0:
		fire_action(_button_at())
		return
	if show_apps:
		if button == MOUSE_BUTTON_LEFT:
			for i in range(app_rows.size()):
				if app_rows[i].has_point(cursor):
					var id: String = entries[first_app + i]["id"]
					if showing_tools:
						var option: Dictionary = entries[first_app + i]
						var value: int = adapter.panel_ids.find(adapter.panel_index.call())
						adapter.workspace_action.emit(id, option.get("value", value))
						show_apps = false
						showing_tools = false
					elif window_choice.is_empty():
						adapter.launch_app_panel(adapter.panel_index.call(), id)
						show_status_until = Time.get_ticks_msec() + 12000
						show_apps = false
					else:
						_select_window(id)
					break
		queue_redraw()
		return
	var hit := _hit()
	if hit.z < 0:
		looking = button == MOUSE_BUTTON_LEFT
		return
	adapter.workspace_action.emit("select", int(hit.z))
	if not arranging and not adapter.is_live_panel(adapter.panel_index.call()):
		return
	dragging = button
	start_hit = _device_hit(hit)
	last_hit = start_hit
	captured_id = int(last_hit.z)
	pressed_at = Time.get_ticks_msec()
	if not arranging:
		adapter.output_pointer(last_hit, button, true)


func cancel_drag() -> void:
	looking = false
	if dragging != 0 and not arranging and last_hit.z >= 0:
		# Release a button already sent to a live pointer, without synthesizing
		# a tap or swipe on platforms that commit gestures on completion.
		adapter.output_pointer(last_hit, dragging, false)
	dragging = 0
	captured_id = -1


func _select_window(id: String) -> void:
	handled_choice = window_choice["token"]
	adapter.choose_app_window(int(window_choice["panel"]), handled_choice, id)
	window_choice.clear()
	show_apps = false
	show_status_until = Time.get_ticks_msec() + 8000
	queue_redraw()


func scroll(steps: int, depth := false) -> void:
	if show_apps:
		first_app = clampi(first_app - steps, 0, maxi(0, entries.size() - _rows()))
		queue_redraw()
		return
	if arranging:
		var hit := _hit()
		var index: int = int(hit.z) if hit.z >= 0 else adapter.panel_ids.find(adapter.panel_index.call())
		if index >= 0:
			var field := 2 if depth else 3
			var value: float = adapter.workspace.layouts[index][field]
			adapter.workspace.set_layout_value(index, field, value * pow(1.09, -steps if depth else steps))
			adapter.workspace_action.emit("edit", index)
		return
	var hit := _device_hit(_hit())
	if hit.z >= 0:
		adapter.scroll_output(hit, steps)


func toggle_mode() -> void:
	if not window_choice.is_empty():
		return
	cancel_drag()
	arranging = not arranging
	show_apps = false
	queue_redraw()


func fire_action(index: int) -> void:
	if not window_choice.is_empty():
		return
	var id: int = adapter.panel_index.call()
	var selected: int = adapter.panel_ids.find(id)
	match index:
		0, 1:
			if arranging != (index == 1):
				toggle_mode()
		2:
			cancel_drag()
			show_apps = not show_apps or showing_tools
			showing_tools = false
			if show_apps:
				entries = adapter.app_entries()
				first_app = 0
		3:
			cancel_drag()
			adapter.stop_app_panel(id)
			show_status_until = Time.get_ticks_msec() + 3000
		4:
			cancel_drag()
			show_apps = false
			adapter.workspace_action.emit("add", -1)
		5:
			cancel_drag()
			show_apps = false
			adapter.workspace_action.emit("delete", selected)
		6:
			adapter.workspace_action.emit("recenter", -1)
		7:
			cancel_drag()
			if not adapter.panel_ids.is_empty():
				adapter.workspace_action.emit("select", (selected + 1) % adapter.panel_ids.size())
		8:
			cancel_drag()
			show_apps = not show_apps or not showing_tools
			showing_tools = show_apps
			first_app = 0
			entries = [
				{"id": "image", "label": tr("Open image")},
				{"id": "demo", "label": tr("Demo")},
				{"id": "spacing", "label": tr("Increase panel spacing"), "value": 1},
				{"id": "spacing", "label": tr("Decrease panel spacing"), "value": -1},
				{"id": "reset", "label": tr("Reset layout")},
			]
	queue_redraw()


func _adjust_panel(index: int, delta: Vector2) -> void:
	var values: PackedFloat32Array = adapter.workspace.layouts[index].duplicate()
	var motion := delta * (120.0 / maxf(size.x, 1.0))
	if dragging == MOUSE_BUTTON_LEFT:
		values[0] += motion.x
		values[1] -= motion.y
	elif dragging == MOUSE_BUTTON_RIGHT:
		values[4] += motion.x
		values[5] += motion.y
	adapter.workspace.set_layout(index, values)
	adapter.workspace_action.emit("edit", index)


func _hit() -> Vector3:
	if not is_instance_valid(camera):
		return Vector3(0, 0, -1)
	return adapter.workspace.panel_hit(cursor, camera)


func _device_hit(hit: Vector3) -> Vector3:
	var index := int(hit.z)
	return Vector3(hit.x, hit.y, adapter.panel_ids[index] if index >= 0 and index < adapter.panel_ids.size() else -1)


func _button_at() -> int:
	for i in range(buttons.size()):
		if buttons[i].has_point(cursor):
			return i
	return -1


func _rows() -> int:
	return clampi(int((size.y - 92) / 36), 1, 7)


func _draw() -> void:
	buttons.clear()
	app_rows.clear()
	if size.x < 1 or size.y < 1:
		return
	var font := get_theme_default_font()
	var gap := 3.0
	var width := minf(840.0, size.x - 12.0)
	var cell := (width - gap * (BUTTONS.size() - 1)) / BUTTONS.size()
	var left := (size.x - width) / 2.0
	for i in range(BUTTONS.size()):
		var rect := Rect2(left + i * (cell + gap), size.y - 49, cell, 37)
		buttons.append(rect)
		var chosen := i == (1 if arranging else 0) or (show_apps and i == (8 if showing_tools else 2))
		var hover := rect.has_point(cursor) and started
		draw_rect(rect, MINT if chosen else (INK.lightened(0.25) if hover else INK))
		var label: String = tr(BUTTONS[i])
		if i == 7 and is_instance_valid(adapter):
			label = label % (adapter.panel_ids.find(adapter.panel_index.call()) + 1)
		draw_string(font, rect.position + Vector2(0, 24), label, HORIZONTAL_ALIGNMENT_CENTER,
			cell, clampi(int(cell / 6.0), 10, 16), INK if chosen else TEXT)
	if show_apps:
		var count := mini(_rows(), entries.size() - first_app)
		var app_width := minf(size.x - 20, 460)
		var menu_left := (size.x - app_width) / 2.0
		var menu_top := size.y - 60 - maxi(1, count) * 36
		if not window_choice.is_empty():
			var heading := Rect2(menu_left, menu_top - 32, app_width, 32)
			draw_rect(heading, INK)
			draw_string(font, heading.position + Vector2(10, 22), tr("Choose a window"),
				HORIZONTAL_ALIGNMENT_LEFT, heading.size.x - 20, 16, TEXT)
		if count == 0:
			draw_rect(Rect2(menu_left, menu_top, app_width, 36), INK)
			draw_string(font, Vector2(menu_left + 10, menu_top + 23), tr("No launchable apps found"))
		for i in range(count):
			var row := Rect2(menu_left, menu_top + i * 36, app_width, 36)
			app_rows.append(row)
			draw_rect(row, INK.lightened(0.25) if row.has_point(cursor) else INK)
			var entry: Dictionary = entries[first_app + i]
			var label: String = tr(entry["label"]) if entry.get("translate", false) else entry["label"]
			draw_string(font, row.position + Vector2(10, 23), label,
				HORIZONTAL_ALIGNMENT_LEFT, row.size.x - 20, 16, TEXT)
	if not show_apps and not message.is_empty():
		var banner := Rect2(left, size.y - 83, width, 30)
		draw_rect(banner, INK)
		draw_string(font, banner.position + Vector2(8, 20), message,
			HORIZONTAL_ALIGNMENT_LEFT, width - 16, 14, TEXT)
	if started and draw_cursor:
		draw_circle(cursor, 6.0, INK, true, -1, true)
		draw_circle(cursor, 4.0, MINT, true, -1, true)


func show_routed_cursor(point: Vector2) -> void:
	cursor = point
	started = true
	queue_redraw()
