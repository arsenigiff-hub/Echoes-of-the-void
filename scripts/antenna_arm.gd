extends "res://scripts/interaction_arm.gd"
## Antenna-only elbow hinge; pronation is carried by the forearm, not a sideways elbow bend.
var _service_poses: Dictionary = {}

func _grasp_pose(kind: String, closure: float) -> Dictionary:
	if kind not in ["cover", "connector"]: return super._grasp_pose(kind,closure)
	if _service_poses.is_empty():
		_service_poses = JSON.parse_string(FileAccess.get_file_as_string("res://data/antenna_hand_poses.json"))
	set_gesture(0.0)
	var data: Dictionary = _service_poses[kind]
	for key: String in data.rotations:
		var index := skeleton.find_bone(key)
		var values: Array = data.rotations[key]
		var target := skeleton.get_bone_rest(index).basis.get_rotation_quaternion() * Quaternion(values[0],values[1],values[2],values[3])
		skeleton.set_bone_pose_rotation(index,skeleton.get_bone_pose_rotation(index).slerp(target,closure))
	grip_pose = kind
	return data

func grip_frame_world() -> Transform3D:
	if not _service_poses.has(grip_pose): return super.grip_frame_world()
	skeleton.force_update_all_bone_transforms()
	return skeleton.global_transform*skeleton.get_bone_global_pose(limb_bones[2])*limb_rest[2].affine_inverse()*Transform3D(Basis.IDENTITY,_contact_local)

func _solve(camera: Camera3D) -> void:
	if str(get_parent().get("_action")) not in ["crank","cover","connector"]:
		super._solve(camera)
		return
	var side := -1.0 if _side == "left" else 1.0
	var service := str(get_parent().get("_action")) in ["cover","connector"]
	var torso_up := camera.global_basis.y if service else Vector3.UP
	var back := camera.global_basis.z if service else camera.global_basis.z.slide(Vector3.UP).normalized()
	var shoulder := camera.global_position + camera.global_basis.x * (0.20 * side) - torso_up * 0.25 + back * 0.03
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
	natural -= axis * natural.dot(axis)
	low -= axis * low.dot(axis)
	var pole := low.normalized().lerp(natural.normalized(), 0.82).normalized()
	var along := (limb_lengths.x * limb_lengths.x + reach * reach - limb_lengths.y * limb_lengths.y) / (2.0 * reach)
	var elbow := start + axis * along + pole * sqrt(maxf(0, limb_lengths.x * limb_lengths.x - along * along))
	var upper_y := (elbow - start).normalized()
	var lower_y := (wrist - elbow).normalized()
	var hinge := upper_y.cross(lower_y).normalized()
	if hinge.length_squared() < 0.5: hinge = limb_rest[2].basis.x.normalized()
	var upper_basis := Basis(hinge, upper_y, hinge.cross(upper_y).normalized())
	var lower_basis := Basis(hinge, lower_y, hinge.cross(lower_y).normalized())
	var relative := (lower_basis.inverse() * limb_rest[2].basis).get_rotation_quaternion()
	var twist := wrapf(2.0 * atan2(relative.y, relative.w), -PI, PI)
	lower_basis = lower_basis * Basis(Vector3.UP, clampf(twist * 0.7, deg_to_rad(-80.0), deg_to_rad(80.0)))
	var upper := Transform3D(upper_basis, start)
	var lower := Transform3D(lower_basis, elbow)
	var hand_pose := Transform3D(limb_rest[2].basis, wrist)
	var poses: Array[Transform3D] = [upper, upper.affine_inverse() * lower, lower.affine_inverse() * hand_pose]
	for i in 3:
		skeleton.set_bone_pose_position(limb_bones[i], poses[i].origin)
		skeleton.set_bone_pose_rotation(limb_bones[i], poses[i].basis.get_rotation_quaternion())
		skeleton.set_bone_pose_scale(limb_bones[i], Vector3.ONE)
	skeleton.force_update_all_bone_transforms()
	elbow_position = skeleton.to_global(elbow)
	wrist_flexion = rad_to_deg(acos(clampf((wrist - elbow).normalized().dot(forward), -1, 1)))
