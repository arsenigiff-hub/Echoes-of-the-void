extends SceneTree
## Exercise actual rays/input, guards, interrupted work, manual deployment and restart.
var ship
var repair
var player: Player
var eva
var failures: Array[String] = []
var cable_samples := 0
func _initialize() -> void:
	run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)
func frames(count: int) -> void:
	for i in count: await physics_frame

func meshes_cross(a: MeshInstance3D, b: MeshInstance3D) -> bool:
	if not (a.global_transform * a.get_aabb()).intersects(b.global_transform * b.get_aabb()):
		return false
	var target := b.mesh.generate_triangle_mesh()
	var transform := b.global_transform.affine_inverse() * a.global_transform
	var faces := a.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		for edge in 3:
			var start := transform * faces[i + edge]
			var end := transform * faces[i + (edge + 1) % 3]
			if start.distance_squared_to(end) > 0.00000001 and not target.intersect_segment(start, end).is_empty():
				return true
	return false

func check_cable_connections() -> void:
	var end: Node3D=repair.get("_cable_end")
	var cable: MeshInstance3D=end.get("cable")
	var boot: MeshInstance3D=end.get("boot")
	var vertices: PackedVector3Array=cable.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var boot_vertices: PackedVector3Array=boot.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var start:=Vector3.ZERO
	var finish:=Vector3.ZERO
	var mouth:=Vector3.ZERO
	for i in 12:
		start+=cable.to_global(vertices[i])/12.0
		finish+=cable.to_global(vertices[vertices.size()-12+i])/12.0
		mouth+=boot.to_global(boot_vertices[boot_vertices.size()-12+i])/12.0
	check(finish.distance_to(mouth)<.006,"A2 wire separates from the plug's cable gland")
	var previous: MeshInstance3D=repair._part(repair.route,"CableSegment2").find_children("*","MeshInstance3D",true,false)[0]
	var previous_ring:=PackedVector3Array()
	var minimum_x:=INF
	for point in previous.mesh.get_faces():
		minimum_x=minf(minimum_x,repair.remote.to_local(previous.to_global(point)).x)
	for point in previous.mesh.get_faces():
		var world:=previous.to_global(point)
		if repair.remote.to_local(world).x<minimum_x+.004 and not previous_ring.has(world):previous_ring.append(world)
	var previous_center:=Vector3.ZERO
	for point in previous_ring:previous_center+=point/previous_ring.size()
	check(start.distance_to(previous_center)<.006,"A2 last span separates from the fixed harness")
	var body: MeshInstance3D=repair.remote_plug.find_children("*Art","MeshInstance3D",true,false)[0]
	check(meshes_cross(boot,body),"A2 strain relief is not seated in the connector body")
	var cabinet: MeshInstance3D=repair.remote.find_child("remote_box*Art",true,false)
	check(not meshes_cross(cable,cabinet),"A2 harness cuts through the cabinet")
	var collision: CollisionShape3D=cable.find_children("*","CollisionShape3D",true,false)[0]
	check((collision.shape as ConcavePolygonShape3D).get_faces()==cable.mesh.get_faces(),"A2 collision lags behind its visible cable")
	for mesh in [cable,boot]:
		var faces: PackedVector3Array=mesh.mesh.get_faces()
		for i in range(0,faces.size(),3):
			check(faces[i].is_finite() and (faces[i+1]-faces[i]).cross(faces[i+2]-faces[i]).length_squared()>1e-14,"A2 cable has invalid or degenerate geometry")
	cable_samples+=1

