extends Node3D
## Anatomical hand skeleton; the fingertip is placed on the actual moving control.

var skeleton: Skeleton3D
var finger_bones: Dictionary = {}
var tip_index := -1
var pointing := 0.0
var upper_sleeve: Node3D
var elbow_index := -1

func configure(model: PackedScene) -> void:
	var visual := model.instantiate()
	add_child(visual)
	skeleton = visual.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for i in skeleton.get_bone_count():
		finger_bones[skeleton.get_bone_name(i)] = i
	tip_index = skeleton.find_bone("IndexTip")
	elbow_index = skeleton.find_bone("Forearm")
	upper_sleeve = visual.find_child("UpperSleeve*", true, false) as Node3D
	for mesh: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var authored := mesh.get_active_material(surface) as BaseMaterial3D
			if authored:
				authored.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				authored.metallic_specular = 0.0
	set_gesture(0)

func set_gesture(amount: float) -> void:
	pointing = clampf(amount, 0, 1)
	for finger: String in ["Index", "Middle", "Ring", "Little", "Thumb"]:
		for joint in range(1, 4):
			var key := finger + str(joint)
			if not finger_bones.has(key):
				continue
			var angle := 0.25 + float(joint - 1) * 0.08
			if finger == "Index":
				angle = lerpf(angle, 0.015, pointing)
			elif finger == "Thumb":
				angle = lerpf(0.14, 0.32, pointing)
			else:
				angle = lerpf(angle, 0.64 + float(joint - 1) * 0.09, pointing)
			skeleton.set_bone_pose_rotation(finger_bones[key], Quaternion(Vector3.RIGHT, -angle))

func fingertip() -> Vector3:
	skeleton.force_update_all_bone_transforms()
	return skeleton.to_global(skeleton.get_bone_global_pose(tip_index).origin)

func place_fingertip(target: Vector3, hand_basis: Basis) -> void:
	basis = hand_basis
	global_position += target - fingertip()

func attach_shoulder(shoulder: Vector3) -> void:
	if upper_sleeve == null: return
	skeleton.force_update_all_bone_transforms()
	var elbow := skeleton.to_global(skeleton.get_bone_global_pose(elbow_index).origin)
	upper_sleeve.global_position = elbow
	upper_sleeve.look_at(shoulder, Vector3.UP)
	upper_sleeve.scale = Vector3(1, 1, elbow.distance_to(shoulder))
