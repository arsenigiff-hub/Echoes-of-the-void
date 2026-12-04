extends SceneTree
## Real starter ray + E events; no direct calls to successful repair methods.
var ship: Node3D
var player: Player
var story: Node3D
var drive: Node3D
var failures: Array[String] = []
var samples := 0
var max_contact := 0.0
var max_wrist := 0.0
var repaired_count := 0
var save_before: Dictionary
var original_light := 0.0
var output_dir := "res://.codex_qa/full_story_20261204/drive/fix_out/"

func _initialize() -> void: run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok and not failures.has(message):
		failures.append(message)
		push_error(message)
func frames(count: int) -> void:
	for i in count:
		await physics_frame
		audit_hand()
func key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	root.push_input(event, true)
	await frames(2)
func aim() -> void:
	player.is_interacting = true
	player.camera_position_managed = false
	player.camera.position = Vector3.ZERO
	var target: Vector3 = drive.knob.to_global(Vector3(0, 0, 0.019))
	var eye: Vector3 = target + drive.starter.global_basis.z * 0.9 + Vector3.UP * 0.25
	player.global_position = eye - Vector3.UP * player.head.position.y
	player.velocity = Vector3.ZERO
	var direction := (target - eye).normalized()
	player.head.rotation = Vector3(0, atan2(-direction.x, -direction.z), 0)
	player.camera.rotation = Vector3(asin(direction.y), 0, 0)
	await frames(3)
	player.interaction_ray.force_raycast_update()
	var hit: Object = player.interaction_ray.get_collider()
	check(hit != null and hit.get("action_id") == "reactor", "native starter collider missed: " + str(hit))
	check(drive.call("_aims_at_trim"), "real manual trim triangles missed")
	player.is_interacting = false
func start_hold() -> void:
	await aim()
	await key(KEY_E, true)
	check(drive.busy, "E on real starter did not begin recovery")
func wait_idle() -> void:
	for i in 150:
		if not drive.busy: break
		await frames(1)
	check(not drive.busy and not player.is_interacting and not player.camera_position_managed, "cancel/complete left player locked")
	check(not drive.hand.visible and drive.knob.rotation.is_equal_approx(Vector3.ZERO), "cancel/complete left physical control displaced")
	check(is_equal_approx(player.flashlight.light_energy, original_light), "recovery did not restore flashlight energy")
func audit_hand() -> void:
	if not is_instance_valid(drive) or not is_instance_valid(drive.hand) or not drive.hand.visible: return
	var hand: Node3D = drive.hand
	var skeleton: Skeleton3D = hand.skeleton
	skeleton.force_update_all_bone_transforms()
	var bones: Array = hand.limb_bones
	var upper := skeleton.get_bone_global_pose(bones[0])
	var lower := skeleton.get_bone_global_pose(bones[1])
	var wrist := skeleton.get_bone_global_pose(bones[2])
	var lengths: Vector2 = hand.limb_lengths
	check(absf(upper.origin.distance_to(lower.origin) - lengths.x) < 0.001, "upper arm stretched")
	check(absf(lower.origin.distance_to(wrist.origin) - lengths.y) < 0.001, "forearm stretched")
	for bone in bones: check(skeleton.get_bone_pose_scale(bone).is_equal_approx(Vector3.ONE), "arm bone scaled")
	if hand.contact_amount < 0.999: return
	samples += 1
	max_contact = maxf(max_contact, hand.contact_error)
	max_wrist = maxf(max_wrist, hand.wrist_flexion)
	check(hand.reach_error < 0.003, "trim beyond natural arm reach")
	check(hand.wrist_flexion < 55.0, "wrist flexion over55deg")
	check(hand.contact_error < 0.004, "trim contact over4mm")
func triangle_map(mesh: Mesh, transform := Transform3D.IDENTITY) -> Dictionary:
	var result := {}
	var faces := mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var points := PackedStringArray()
		for j in 3:
			var v: Vector3 = transform * faces[i+j]
			points.append("%.5f,%.5f,%.5f" % [v.x,v.y,v.z])
		points.sort()
		var key := "|".join(points)
		result[key] = int(result.get(key, 0)) + 1
	return result
