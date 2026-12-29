extends Node
## Render the workspace through OpenXR while keeping the desktop viewport independent.

signal changed(active: bool, message: String)
signal recentered

const VrControls = preload("res://xr/vr_controls.gd")
const HOLD_SECONDS := 0.7
var active := false
var interface: OpenXRInterface
var viewport: SubViewport
var origin: XROrigin3D
var controls: VrControls
var adapter: Node
var controllers: Array[XRController3D] = []
var held := [0.0, 0.0]
var yaw := Basis.IDENTITY
var wants_recenter := true
var recenter_frames := 0
var first_pose_deadline := 0
var desktop_vsync := -1


func _ready() -> void:
	process_priority = 100
	set_process(false)


func start(world: World3D) -> void:
	interface = XRServer.find_interface("OpenXR") as OpenXRInterface
	if DisplayServer.get_name() == "headless" or interface == null or (not interface.is_initialized() and not interface.initialize()):
		changed.emit(false, "OpenXR is unavailable. Check that your headset and OpenXR runtime are running.")
		return

	# WiVRn applies the Quest system-button recenter to LOCAL tracking space.
	if interface.supports_play_area_mode(XRInterface.XR_PLAY_AREA_SITTING):
		interface.set_play_area_mode(XRInterface.XR_PLAY_AREA_SITTING)

	viewport = SubViewport.new()
	viewport.world_3d = world
	var size := Vector2i(interface.get_render_target_size())
	if size.x > 0 and size.y > 0:
		viewport.size = size
	add_child(viewport)
	origin = XROrigin3D.new()
	viewport.add_child(origin)
	var camera := XRCamera3D.new()
	origin.add_child(camera)
	camera.current = true
	if is_instance_valid(adapter):
		controls = VrControls.new()
		viewport.add_child(controls)
		controls.setup(camera, world, origin, adapter)
	for hand in ["left_hand", "right_hand"]:
		var controller := XRController3D.new()
		controller.tracker = hand
		origin.add_child(controller)
		controllers.append(controller)

	interface.pose_recentered.connect(recenter)
	interface.session_stopping.connect(_session_lost, CONNECT_DEFERRED)
	interface.session_loss_pending.connect(_session_lost, CONNECT_DEFERRED)
	interface.instance_exiting.connect(_session_lost, CONNECT_DEFERRED)
	viewport.use_xr = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	active = true
	held = [0.0, 0.0]
	yaw = Basis.IDENTITY
	wants_recenter = true
	recenter_frames = 0
	first_pose_deadline = Time.get_ticks_msec() + 15000
	set_process(true)
	changed.emit(true, "Waiting for headset tracking…")


func stop(message: String = "") -> void:
	if not active:
		return
	active = false
	if desktop_vsync >= 0:
		DisplayServer.window_set_vsync_mode(desktop_vsync as DisplayServer.VSyncMode)
		desktop_vsync = -1
	if is_instance_valid(controls):
		controls.cancel_input()
	set_process(false)
	interface.pose_recentered.disconnect(recenter)
	interface.session_stopping.disconnect(_session_lost)
	interface.session_loss_pending.disconnect(_session_lost)
	interface.instance_exiting.disconnect(_session_lost)
	viewport.use_xr = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	remove_child(viewport)
	viewport.queue_free()
	controllers.clear()
	controls = null
	XRServer.world_origin = Transform3D.IDENTITY
	changed.emit(false, message)


func _session_lost() -> void:
	stop("OpenXR session ended. Returned to desktop mode.")


func head_basis() -> Basis:
	return controls.headset.global_basis if is_instance_valid(controls) else Basis.IDENTITY


func recenter() -> void:
	wants_recenter = true
	# The runtime can announce a new reference space before updating the head pose.
	recenter_frames = 1


func _process(delta: float) -> void:
	if not interface.is_initialized():
		_session_lost()
		return
	var tracker := XRServer.get_tracker("head") as XRPositionalTracker
	var pose := tracker.get_pose("default") if tracker != null else null
	if pose == null or not pose.has_tracking_data:
		if first_pose_deadline > 0 and Time.get_ticks_msec() >= first_pose_deadline:
			stop("Headset tracking did not start. Returned to desktop mode.")
		return
	if first_pose_deadline > 0:
		first_pose_deadline = 0
		# The headset sets the pace now. A 60 Hz monitor must not hold it back.
		desktop_vsync = DisplayServer.window_get_vsync_mode()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		changed.emit(true, "VR active · Hold A or X to recenter.")
	var head := pose.get_adjusted_transform()
	for i in range(controllers.size()):
		var previous: float = held[i]
		held[i] = previous + delta if controllers[i].is_button_pressed("ax_button") else 0.0
		if previous < HOLD_SECONDS and held[i] >= HOLD_SECONDS:
			wants_recenter = true

	var turned := recenter_frames == 0 and wants_recenter
	if recenter_frames > 0:
		recenter_frames -= 1
	elif wants_recenter:
		yaw = recentered_yaw(head.basis, yaw)
		wants_recenter = false
	var correction := rotation_only_origin(head.origin, yaw)
	origin.transform = correction
	XRServer.world_origin = correction
	if turned:
		recentered.emit()


static func recentered_yaw(head: Basis, previous: Basis) -> Basis:
	var forward := -head.z
	var heading := Vector2(forward.x, -forward.z)
	if heading.length_squared() < 0.0001:
		return previous
	return Basis(Vector3.UP, atan2(heading.x, heading.y))


static func rotation_only_origin(head_position: Vector3, correction: Basis) -> Transform3D:
	# Shift both eyes together, preserving the per-eye transforms supplied by OpenXR.
	return Transform3D(correction, -(correction * head_position))
