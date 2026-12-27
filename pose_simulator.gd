extends RefCounted

const RATES := [60, 118, 120, 250, 500, 1000]

var rate := 120
var elapsed := 0.0
var samples := 0
var pose := Quaternion.IDENTITY


func reset(hz: int) -> void:
	rate = hz
	elapsed = 0.0
	samples = 0
	pose = Quaternion.IDENTITY


func advance(seconds: float) -> int:
	elapsed += maxf(0.0, seconds)
	var due := floori(elapsed * rate + 0.0000001)
	var added := due - samples
	if added > 0:
		samples = due
		# Samples have fixed timestamps. The renderer consumes only the newest one.
		pose = attitude(float(samples) / rate)
	return added


static func attitude(seconds: float) -> Quaternion:
	var phase := seconds * TAU / 8.0
	var yaw := Quaternion(Vector3.UP, deg_to_rad(sin(phase) * 62.0))
	var pitch := Quaternion(Vector3.RIGHT, deg_to_rad(sin(phase * 2.0) * 9.0))
	var roll := Quaternion(Vector3.BACK, deg_to_rad(sin(phase * 3.0) * 6.0))
	return yaw * pitch * roll
