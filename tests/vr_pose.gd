extends SceneTree

const Vr = preload("res://xr/vr_session.gd")


func _initialize() -> void:
	var heading := Basis(Vector3.UP, 0.8)
	var tilt := Basis(Vector3.RIGHT, -0.3) * Basis(Vector3.BACK, 0.5)
	var head := Transform3D(heading * tilt, Vector3(1.2, 0.7, -1.5))
	var yaw := Vr.recentered_yaw(head.basis, Basis.IDENTITY)
	var correction := Vr.rotation_only_origin(head.origin, yaw)
	var centered := correction * head
	var left := correction * (head * Transform3D(Basis.IDENTITY, Vector3(-0.032, 0, 0)))
	var right := correction * (head * Transform3D(Basis.IDENTITY, Vector3(0.032, 0, 0)))
	var passed := (
		centered.basis.is_equal_approx(tilt)
		and centered.origin.is_zero_approx()
		and is_equal_approx(left.origin.distance_to(right.origin), 0.064)
		and Vr.recentered_yaw(Basis(Vector3.RIGHT, PI / 2), heading).is_equal_approx(heading)
	)
	print("VR yaw-only recenter, translation cancellation and stereo: ", "passed" if passed else "failed")
	quit(0 if passed else 1)
