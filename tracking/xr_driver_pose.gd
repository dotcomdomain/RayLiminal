extends RefCounted
## Read the documented XR Linux Driver OpenTrack output, bound to loopback.

const PORT := 4242
const STALE_MS := 1000
const MAX_PACKETS_PER_FRAME := 256

var socket := PacketPeerUDP.new()
var last_pose_ms := -1


func start() -> Error:
	last_pose_ms = -1
	return socket.bind(PORT, "127.0.0.1")


func stop() -> void:
	socket.close()
	last_pose_ms = -1


func poll() -> Variant:
	var latest: Variant = null
	for _index in range(mini(socket.get_available_packet_count(), MAX_PACKETS_PER_FRAME)):
		var packet := socket.get_packet()
		var pose: Variant = decode(packet)
		if pose != null:
			latest = pose
	if latest != null:
		last_pose_ms = Time.get_ticks_msec()
	return latest


func is_live() -> bool:
	return last_pose_ms >= 0 and Time.get_ticks_msec() - last_pose_ms < STALE_MS


static func decode(packet: PackedByteArray) -> Variant:
	# The current writer sends 48 bytes. The documentation also allows a trailing uint32.
	if packet.size() != 48 and packet.size() != 52:
		return null
	var yaw := packet.decode_double(24)
	var pitch := packet.decode_double(32)
	var roll := packet.decode_double(40)
	if not is_finite(yaw) or not is_finite(pitch) or not is_finite(roll):
		return null
	if absf(yaw) > 360.0 or absf(pitch) > 360.0 or absf(roll) > 360.0:
		return null

	# The driver sends NWU angles decomposed Z-Y-X. In Godot, NWU +Z maps to
	# +Y, +Y to -X, and +X to -Z. Keep the driver's multiplication order.
	return (Quaternion(Vector3.UP, deg_to_rad(yaw))
		* Quaternion(Vector3.LEFT, deg_to_rad(pitch))
		* Quaternion(Vector3.FORWARD, deg_to_rad(roll))).normalized()