func check_moving_clearances() -> void:
	var blade_mesh: MeshInstance3D = repair.blade.find_children("*", "MeshInstance3D", true, false)[0]
	var lid_meshes: Array[Node] = repair.cover.find_children("*", "MeshInstance3D", true, false)
	var hatch: Node3D = eva.get("_outer")
	var leaf := hatch.find_child("OuterLeafArt", true, false) as MeshInstance3D
	var beacon_mount: Node3D = repair.beacon.get_parent()
	var beacon_meshes := beacon_mount.find_children("*", "MeshInstance3D", true, false)
	var deck := eva.get_node("LandingPlatform/PlatformDeck") as MeshInstance3D
	repair.cover.rotation_degrees.x = -105
	for i in 11:
		repair.blade.rotation_degrees.y = -68.0 * i / 10.0
		hatch.rotation_degrees.y = 101.0 * i / 10.0
		for mesh: MeshInstance3D in lid_meshes:
			check(not meshes_cross(blade_mesh, mesh), "solar blade crosses the raised service lid during deployment")
		for mesh: MeshInstance3D in beacon_meshes:
			check(not meshes_cross(leaf, mesh), "outer hatch crosses its beacon during opening")
		check(not meshes_cross(leaf, deck), "outer hatch scrapes the landing deck during opening")
	hatch.rotation_degrees.y = 0
	repair._sync_art()

func aim_at(key: String, eye: Vector3) -> void:
	player.global_position = eye - Vector3(0, player.head.position.y, 0)
	var direction: Vector3 = (repair.control_point(key) - eye).normalized()
	player.head.rotation = Vector3(0, atan2(-direction.x, -direction.z), 0)
	player.camera.rotation = Vector3(asin(direction.y), 0, 0)
	await frames(3)
func tap_e() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.pressed = true
	root.push_input(event, true)
	await frames(3)
	await create_timer(0.75).timeout
func press(key: String, eye_override: Variant = null) -> void:
	var point: Vector3 = repair.control_point(key)
	var offset := Vector3(-0.8, 0.65, 0) if key == "cover" and repair.cover_open else Vector3(-1, 0, 0)
	var eye: Vector3 = point + offset if eye_override == null else eye_override
	await aim_at(key, eye)
	var picked: CollisionObject3D = repair._aim_control()
	check(picked != null and picked.get("action_id") == key, "ray cannot reach control " + key + " (picked " + str(picked.get("action_id") if picked else "nothing") + ")")
	await tap_e()
