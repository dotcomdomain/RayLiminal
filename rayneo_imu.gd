extends RefCounted
## GT-series USB wire format and gravity-aided orientation shared by native hosts.

const GT := 0x40
const GT_MAX := 0x41
const SAMPLE := 0x65
const RESPONSE := 0xc8

var board := 0
var buffer := PackedByteArray()
var orientation := Quaternion.IDENTITY
var last_tick := -1
var leveled := false
var bias := Vector3.ZERO


func reset() -> void:
	board = 0
	buffer.clear()
	reset_motion()


func reset_motion() -> void:
	orientation = Quaternion.IDENTITY
	last_tick = -1
	leveled = false
	bias = Vector3.ZERO


func append(bytes: PackedByteArray) -> void:
	if buffer.size() + bytes.size() > 32768:
		buffer.clear()
	buffer.append_array(bytes)


func frames() -> Array[PackedByteArray]:
	var result: Array[PackedByteArray] = []
	var cursor := 0
	while cursor + 3 <= buffer.size():
		var size := buffer[cursor + 2]
		var type := buffer[cursor + 1]
		if buffer[cursor] != 0x99 or not (
				(type == SAMPLE and size >= 56 and size <= 64)
				or (type == RESPONSE and size >= 9 and size <= 64)):
			cursor += 1
			continue
		if cursor + size > buffer.size():
			break
		result.append(buffer.slice(cursor, cursor + size))
		cursor += size
	buffer = buffer.slice(cursor)
	return result


func update(frame: PackedByteArray) -> Variant:
	var accel := axes(Vector3(frame.decode_float(4), frame.decode_float(8), frame.decode_float(12)))
	var rate := axes(Vector3(frame.decode_float(16), frame.decode_float(20), frame.decode_float(24))) * (PI / 180.0)
	if not accel.is_finite() or not rate.is_finite() or accel.length() > 250.0 or rate.length() > 80.0:
		return null
	var tick := frame.decode_u32(40)
	if tick == last_tick:
		return null
	var elapsed := 0.0 if last_tick < 0 else float((tick - last_tick) & 0xffffffff) * 0.0001
	last_tick = tick
	# Avoid integrating across a dropped burst or a device clock restart.
	var dt := elapsed if elapsed <= 0.1 else 0.0
	var gravity := accel.length()
	if absf(gravity - 9.81) < 1.25:
		var measured_up := accel / gravity
		if not leveled:
			orientation = Quaternion(measured_up, Vector3.UP)
			leveled = true
		if rate.length() < 0.18:
			bias = bias.lerp(rate, dt * 0.5)
		var predicted_up := orientation.inverse() * Vector3.UP
		rate += measured_up.cross(predicted_up) * 1.5
	if not leveled:
		return null
	rate -= bias
	var speed := rate.length()
	if speed > 0.00001 and dt > 0.0:
		orientation = (orientation * Quaternion(rate / speed, speed * dt)).normalized()
	return orientation


func axes(raw: Vector3) -> Vector3:
	# Combine the upstream sensor-to-fusion and board-specific NWU mappings
	# with the same NWU-to-Godot basis used by the Linux OpenTrack receiver.
	if board == GT_MAX:
		return Vector3(-raw.z, raw.y, raw.x)
	return Vector3(-raw.x, raw.z, raw.y)
