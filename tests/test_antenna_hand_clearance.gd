extends SceneTree
## Deform the actual hand skin, then intersect its edges with authored hardware.
const OUT := "res://.codex_qa/antenna_hands_20261207/"
var failures: Array[String] = []
var samples := 0
var collisions := []
var max_wrist := 0.0
var sources := []
var hardware_meshes := []
var triangles := {}
func _initialize(): run.call_deferred()
func check(ok: bool, message: String):
	if not ok and not failures.has(message): failures.append(message)
func prepare_skin(arm: Node3D):
	var skeleton: Skeleton3D = arm.skeleton
	for mesh: MeshInstance3D in arm.find_children("*","MeshInstance3D",true,false):
		if mesh.skin == null: continue
		var bindings := []
		for i in mesh.skin.get_bind_count():
			bindings.append({"bone":skeleton.find_bone(mesh.skin.get_bind_name(i)),"rest":mesh.skin.get_bind_pose(i)})
		for i in mesh.mesh.get_surface_count():
			var a := mesh.mesh.surface_get_arrays(i)
			var vertices: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var stride := int(weights.size()/vertices.size())
			var selected := []
			var owners := []
			for v in vertices.size():
				var sum := 0.0
				var largest := -1.0
				var owner := ""
				for j in stride:
					var offset := v*stride+j
					var name := skeleton.get_bone_name(bindings[bones[offset]].bone)
					if name not in ["UpperArm","Forearm"]: sum += weights[offset]
					if weights[offset]>largest: largest=weights[offset];owner=name
				selected.append(sum>0.5)
				owners.append(owner)
			var edges := PackedInt32Array()
			var seen := {}
			for t in range(0,indices.size(),3):
				for e in 3:
					var x := indices[t+e]
					var y := indices[t+(e+1)%3]
					var key := Vector2i(mini(x,y),maxi(x,y))
					if selected[x] and selected[y] and not seen.has(key):
						seen[key]=true
						edges.append(x);edges.append(y)
			if not edges.is_empty(): sources.append({"bindings":bindings,"vertices":vertices,"weights":weights,"bones":bones,"stride":stride,"edges":edges,"owners":owners})
func intersections(arm: Node3D) -> Array:
	var hits := []
	var skeleton: Skeleton3D = arm.skeleton
	skeleton.force_update_all_bone_transforms()
	for source in sources:
		var matrices := []
		for binding in source.bindings:
			matrices.append(skeleton.global_transform*skeleton.get_bone_global_pose(binding.bone)*binding.rest)
		var vertices := PackedVector3Array()
		vertices.resize(source.vertices.size())
		for v in vertices.size():
			var point := Vector3.ZERO
			for j in source.stride:
				var offset: int = v*source.stride+j
				if source.weights[offset]>.0001: point += (matrices[source.bones[offset]]*source.vertices[v])*source.weights[offset]
			vertices[v]=point
		var skin_bounds := AABB(vertices[source.edges[0]],Vector3.ZERO)
		for vertex in source.edges: skin_bounds=skin_bounds.expand(vertices[vertex])
		for mesh: MeshInstance3D in hardware_meshes:
			if not skin_bounds.intersects(mesh.global_transform*mesh.get_aabb().grow(.0001)): continue
			var inverse := mesh.global_transform.affine_inverse()
			var bounds := mesh.get_aabb().grow(.0001)
			var local_vertices: PackedVector3Array = inverse*vertices
			for e in range(0,source.edges.size(),2):
				var x := local_vertices[source.edges[e]]
				var y := local_vertices[source.edges[e+1]]
				if not bounds.intersects_segment(x,y): continue
				if x.distance_squared_to(y)>1e-10 and not triangles[mesh.get_instance_id()].intersect_segment(x,y).is_empty():
					hits.append(str(mesh.name)+":"+source.owners[source.edges[e]]);break
	return hits
func run():
	root.get_node("ProfileDB").set("active_profile_id",0)
	var ship=load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene=ship
	for i in 4: await process_frame
	for n in ship.find_children("*","Node",true,false):
		n.set_process(false);n.set_physics_process(false)
	ship.set_process(false)
	var a=ship.get_node("AntennaRepair")
	var camera: Camera3D=ship.get_node("Player").camera
	a.hand.show()
	prepare_skin(a.hand)
	check(not sources.is_empty(),"no hand skin edges were selected for intersection testing")
	for mesh: MeshInstance3D in a.model.find_children("*","MeshInstance3D",true,false):
		if mesh.mesh == null: continue
		hardware_meshes.append(mesh)
		triangles[mesh.get_instance_id()]=mesh.mesh.generate_triangle_mesh()
	for action in ["cover","connector"]:
		a.set("_action",action)
		for i in 9:
			var progress:=float(i)/8
			a.cover=progress if action=="cover" else 1.0
			a.connector=progress if action=="connector" else 0.0
			a.call("_sync_art")
			camera.global_transform=a.call("_view_at_contact")
			check(absf(a.model.to_local(camera.global_position).x)<.0001,"service camera moves to the side")
			for amount in [.25,.5,.75,1.0]:
				a.set("_hand_amount",amount)
				a.call("_update_hand")
				var hits := intersections(a.hand)
				samples+=1
				if not hits.is_empty(): collisions.append({"action":action,"progress":progress,"amount":amount,"meshes":hits})
				if amount==1.0:
					max_wrist=maxf(max_wrist,a.hand.wrist_flexion)
					check(a.hand.contact_error<.004,"service grip loses contact")
					check(a.hand.reach_error<.003,"service grip is outside arm reach")
			await process_frame
	check(max_wrist<35.0,"service wrist exceeds 35 degrees")
	check(collisions.is_empty(),"hand skin intersects antenna hardware")
	DirAccess.make_dir_recursive_absolute(OUT)
	var report={"pass":failures.is_empty(),"failures":failures,"samples":samples,"max_wrist":max_wrist,"collisions":collisions}
	FileAccess.open(OUT+"clearance.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("ANTENNA_HAND_CLEARANCE ",JSON.stringify(report))
	sources.clear();hardware_meshes.clear();triangles.clear()
	ship.queue_free()
	for i in 4: await process_frame
	quit(0 if failures.is_empty() else 1)