func run() -> void:
	ship = load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene = ship
	await process_frame
	repair = ship.get_node("SolarRepair")
	player = ship.get_node("Player")
	eva = ship.get_node("ShuttleEVA")
	check_moving_clearances()
	check_cable_connections()
	ship.set_powered(true)
	ship._set_eva_audio(true)
	eva.phase = eva.Phase.OUTSIDE
	eva.get("_hull_root").show()
	eva.get("_hull_body").collision_layer = 1 | 64
	player.eva_mode = true
	player.eva_mouse_only = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await frames(3)
	await press("latch0")
	check(not repair.latches[0], "live service block can be opened without isolation")
	await press("isolate")
	check(repair.isolated, "isolator did not open")
	await press("isolate")
	check(not repair.testing and not repair.complete, "unfinished repair passed its self-test")
	await press("latch0")
	await press("latch1")
	await press("cover")
	check(repair.cover_open, "cover did not open")
	await press("burnt")
	await press("source")
	check(repair.dead_removed and repair.source_connected, "reserve line source was not installed")
	var saved: Dictionary = repair.get_repair_state()
	eva._nightmare_reset_inside()
	eva._finish_nightmare()
	await frames(2)
	check(repair.source_connected and repair.dead_removed and not repair.complete, "nightmare erased partial repair")
	repair.restore_repair_state(saved)
	eva.phase = eva.Phase.OUTSIDE
	eva.get("_hull_root").show()
	eva.get("_hull_body").collision_layer = 1 | 64
	player.eva_mode = true
	player.eva_mouse_only = true
	await frames(2)
	for i in 2: await press("clip%d" % i)
	await press("portA2")
	check(not repair.remote_connected, "end connection accepted an unsecured cable")
	check(repair._note.contains("№3") and repair._note.contains("уже подключено"), "feedback must identify missing clip 3, not ask to reconnect the installed start")
	check(repair.next_control() == "clip2" and repair.next_task().contains("2/3"), "guide does not lead to the one remaining clip")
	check(repair.control_hint("clip0").contains("ЗАКРЫТА"), "closed clip still looks actionable")
	await press("clip1")
	check(repair.clips.count(true) == 2, "repeating a closed clip changed cable progress")
	await press("clip2")
	check(repair.next_control() == "portA2" and repair.control_hint("portA2").contains("КОНЕЦ"), "completed routing must guide the cable END into A2")
	await press("portB1")
	check(not repair.remote_connected, "incompatible connector accepted A2")
	await press("portA2")
	check(repair.remote_connected, "A2 line did not close")
	for i in 12:
		check_cable_connections()
		await frames(1)
	await press("crank")
	check(not repair.focused, "jammed drive can rotate")
	await press("jam")
	await press("crank")
	check(repair.focused and player.is_interacting, "manual crank did not stabilize operator")
	var anchored: Vector3 = player.global_position
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	root.push_input(button, true)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(900, 0)
	root.push_input(motion, true)
	await frames(4)
	check(repair.deployment > 0.96, "mouse drag did not move the actual drive")
	check(player.global_position.distance_to(anchored) < 0.01, "EVA drift fights crank interaction")
	var exit := InputEventKey.new()
	exit.physical_keycode = KEY_ESCAPE
	exit.pressed = true
	root.push_input(exit, true)
	check(not repair.focused and not player.is_interacting, "cannot let go of crank")
	await press("lock")
	check(repair.panel_locked, "section lock did not engage")
	# This is the actual side approach from the continuous EVA walkthrough.
	var side_eye := Vector3(-6.37038, 2.749874, 26.81716)
	await aim_at("cover", side_eye)
	var lid_pick: CollisionObject3D = repair._aim_control()
	check(lid_pick != null and lid_pick.get("action_id") == "cover", "open lid edge occludes its control from the side")
	var blocker := StaticBody3D.new()
	blocker.collision_layer = 1
	blocker.position = side_eye.lerp(repair.control_point("cover"), 0.5)
	var blocker_shape := CollisionShape3D.new()
	var blocker_box := BoxShape3D.new()
	blocker_box.size = Vector3.ONE * 0.25
	blocker_shape.shape = blocker_box
	blocker.add_child(blocker_shape)
	ship.add_child(blocker)
	await frames(3)
	check(repair._aim_control() == null, "cover can be selected through an unrelated obstacle")
	await tap_e()
	check(repair.cover_open, "E closed the cover through an unrelated obstacle")
	blocker.free()
	await frames(3)
	await press("cover", side_eye)
	check(not repair.cover_open, "E did not close the lid from the side")
	await aim_at("source", repair.control_point("source") + Vector3(-1, 0, 0))
	var hidden_pick: CollisionObject3D = repair._aim_control()
	check(hidden_pick == null or hidden_pick.get("action_id") != "source", "reserve connector can be selected through the closed lid")
	await press("latch0")
	await press("latch1")
	await aim_at("isolate", repair.control_point("isolate") + Vector3(-3.10, 0, 0))
	check(repair._aim_control() == null, "isolator can be selected beyond the interaction ray")
	await tap_e()
	check(not repair.testing and not repair.complete, "distant E started the self-test")
	# The visible lever face is in range even when its center lies just beyond it.
	await press("isolate", repair.control_point("isolate") + Vector3(-2.80, 0, 0))
	check(repair.testing and ship.powered and eva.powered, "restart cut airlock safety power")
	await create_timer(2.3).timeout
	check(repair.complete and not repair.testing and not repair.isolated, "completed repair did not pass self-test")
	check(repair.beacon.light_energy > 0, "hatch beacon did not return after restart")
	for issue in failures: print("FAIL: ", issue)
	print("SOLAR_REPAIR ", "OK" if failures.is_empty() else "FAIL", " failures=", failures.size())
	print("A2_CABLE_SAMPLES ",cable_samples)
	ship.queue_free()
	await process_frame
	await process_frame
	quit(0 if failures.is_empty() else 1)
