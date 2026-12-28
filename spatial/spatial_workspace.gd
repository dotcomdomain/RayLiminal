extends Node3D

const PANEL_WIDTH := 1.52
const PANEL_HEIGHT := PANEL_WIDTH * 9.0 / 16.0
const DISTANCE := 2.05

var camera := Camera3D.new()
var panels: Array[MeshInstance3D] = []
var materials: Array[StandardMaterial3D] = []
const DEFAULT_LAYOUT := [0.0, 0.0, DISTANCE, 1.0, 0.0, 0.0, 0.0]
const MIN_LAYOUT := [-150.0, -65.0, 0.8, 0.35, -70.0, -70.0, -180.0]
const MAX_LAYOUT := [150.0, 65.0, 8.0, 2.5, 70.0, 70.0, 180.0]

var layouts: Array[PackedFloat32Array] = []
var spacing := 47.0
var reference_pose := Quaternion.IDENTITY
var latest_pose := Quaternion.IDENTITY


func _ready() -> void:
	camera.fov = 47.0
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.current = true
	add_child(camera)


func add_panel() -> void:
	var panel := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(PANEL_WIDTH, PANEL_HEIGHT)
	panel.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	panel.material_override = material
	add_child(panel)
	panels.append(panel)
	materials.append(material)
	layouts.append(PackedFloat32Array(DEFAULT_LAYOUT))
	_apply_layout(panels.size() - 1)


func set_spacing(degrees: float) -> void:
	spacing = degrees
	for index in range(panels.size()):
		_apply_layout(index)


func set_layout(index: int, values: PackedFloat32Array) -> void:
	if values.size() != DEFAULT_LAYOUT.size():
		return
	var safe := PackedFloat32Array(DEFAULT_LAYOUT)
	for field in range(values.size()):
		if is_finite(values[field]):
			safe[field] = clampf(values[field], MIN_LAYOUT[field], MAX_LAYOUT[field])
	layouts[index] = safe
	_apply_layout(index)


func set_layout_value(index: int, field: int, value: float) -> void:
	var values := layouts[index].duplicate()
	values[field] = value
	set_layout(index, values)


func reset_layout() -> void:
	for index in range(panels.size()):
		set_layout(index, PackedFloat32Array(DEFAULT_LAYOUT))


func _apply_layout(index: int) -> void:
	var values := layouts[index]
	var column := index % 7
	var span := ceili(column / 2.0) * (-1 if column % 2 == 1 else 1)
	var azimuth := deg_to_rad(span * spacing + values[0])
	var row := floori(index / 7.0)
	var level := ceili(row / 2.0) * (1 if row % 2 == 1 else -1)
	var elevation := deg_to_rad(clampf(level * 23.0 + values[1], -86.0, 86.0))
	var panel := panels[index]
	panel.position = Vector3(sin(azimuth) * cos(elevation), sin(elevation), -cos(azimuth) * cos(elevation)) * values[2]
	panel.scale = Vector3.ONE
	panel.look_at(Vector3.ZERO, Vector3.UP, true)
	panel.rotate_object_local(Vector3.UP, deg_to_rad(values[4]))
	panel.rotate_object_local(Vector3.RIGHT, deg_to_rad(values[5]))
	panel.rotate_object_local(Vector3.BACK, deg_to_rad(values[6]))
	panel.scale = Vector3.ONE * values[3]


func set_panel_texture(index: int, texture: Texture2D) -> void:
	assert(index >= 0 and index < materials.size())
	materials[index].albedo_texture = texture


# Adapters should supply a normalized Godot-space head orientation, Y up and -Z forward.
func set_head_pose(pose: Quaternion) -> void:
	latest_pose = pose.normalized()
	camera.quaternion = (reference_pose.inverse() * latest_pose).normalized()


func recenter() -> void:
	reference_pose = latest_pose
	set_head_pose(latest_pose)


func panel_at(pixel: Vector2) -> int:
	return int(panel_hit(pixel).z)


func panel_hit(pixel: Vector2) -> Vector3:
	var direction := camera.project_ray_normal(pixel)
	var closest := INF
	var picked := Vector3(0, 0, -1)
	for index in range(panels.size()):
		var panel := panels[index]
		var forward := panel.global_basis.z.normalized()
		var hit: Variant = Plane(forward, panel.global_position).intersects_ray(camera.global_position, direction)
		if hit == null:
			continue
		var point: Vector3 = hit
		var local := panel.to_local(point)
		var distance := point.distance_to(camera.global_position)
		if absf(local.x) <= PANEL_WIDTH / 2.0 and absf(local.y) <= PANEL_HEIGHT / 2.0 and distance < closest:
			closest = distance
			picked = Vector3(local.x / PANEL_WIDTH + 0.5, 0.5 - local.y / PANEL_HEIGHT, index)
	return picked
