extends Node
## Shared texture upload and input coordinates for platform display adapters.

var preview: SubViewport
var panel_index: Callable
var apply_frame: Callable
var restore_panel: Callable
var captured: Dictionary[int, ImageTexture] = {}


func setup(view: SubViewport, selected: Callable, apply: Callable, restore: Callable) -> void:
	preview = view
	panel_index = selected
	apply_frame = apply
	restore_panel = restore


func upload_frame(index: int, pixels: PackedByteArray, size: Vector2i) -> void:
	if pixels.size() != size.x * size.y * 4:
		return
	var image := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, pixels)
	if not captured.has(index) or captured[index].get_size() != Vector2(size):
		captured[index] = ImageTexture.create_from_image(image)
	else:
		captured[index].update(image)
	apply_frame.call(index, captured[index])


func restore_texture(index: int) -> void:
	captured.erase(index)
	restore_panel.call(index)


func panel_pixel(hit: Vector3, size: Vector2i) -> Vector2i:
	return Vector2i(clampi(int(hit.x * size.x), 0, size.x - 1),
		clampi(int(hit.y * size.y), 0, size.y - 1))


func add_button(parent: Control, label: String, callback: Callable, enabled: bool = true) -> Button:
	var button := Button.new()
	button.text = label
	button.disabled = not enabled
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func open_menu() -> void:
	pass


func touch_enabled() -> bool:
	return false


func send_gesture(_start: Vector3, _finish: Vector3, _duration: int) -> void:
	pass


func send_key(_event: InputEventKey) -> bool:
	return false
