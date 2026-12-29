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

# A window that follows the head rests until it leaves this zone, then glides back.
const FOLLOW_REST := Vector2(6.0, 4.0)
const FOLLOW_SECONDS := 0.3
# Room for the title bar above and the toolbar below a following window, in degrees.
const FOLLOW_MARGIN := Vector2(0.8, 1.4)


class Glide:
	## Where a window is right now, relative to its place in the layout.
	var turn := Vector2.ZERO
	var speed := Vector2.ZERO
	var nearness := 1.0
	var moving := true


var follow_panel: MeshInstance3D
var follow_anchor := Vector2.ZERO
var follow_view := Vector2.ZERO
var keep_view := false
var glides: Dictionary[MeshInstance3D, Glide] = {}

var layout_slots: Array[int] = []
var layouts: Array[PackedFloat32Array] = []
var spacing := 47.0
var reference_pose := Quaternion.IDENTITY
var latest_pose := Quaternion.IDENTITY


func _ready() -> void:
	camera.fov = 47.0
	camera.cull_mask &= ~(1 << 19)
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.current = true
	add_child(camera)


func add_panel() -> void:
	var panel := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(PANEL_WIDTH, PANEL_HEIGHT)
	panel.mesh = quad
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#192332")
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	panel.material_override = material
	add_child(panel)
	panels.append(panel)
	materials.append(material)
	layouts.append(PackedFloat32Array(DEFAULT_LAYOUT))
	var slot := 0
	while slot in layout_slots:
		slot += 1
	layout_slots.append(slot)
	_apply_layout(panels.size() - 1)


func remove_panel(index: int) -> void:
	glides.erase(panels[index])
	if follow_panel == panels[index]:
		follow_panel = null
	panels[index].hide()
	panels[index].queue_free()
	panels.remove_at(index)
	materials.remove_at(index)
	layouts.remove_at(index)
	layout_slots.remove_at(index)


func set_spacing(degrees: float) -> void:
	var place := _place(followed()) if follow_panel != null else Vector2.ZERO
	spacing = degrees
	if follow_panel != null:
		glides[follow_panel].turn += place - _place(followed())
	for index in range(panels.size()):
		_apply_layout(index)


func set_layout(index: int, values: PackedFloat32Array) -> void:
	if values.size() != DEFAULT_LAYOUT.size():
		return
	var safe := PackedFloat32Array(DEFAULT_LAYOUT)
	for field in range(values.size()):
		if is_finite(values[field]):
			safe[field] = clampf(values[field], MIN_LAYOUT[field], MAX_LAYOUT[field])
	var place := _place(index)
	layouts[index] = safe
	if panels[index] == follow_panel:
		# Its place changed, but the window itself stays where the user sees it.
		glides[follow_panel].turn += place - _place(index)
	_apply_layout(index)


func set_layout_value(index: int, field: int, value: float) -> void:
	var values := layouts[index].duplicate()
	values[field] = value
	set_layout(index, values)


func reset_layout() -> void:
	for index in range(panels.size()):
		set_layout(index, PackedFloat32Array(DEFAULT_LAYOUT))


func followed() -> int:
	return panels.find(follow_panel) if follow_panel != null else -1


## Let one window follow the head. Any other index returns it to its place.
func follow(index: int, view: Basis = camera.global_basis) -> void:
	follow_panel = null
	for glide: Glide in glides.values():
		glide.moving = true
	if index < 0 or index >= panels.size():
		return
	follow_panel = panels[index]
	if not glides.has(follow_panel):
		glides[follow_panel] = Glide.new()
	follow_view = view_angles(view)
	var seen := _from_view(index)
	var near := (seen - _in_view(index, seen)).abs()
	# A window that is already in view keeps its spot. Others come to the middle.
	follow_anchor = seen if near.x <= FOLLOW_REST.x and near.y <= FOLLOW_REST.y else Vector2.ZERO


## Move the following window within the view. Its place in the layout stays the same.
func move_follow(degrees: Vector2) -> void:
	var index := followed()
	if index < 0:
		return
	var before := _in_view(index, follow_anchor)
	follow_anchor = _in_view(index, before + degrees)
	glides[follow_panel].turn += follow_anchor - before
	_apply_layout(index)


func update_follow(view: Basis, delta: float) -> void:
	if glides.is_empty():
		keep_view = false
		return
	var seconds := clampf(delta, 0.0, 0.1)
	var angles := view_angles(view)
	if keep_view and follow_panel != null:
		glides[follow_panel].turn += _shortest(angles - follow_view)
		_apply_layout(followed())
	keep_view = false
	follow_view = angles
	for panel: MeshInstance3D in glides.keys():
		var index := panels.find(panel)
		var glide := glides[panel]
		var target := Vector2.ZERO
		var nearness := 1.0
		if panel == follow_panel:
			nearness = _nearness(index)
			var away := _shortest(_in_view(index, follow_anchor) - _from_view(index))
			target = glide.turn + away
			if absf(away.x) > FOLLOW_REST.x or absf(away.y) > FOLLOW_REST.y:
				glide.moving = true
		else:
			glide.turn = _shortest(glide.turn)
		var approaching := not is_equal_approx(glide.nearness, nearness)
		if not glide.moving and not approaching:
			continue
		glide.nearness = lerpf(glide.nearness, nearness, 1.0 - exp(-seconds * 8.0))
		if absf(glide.nearness - nearness) < 0.002:
			glide.nearness = nearness
		if glide.moving:
			_glide(glide, target, seconds)
			if (target - glide.turn).length() < 0.15 and glide.speed.length() < 0.5:
				glide.moving = false
				glide.speed = Vector2.ZERO
		if panel != follow_panel and not glide.moving and glide.nearness == 1.0:
			glides.erase(panel)
		_apply_layout(index)


