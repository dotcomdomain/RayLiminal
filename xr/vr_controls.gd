extends Node
## Draw the shared workspace controls on a stereo-visible, head-relative surface.

const HUD = preload("res://displays/glasses_controls.gd")
const SIZE := Vector2i(1280, 720)
const FOV := 54.0
const DISTANCE := 1.15

var adapter: Node
var screen := SubViewport.new()
var probe := Camera3D.new()
var hud := HUD.new()
var surface := MeshInstance3D.new()
var headset: XRCamera3D
var pointers: Array[XRController3D] = []
var pressed := [false, false]
var active_hand := -1
var physical_size := Vector2.ZERO


func setup(camera: XRCamera3D, world: World3D, origin: XROrigin3D, display_adapter: Node) -> void:
	headset = camera
	adapter = display_adapter
	screen.size = SIZE
	screen.world_3d = world
	screen.transparent_bg = true
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(screen)
	probe.fov = FOV
	screen.add_child(probe)
	probe.make_current()
	hud.adapter = adapter
	hud.camera = probe
	hud.vr_controls = true
	screen.add_child(hud)
	# Draw only the HUD; the headset already renders the shared world directly.
	screen.set_disable_3d(true)
	var height := 2.0 * DISTANCE * tan(deg_to_rad(FOV) / 2.0)
	physical_size = Vector2(height * float(SIZE.x) / SIZE.y, height)
	var mesh := QuadMesh.new()
	mesh.size = physical_size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.albedo_texture = screen.get_texture()
	surface.mesh = mesh
	surface.material_override = material
	surface.position.z = -DISTANCE
	surface.layers = 1 << 19
	camera.cull_mask |= surface.layers
	camera.add_child(surface)
	for hand in ["left_hand", "right_hand"]:
		var pointer := XRController3D.new()
		pointer.tracker = hand
		pointer.pose = "aim"
		origin.add_child(pointer)
		pointers.append(pointer)


func _process(_delta: float) -> void:
	probe.global_transform = headset.global_transform
	for index in range(pointers.size()):
		var pointer := pointers[index]
		var down := pointer.get_is_active() and pointer.is_button_pressed("trigger_click")
		var edge: bool = down != pressed[index]
		pressed[index] = down
		if edge and down and active_hand == -1:
			active_hand = index
		if active_hand != index and not (active_hand == -1 and index == 1 and pointer.get_is_active()):
			continue
		var point := _pointer_pixel(pointer)
		adapter.vr_input = true
		if point != Vector2.INF:
			hud.set_cursor(point)
		if edge and (point != Vector2.INF or not down):
			hud.click(MOUSE_BUTTON_LEFT, down)
		adapter.vr_input = false
		if not down:
			active_hand = -1


func _pointer_pixel(pointer: XRController3D) -> Vector2:
	var local := headset.global_transform.affine_inverse() * pointer.global_transform
	var direction := -local.basis.z
	if absf(direction.z) < 0.001:
		return Vector2.INF
	var depth := (-DISTANCE - local.origin.z) / direction.z
	if depth <= 0.0:
		return Vector2.INF
	var point := local.origin + direction * depth
	return (Vector2(point.x, -point.y) / physical_size + Vector2(0.5, 0.5)) * Vector2(SIZE)


func handle_desktop_input(event: InputEvent, desktop_size: Vector2) -> bool:
	var adjusted := event
	if event is InputEventMouse:
		var mouse := event.duplicate() as InputEventMouse
		mouse.position = event.position * Vector2(SIZE) / desktop_size
		adjusted = mouse
	adapter.vr_input = true
	var handled := hud.handle_event(adjusted)
	adapter.vr_input = false
	return handled


func cancel_input() -> void:
	adapter.vr_input = true
	hud.cancel_drag()
	adapter.vr_input = false
