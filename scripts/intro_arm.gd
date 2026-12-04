extends Node3D
## Anatomical hand skeleton; the fingertip is placed on the actual moving control.

var skeleton: Skeleton3D
var finger_bones: Dictionary = {}
var tip_index := -1
var pointing := 0.0
var limb_bones: Array[int] = []
var limb_rest: Array[Transform3D] = []
var limb_lengths := Vector2.ZERO
var reach_error := 0.0

func configure(model: PackedScene) -> void:
	var visual := model.instantiate()
	add_child(visual)
	skeleton = visual.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for i in skeleton.get_bone_count():
		finger_bones[skeleton.get_bone_name(i)] = i
	tip_index = skeleton.find_bone("IndexTip")
	for bone_name in ["UpperArm", "Forearm", "Hand"]:
		var index := skeleton.find_bone(bone_name)
		limb_bones.append(index)
		limb_rest.append(skeleton.get_bone_global_rest(index))
	limb_lengths = Vector2(limb_rest[0].origin.distance_to(limb_rest[1].origin), limb_rest[1].origin.distance_to(limb_rest[2].origin))
	for mesh: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var authored := mesh.get_active_material(surface) as BaseMaterial3D
			if authored:
				authored.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				authored.metallic_specular = 0.0
	set_gesture(0)

func set_gesture(amount: float, curl := 0.24) -> void:
	pointing = clampf(amount, 0, 1)
	for bone in limb_bones:
		skeleton.reset_bone_pose(bone)
	for finger: String in ["Index", "Middle", "Ring", "Little", "Thumb"]:
		for joint in range(1, 4):
			var key := finger + str(joint)
			if not finger_bones.has(key):
				continue
			var angle := 0.06 + float(joint - 1) * 0.02
			if finger == "Index":
				angle = lerpf(angle, 0.025, pointing)
			elif finger == "Thumb":
				angle = lerpf(0.015, 0.04, pointing)
			else:
				angle = lerpf(angle, curl + float(joint - 1) * 0.04, pointing)
			var bone: int = finger_bones[key]
			var rest_rotation := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
			skeleton.set_bone_pose_rotation(bone, rest_rotation * Quaternion(Vector3.RIGHT, -angle))

func set_grip(amount: float) -> void:
	set_gesture(0.0)
	for finger: String in ["Index", "Middle", "Ring", "Little", "Thumb"]:
		for joint in range(1, 4):
			var key := finger + str(joint)
			if not finger_bones.has(key): continue
			var angle := amount * (0.65 if finger == "Thumb" else 1.0) + float(joint - 1) * 0.06
			var bone: int = finger_bones[key]
			var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
			skeleton.set_bone_pose_rotation(bone, rest * Quaternion(Vector3.RIGHT, -angle))

func fingertip() -> Vector3:
	skeleton.force_update_all_bone_transforms()
	return skeleton.to_global(skeleton.get_bone_global_pose(tip_index).origin)

func place_fingertip(target: Vector3, hand_basis: Basis) -> void:
	basis = hand_basis
	global_position += target - fingertip()

func attach_shoulder(shoulder: Vector3) -> void:
	var start := skeleton.to_local(shoulder)
	var goal := limb_rest[2].origin
	var distance := start.distance_to(goal)
	var direction := (goal - start).normalized()
	var reach := clampf(distance, absf(limb_lengths.x - limb_lengths.y) + 0.006, limb_lengths.x + limb_lengths.y - 0.006)
	reach_error = absf(distance - reach)
	goal = start + direction * reach
	var side := -1.0 if name.begins_with("Left") else 1.0
	var pole := skeleton.global_basis.inverse() * Vector3(side * 0.7, -0.7, 0.1)
	pole = (pole - direction * pole.dot(direction)).normalized()
	var along := (limb_lengths.x * limb_lengths.x + reach * reach - limb_lengths.y * limb_lengths.y) / (2.0 * reach)
	var elbow := start + direction * along + pole * sqrt(maxf(0, limb_lengths.x * limb_lengths.x - along * along))
	var upper_direction := (limb_rest[1].origin - limb_rest[0].origin).normalized()
	var lower_direction := (limb_rest[2].origin - limb_rest[1].origin).normalized()
	var upper := Transform3D(Basis(Quaternion(upper_direction, (elbow - start).normalized())) * limb_rest[0].basis, start)
	var lower := Transform3D(Basis(Quaternion(lower_direction, (goal - elbow).normalized())) * limb_rest[1].basis, elbow)
	var hand := Transform3D(limb_rest[2].basis, goal)
	var poses: Array[Transform3D] = [upper, upper.affine_inverse() * lower, lower.affine_inverse() * hand]
	for i in 3:
		skeleton.set_bone_pose_position(limb_bones[i], poses[i].origin)
		skeleton.set_bone_pose_rotation(limb_bones[i], poses[i].basis.get_rotation_quaternion())
		skeleton.set_bone_pose_scale(limb_bones[i], Vector3.ONE)