static func _glide(glide: Glide, target: Vector2, seconds: float) -> void:
	# Critically damped spring: it starts and stops softly and does not overshoot.
	var strength := 2.0 / FOLLOW_SECONDS
	var step := strength * seconds
	var fade := 1.0 / (1.0 + step + 0.48 * step * step + 0.235 * step * step * step)
	var offset := glide.turn - target
	var push := (glide.speed + strength * offset) * seconds
	glide.speed = (glide.speed - strength * push) * fade
	glide.turn = target + (offset + push) * fade


static func _shortest(degrees: Vector2) -> Vector2:
	return Vector2(wrapf(degrees.x, -180.0, 180.0), degrees.y)


func view_angles(view: Basis) -> Vector2:
	var forward := -view.z.normalized()
	# Straight up or down has no heading. Keep the last one.
	var heading := follow_view.x if absf(forward.y) > 0.97 else rad_to_deg(atan2(forward.x, -forward.z))
	return Vector2(heading, rad_to_deg(asin(clampf(forward.y, -1.0, 1.0))))


func _from_view(index: int) -> Vector2:
	return _shortest(_place(index) + glides[panels[index]].turn - follow_view)


func _in_view(index: int, offset: Vector2) -> Vector2:
	var half := tan(deg_to_rad(camera.fov / 2.0))
	var window := layouts[index][3] / layouts[index][2] / 2.0
	var room := Vector2(rad_to_deg(atan(half) - atan(PANEL_WIDTH * window)),
		rad_to_deg(atan(half * 9.0 / 16.0) - atan(PANEL_HEIGHT * window)))
	var top := room.y - FOLLOW_MARGIN.x
	var bottom := FOLLOW_MARGIN.y - room.y
	return Vector2(clampf(offset.x, -room.x, room.x) if room.x > 0.0 else 0.0,
		clampf(offset.y, bottom, top) if bottom < top else (bottom + top) / 2.0)


func _nearness(index: int) -> float:
	# Bring it in front of the windows it passes. The size in view stays the same.
	var nearest: float = layouts[index][2]
	for other in range(panels.size()):
		if panels[other].visible:
			nearest = minf(nearest, layouts[other][2])
	return 0.75 * nearest / layouts[index][2]


func _place(index: int) -> Vector2:
	var slot := layout_slots[index]
	var column := slot % 7
	var row := floori(slot / 7.0)
	return Vector2(ceili(column / 2.0) * (-1 if column % 2 == 1 else 1) * spacing + layouts[index][0],
		ceili(row / 2.0) * (1 if row % 2 == 1 else -1) * 23.0 + layouts[index][1])


func _apply_layout(index: int) -> void:
	var values := layouts[index]
	var panel := panels[index]
	var glide: Glide = glides.get(panel)
	var direction := _place(index) + (glide.turn if glide != null else Vector2.ZERO)
	var nearness := glide.nearness if glide != null else 1.0
	var azimuth := deg_to_rad(direction.x)
	var elevation := deg_to_rad(clampf(direction.y, -86.0, 86.0))
	panel.position = Vector3(sin(azimuth) * cos(elevation), sin(elevation), -cos(azimuth) * cos(elevation)) * values[2] * nearness
	panel.scale = Vector3.ONE
	panel.look_at(Vector3.ZERO, Vector3.UP, true)
	panel.rotate_object_local(Vector3.UP, deg_to_rad(values[4]))
	panel.rotate_object_local(Vector3.RIGHT, deg_to_rad(values[5]))
	panel.rotate_object_local(Vector3.BACK, deg_to_rad(values[6]))
	panel.scale = Vector3.ONE * values[3] * nearness


func set_panel_texture(index: int, texture: Texture2D) -> void:
	assert(index >= 0 and index < materials.size())
	materials[index].albedo_texture = texture
	materials[index].albedo_color = Color.WHITE if texture != null else Color("#192332")


# Adapters should supply a normalized Godot-space head orientation, Y up and -Z forward.
func set_head_pose(pose: Quaternion) -> void:
	latest_pose = pose.normalized()
	camera.quaternion = (reference_pose.inverse() * latest_pose).normalized()


func recenter() -> void:
	# The world turns under the user. The following window stays put in view.
	keep_view = true
	reference_pose = latest_pose
	set_head_pose(latest_pose)


func panel_at(pixel: Vector2) -> int:
	return int(panel_hit(pixel).z)


func panel_hit(pixel: Vector2, view: Camera3D = camera) -> Vector3:
	var closest := INF
	var picked := Vector3(0, 0, -1)
	for index in range(panels.size()):
		var candidate := panel_coordinates(pixel, view, index)
		if candidate.z < 0 or candidate.x < 0 or candidate.x > 1 or candidate.y < 0 or candidate.y > 1:
			continue
		var local := Vector3((candidate.x - 0.5) * PANEL_WIDTH, (0.5 - candidate.y) * PANEL_HEIGHT, 0)
		var distance := panels[index].to_global(local).distance_squared_to(view.global_position)
		if distance < closest:
			picked = candidate
			closest = distance
	return picked


func panel_coordinates(pixel: Vector2, view: Camera3D, index: int) -> Vector3:
	if index < 0 or index >= panels.size() or not panels[index].visible:
		return Vector3(0, 0, -1)
	var panel := panels[index]
	var plane := Plane(panel.global_basis.z.normalized(), panel.global_position)
	var point: Variant = plane.intersects_ray(view.project_ray_origin(pixel), view.project_ray_normal(pixel))
	if point == null:
		return Vector3(0, 0, -1)
	var local := panel.to_local(point)
	return Vector3(local.x / PANEL_WIDTH + 0.5, 0.5 - local.y / PANEL_HEIGHT, index)
