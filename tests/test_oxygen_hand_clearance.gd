extends SceneTree
## Check the deformed anatomical skin against the actual native cover triangles.
var failures: Array[String] = []
func _initialize() -> void: run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)
func crosses_cover(mesh: MeshInstance3D, skeleton: Skeleton3D, cover: MeshInstance3D) -> bool:
	var skin: Skin=mesh.skin
	var matrices: Array[Transform3D]=[]
	for bind in skin.get_bind_count():
		var bone:=skeleton.find_bone(skin.get_bind_name(bind))
		matrices.append(cover.global_transform.affine_inverse()*skeleton.global_transform*skeleton.get_bone_global_pose(bone)*skin.get_bind_pose(bind))
	var triangles:=cover.mesh.generate_triangle_mesh()
	for surface in mesh.mesh.get_surface_count():
		var arrays:=mesh.mesh.surface_get_arrays(surface)
		var original: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		var weights: PackedFloat32Array=arrays[Mesh.ARRAY_WEIGHTS]
		var bones: PackedInt32Array=arrays[Mesh.ARRAY_BONES]
		var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
		var vertices:=PackedVector3Array()
		vertices.resize(original.size())
		var stride:=weights.size()/original.size()
		for vertex in original.size():
			var deformed:=Vector3.ZERO
			for influence in stride:
				var offset:=vertex*stride+influence
				if weights[offset]>.0001: deformed+=(matrices[bones[offset]]*original[vertex])*weights[offset]
			vertices[vertex]=deformed
		for triangle in range(0,indices.size(),3):
			for edge in 3:
				var a:=vertices[indices[triangle+edge]]
				var b:=vertices[indices[triangle+(edge+1)%3]]
				if a.distance_squared_to(b)>.00000001 and not triangles.intersect_segment(a,b).is_empty(): return true
	return false
func run() -> void:
	var ship: Node3D=load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene=ship
	ship.set_powered(true)
	var oxygen: Node3D=ship.get_node("StoryProgression/OxygenRepair")
	var player: Player=ship.get_node("Player")
	player.set_process(false)
	player.set_physics_process(false)
	player.is_interacting=true
	player.camera_position_managed=true
	oxygen.set_process(false)
	oxygen.set("_gesture","palm")
	oxygen.set("_hand_anchor",oxygen.door_grip)
	oxygen.set("_hand_amount",1.0)
	oxygen.set("_follow",true)
	var arm: Node3D=oxygen.get("_hand")
	arm.show()
	var skeleton: Skeleton3D=arm.get("skeleton")
	var mesh: MeshInstance3D=arm.find_children("*","MeshInstance3D",true,false)[0]
	var cover: MeshInstance3D=oxygen.door.find_children("*","MeshInstance3D",true,false)[0]
	for i in 5:
		oxygen.door.rotation.y=oxygen.CLOSED_ANGLE*float(i)/4.0
		oxygen.call("_update_hand")
		skeleton.force_update_all_bone_transforms()
		check(not crosses_cover(mesh,skeleton,cover),"anatomical hand crosses the native cover at phase "+str(i))
		check(float(arm.get("wrist_flexion"))<55.0 and float(arm.get("reach_error"))<.003,"cover push requires an invalid arm pose")
	for angle in [0.0,float(oxygen.CLOSED_ANGLE)]:
		oxygen.door.rotation.y=angle
		for amount in [.25,.5,.75,.9375]:
			oxygen.set("_hand_amount",amount)
			oxygen.call("_update_hand")
			skeleton.force_update_all_bone_transforms()
			check(not crosses_cover(mesh,skeleton,cover),"the approaching/retracting palm crosses the curved cover")
	ship.queue_free()
	for i in 5: await process_frame
	for issue in failures: push_error(issue)
	print("OXYGEN_HAND_CLEARANCE ","OK" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)