func capture(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	DirAccess.make_dir_recursive_absolute(output_dir)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output_dir + name + ".png")
func run() -> void:
	var db := root.get_node_or_null("ProfileDB")
	if db:
		db.set("active_profile_id", 0)
		db.set("resume_requested", false)
	ship = load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene = ship
	player = ship.get_node("Player")
	story = ship.get_node("StoryProgression")
	await frames(5)
	ship.set("_reactor_ready", true)
	ship.call("set_powered", true)
	story.set("stage", 12)
	story.set("application_focused", true)
	player.bob_enabled = false
	drive = ship.get_node_or_null("DriveRecovery")
	if drive == null:
		drive = load("res://scripts/shuttle_drive_recovery.gd").new()
		drive.name = "DriveRecovery"
		drive.configure(story, ship, player)
		ship.add_child(drive)
	drive.repaired.connect(func(): repaired_count += 1)
	drive.set_messages({"hold":"УДЕРЖИВАЙТЕ E НА КРУГЛОЙ РУЧКЕ СПРАВА ОТ ШКАЛЫ.", "running":"КОНТУР КОРРЕКЦИИ: САМОТЕСТ. УДЕРЖИВАЙТЕ E.", "cancelled":"ПРОВЕРКА ПРЕРВАНА. ПОВТОРИТЕ.", "complete":"КОНТУР КОРРЕКЦИИ: ОТКЛИК НОРМАЛЬНЫЙ."})
	check(drive.moved_triangles == 40, "native trim extraction changed original geometry")
	var triangle_count: int = drive.knob.mesh.get_faces().size() / 3 + drive.get("_housing").mesh.get_faces().size() / 3
	check(triangle_count == drive.source_triangles, "native trim split duplicated/lost triangles")
	var original: Dictionary = triangle_map(drive.get("_original_mesh"))
	var split: Dictionary = triangle_map(drive.get("_housing").mesh)
	var moved: Dictionary = triangle_map(drive.knob.mesh, drive.get("_housing").transform.affine_inverse() * drive.knob.transform)
	for key: String in moved: split[key] = int(split.get(key, 0)) + int(moved[key])
	check(original == split, "native trim split changed vertices or duplicated triangles")
	check(not drive.enabled and not drive.completed, "new controller intercepts initial reactor")
	original_light = player.flashlight.light_energy
	player.flashlight.visible = true
	drive.set_enabled(true)
	await aim()
	await capture("drive_before")
	if not "--visual-only" in OS.get_cmdline_user_args():
		await start_hold()
		await key(KEY_E, false)
		await wait_idle()
		check(not drive.completed and repaired_count == 0, "early release repaired drive")
		await start_hold()
		await frames(70)
		var interrupted: Dictionary = drive.get_state()
		await key(KEY_ESCAPE, true)
		await key(KEY_ESCAPE, false)
		await wait_idle()
		check(not drive.completed, "Esc repaired drive")
		drive.restore_state(interrupted)
		check(not drive.completed and drive.hold_progress == 0, "interrupted save retained partial hold")
		await start_hold()
		await frames(60)
		await key(KEY_E, true)
		await key(KEY_E, false)
		await wait_idle()
		check(not drive.completed, "second E repaired drive")
		await start_hold()
		await frames(60)
		ship.call("set_powered", false)
		await wait_idle()
		ship.call("set_powered", true)
		check(not drive.completed, "power interruption repaired drive")
		await start_hold()
		await frames(60)
		story.set("application_focused", false)
		await wait_idle()
		story.set("application_focused", true)
		check(not drive.completed, "focus interruption repaired drive")
	await start_hold()
	await frames(95)
	await capture("drive_hand")
	for i in 360:
		if not drive.busy: break
		await frames(1)
	await wait_idle()
	check(drive.completed and not drive.enabled and repaired_count == 1, "full held trim did not emit exactly one repair")
	check(bool(ship.get("powered")) and bool(ship.get("_reactor_ready")), "recovery changed main reactor/ship power")
	var saved: Dictionary = drive.get_state()
	drive.restore_state({})
	drive.restore_state(saved)
	check(drive.completed and not drive.enabled, "completed state did not survive load")
	await key(KEY_E, false)
	check(samples > 20, "insufficient actual hand samples")
	print("DRIVE_RECOVERY ", JSON.stringify({"pass":failures.is_empty(),"failures":failures,"samples":samples,"max_wrist_deg":max_wrist,"max_contact_m":max_contact,"source_triangles":drive.source_triangles,"moved_triangles":drive.moved_triangles,"repair_signals":repaired_count}))
	quit(0 if failures.is_empty() else 1)
