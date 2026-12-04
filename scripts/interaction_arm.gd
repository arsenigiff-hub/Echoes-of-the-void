extends "res://scripts/intro_arm.gd"
## The hardware frame sits inside a real grasp, never at an extended fingertip.
## Introductory pointing retains its original controller and animation.
static var _authored: Dictionary = {}
var _side := "right"
var grip_pose := ""
var wrist_flexion := 0.0
var elbow_position := Vector3.ZERO
var contact_error := 0.0
var contact_amount := 0.0
var _contact_local := Vector3.ZERO

func configure(model: PackedScene) -> void:
	super.configure(model)
	_side = "left" if name.begins_with("Left") else "right"
	if _authored.is_empty():
		_authored = JSON.parse_string(FileAccess.get_file_as_string("res://assetss/intro/hands/interaction_poses.json"))

func _grasp_pose(kind: String, closure: float) -> Dictionary:
	set_gesture(0.0)
	var data: Dictionary = _authored.sides[_side][kind]
	for key: String in data.rotations:
		var index := skeleton.find_bone(key)
		var values: Array = data.rotations[key]
		var delta := Quaternion(values[0], values[1], values[2], values[3])
		var rest := skeleton.get_bone_rest(index).basis.get_rotation_quaternion()
		var relaxed := skeleton.get_bone_pose_rotation(index)
		skeleton.set_bone_pose_rotation(index, relaxed.slerp(rest * delta, closure))
	grip_pose = kind
	return data

func _rest(camera: Camera3D) -> Transform3D:
	var side := -1.0 if _side == "left" else 1.0
	return Transform3D(camera.global_basis * Basis.from_euler(Vector3(0.35, -0.05 * side, -0.15 * side)), camera.global_transform * Vector3(0.22 * side, -0.43, -0.14))

func place_grip(frame: Transform3D, kind: String, amount: float, camera: Camera3D, closure := 1.0, carrying := false) -> void:
	contact_amount = amount
	var data := _grasp_pose(kind, clampf(closure * (1.0 if carrying else amount), 0, 1))
	var point: Array = data.grip_origin
	_contact_local = Vector3(point[0], point[1], point[2])
	var socket := Transform3D(Basis(Vector3.RIGHT, float(data.grip_tilt)), _contact_local)
	var goal := frame * socket.affine_inverse()
	global_transform = _rest(camera).interpolate_with(goal, amount)
	_solve(camera)
	var hand := skeleton.get_bone_global_pose(limb_bones[2])
	var actual := skeleton.to_global(hand * limb_rest[2].affine_inverse() * _contact_local)
	contact_error = actual.distance_to(frame.origin) if amount > 0.999 else 0.0

func grip_frame_world() -> Transform3D:
	var data: Dictionary = _authored.sides[_side].get(grip_pose, {})
	if data.is_empty(): return global_transform
	skeleton.force_update_all_bone_transforms()
	var socket := Transform3D(Basis(Vector3.RIGHT, float(data.grip_tilt)), _contact_local)
	return skeleton.global_transform * skeleton.get_bone_global_pose(limb_bones[2]) * limb_rest[2].affine_inverse() * socket

func place_press(target: Vector3, normal: Vector3, amount: float, camera: Camera3D) -> void:
	contact_amount = amount
	set_gesture(1.0, 0.55)
	grip_pose = "press"
	skeleton.force_update_all_bone_transforms()
	var local_tip := global_transform.affine_inverse() * fingertip()
	var direction := (-normal.normalized() * 0.15 - camera.global_basis.z * 0.85).normalized()
	var rotation := Basis.looking_at(direction, camera.global_basis.y)
	var goal := Transform3D(rotation, target - rotation * local_tip)
	global_transform = _rest(camera).interpolate_with(goal, amount)
	_solve(camera)
	contact_error = fingertip().distance_to(target) if amount > 0.999 else 0.0

func place_palm(frame: Transform3D, amount: float, camera: Camera3D) -> void:
	# A broad cover is pushed with open fingers, not enclosed by the knob grasp.
	contact_amount = amount
	set_gesture(0.0)
	grip_pose = "palm"
	_contact_local = Vector3(0.0, -0.043, -0.075)
	var rotation := Basis(frame.basis.x, frame.basis.z, -frame.basis.y)
	var goal := Transform3D(rotation, frame.origin - rotation * _contact_local)
	global_transform = _rest(camera).interpolate_with(goal, amount)
	# Clear the curved rim while the fingers rotate into the pushing pose.
	global_position += frame.basis.z * sin(PI * amount) * 0.08
	_solve(camera)
	var hand := skeleton.get_bone_global_pose(limb_bones[2])
	var actual := skeleton.to_global(hand * limb_rest[2].affine_inverse() * _contact_local)
	contact_error = actual.distance_to(frame.origin) if amount > 0.999 else 0.0

func _axes(direction: Vector3, dorsal: Vector3) -> Basis:
	var y := direction.normalized()
	var z := dorsal - y * dorsal.dot(y)
	if z.length_squared() < 0.0001: z = Vector3.RIGHT - y * y.x
	z = z.normalized()
	var x := y.cross(z).normalized()
	return Basis(x, y, x.cross(y).normalized())

func _solve(camera: Camera3D) -> void:
	var side := -1.0 if _side == "left" else 1.0
	# Looking down does not rotate the torso or push the shoulder behind the eyes.
	var back := camera.global_basis.z.slide(Vector3.UP).normalized()
	var shoulder := camera.global_position + camera.global_basis.x * (0.20 * side) - Vector3.UP * 0.25 + back * 0.03
	var start := skeleton.to_local(shoulder)
	var wrist := limb_rest[2].origin
	var distance := start.distance_to(wrist)
	var axis := (wrist - start).normalized()
	var reach := clampf(distance, absf(limb_lengths.x - limb_lengths.y) + 0.006, limb_lengths.x + limb_lengths.y - 0.006)
	reach_error = absf(distance - reach)
	wrist = start + axis * reach
	var forward := limb_rest[2].basis.y.normalized()
	var natural := wrist - forward * 0.28 - start
	var low := skeleton.to_local(camera.global_transform * Vector3(0.43 * side, -0.60, 0.10)) - start
	natural = natural - axis * natural.dot(axis)
	low = low - axis * low.dot(axis)
	var pole := low.normalized().lerp(natural.normalized(), 0.82).normalized()
	var along := (limb_lengths.x * limb_lengths.x + reach * reach - limb_lengths.y * limb_lengths.y) / (2.0 * reach)
	var elbow := start + axis * along + pole * sqrt(maxf(0, limb_lengths.x * limb_lengths.x - along * along))
	var dorsal := limb_rest[2].basis.z.normalized()
	var upper := Transform3D(_axes(elbow - start, dorsal), start)
	var lower := Transform3D(_axes(wrist - elbow, dorsal), elbow)
	var hand := Transform3D(limb_rest[2].basis, wrist)
	var poses: Array[Transform3D] = [upper, upper.affine_inverse() * lower, lower.affine_inverse() * hand]
	for i in 3:
		skeleton.set_bone_pose_position(limb_bones[i], poses[i].origin)
		skeleton.set_bone_pose_rotation(limb_bones[i], poses[i].basis.get_rotation_quaternion())
		skeleton.set_bone_pose_scale(limb_bones[i], Vector3.ONE)
	skeleton.force_update_all_bone_transforms()
	elbow_position = skeleton.to_global(elbow)
	wrist_flexion = rad_to_deg(acos(clampf((wrist - elbow).normalized().dot(forward), -1, 1)))
