extends SceneTree
## Real geometry, colliders, physical controls and authored arms. No substitute hardware.
const OVERLAY := "res://scenes/shuttle_blockout.tscn"
const AUDIT := preload("res://tests/antenna_metrics.gd")
var ship: Node3D
var story: Node3D
var player: Player
var hardware: Node3D
var audit: RefCounted
var failures: Array[String] = []
var checks := 0
var started := 0
var screenshots: Array[String] = []
var hand_image_saved := false
var original_flashlight_energy := 0.0

func _initialize() -> void:
	started = Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.codex_qa/delayed_course/qa"))
	audit = AUDIT.new()
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition and not failures.has(message):
		failures.append(message)
		print("REAL_ANTENNA_CHECK_FAIL ",message)

func frames(count: int) -> void:
	for i in count:
		await physics_frame
		if is_instance_valid(hardware): audit.observe(hardware)

func key(code: int) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	root.push_input(event,true)
	await frames(2)
	event = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	root.push_input(event,true)

func screenshot(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := "res://.codex_qa/delayed_course/qa/"+label+".png"
	check(image != null and not image.is_empty(),"game viewport image is empty")
	if image != null and not image.is_empty():
		check(image.save_png(path)==OK,"cannot save game screenshot")
		screenshots.append(ProjectSettings.globalize_path(path))

func aim(target: Vector3, eye: Vector3) -> void:
	player.is_interacting = true
	player.camera.position = Vector3.ZERO
	player.global_position = eye-Vector3.UP*player.head.position.y
	player.velocity = Vector3.ZERO
	var direction := (target-eye).normalized()
	player.head.rotation = Vector3(0,atan2(-direction.x,-direction.z),0)
	player.camera.rotation = Vector3(asin(direction.y),0,0)
	await frames(3)
	player.interaction_ray.force_raycast_update()
	player.is_interacting = false

func control_body(action: String) -> PhysicsBody3D:
	for body: PhysicsBody3D in hardware.find_children("*","PhysicsBody3D",true,false):
		var value := str(body.get("action_id"))
		if value == action or value == "antenna_"+action: return body
	return null

func press_part(action: String) -> bool:
	var model: Node3D = hardware.get("model")
	var normal := model.global_basis.z.normalized()
	for body: PhysicsBody3D in hardware.find_children("*","PhysicsBody3D",true,false):
		if str(body.get("action_id")) != action: continue
		var visual := body.get_parent() as MeshInstance3D
		if visual == null: continue
		var target := visual.to_global(visual.get_aabb().get_center())
		await aim(target,target+normal*0.68+Vector3.UP*0.10)
		var picked := player.interaction_ray.get_collider()
		if picked != null and picked.get("repair") == hardware and str(picked.get("action_id")) == action:
			await key(KEY_E)
			return true
	check(false,"no exposed physical surface for "+action)
	return false

func wait_motion(seconds := 6.0) -> bool:
	var deadline := Time.get_ticks_msec()+int(seconds*1000)
	while bool(hardware.get("busy")) and Time.get_ticks_msec()<deadline:
		await process_frame
		audit.observe(hardware)
	return not bool(hardware.get("busy"))

func wait_phase(eva: Node, target: int) -> bool:
	var deadline := Time.get_ticks_msec()+6500
	while int(eva.get("phase")) != target and Time.get_ticks_msec()<deadline:
		await process_frame
		audit.observe(hardware)
	return int(eva.get("phase")) == target

func release() -> void:
	var owned_focus: bool = bool(hardware.get("focused")) or bool(hardware.get("busy"))
	if (bool(hardware.get("focused")) or bool(hardware.get("busy"))) and str(hardware.get("_phase")) not in ["withdraw","return"]: await key(KEY_ESCAPE)
	await wait_motion()
	await frames(3)
	check(is_equal_approx(player.flashlight.light_energy, original_flashlight_energy), "releasing antenna focus leaves flashlight dimmed")
	check(not bool(hardware.get("focused")) and not bool(hardware.get("busy")),"release leaves antenna focus/motion active")
	if owned_focus: check(not player.is_interacting and not player.camera_position_managed,"release leaves walking or camera locked")

func interrupted_part(action: String, field: String, release_key: int) -> void:
	if not await press_part(action): return
	var deadline := Time.get_ticks_msec()+1000
	while Time.get_ticks_msec()<deadline:
		await process_frame
		audit.observe(hardware)
		var state: Dictionary = hardware.call("get_state")
		if float(state.get(field,0))>0.08: break
	await key(release_key)
	await frames(3)
	var paused: Dictionary = hardware.call("get_state")
	var progress := float(paused.get(field,0))
	check(progress>0.0 and progress<1.0,"interruption does not preserve partial "+action)
	await release()
	var checkpoint: Dictionary = story.call("get_state")
	story.call("restore_state",JSON.parse_string(JSON.stringify(checkpoint)))
	await frames(3)
	var restored: Dictionary = hardware.call("get_state")
	check(is_equal_approx(float(restored.get(field,-1)),progress),"checkpoint loses partial "+action)
	if await press_part(action):
		check(await wait_motion(),"resumed motion does not finish: "+action)
	await release()
	var finished: Dictionary = hardware.call("get_state")
	check(float(finished.get(field,0))>0.99,"resuming partial action does not complete: "+action)

func run() -> void:
	create_timer(110.0).timeout.connect(func():
		push_error("REAL_ANTENNA_QA_TIMEOUT")
		quit(2))
	var db := root.get_node("ProfileDB")
	var database: Object = db.get("db")
	database.close_db()
	database.path = ProjectSettings.globalize_path("res://.codex_qa/delayed_course/qa/qa_real_profiles.sqlite")
	check(database.open_db(),"isolated real-antenna QA database did not open")
	db.call("_ensure_schema")
	db.call("register_profile","QA_real_antenna_"+str(Time.get_ticks_usec()),"qa-real-antenna")
	ship = (load(OVERLAY) as PackedScene).instantiate()
	root.add_child(ship)
	current_scene = ship
	player = ship.get_node("Player")
	original_flashlight_energy = player.flashlight.light_energy
	story = ship.get_node("StoryProgression")
	hardware = ship.get_node_or_null("AntennaRepair")
	check(hardware != null,"production hub did not install AntennaRepair")
	if hardware == null:
		finish()
		return
	await frames(4)
	check(hardware.get("model") != null,"real approved antenna model was not loaded")
	if hardware.get("model") == null:
		finish()
		return
	var legacy: Dictionary = story.call("get_state")
	legacy.merge({"stage":5,"packet":true,"course":true,"entered":["2","8","1"],"powered":true,"reactor_ready":true,"recorded":true},true)
	legacy["solar"] = {"complete":true,"deployment":1.0,"panel_locked":true}
	legacy["oxygen"] = {"mechanism":"native_purge_v1","failed":false,"complete":true,"remaining":240.0,"isolated":false,"door_closed":true,"purged":true}
	legacy.erase("delayed_course")
	story.call("restore_state",legacy)
	await frames(3)
	check(story.stage == 6,"legacy COMPLETE did not reach NAV_CHECK")
	story.call("interact","nav")
	story.call("exit_focus",true)
	check(story.stage == 7 and bool(hardware.get("enabled")),"navigation does not enable physical antenna repair")
	var eva: Node = ship.get_node("ShuttleEVA")
	eva.set("cycle_speed",12.0)
	player.position = Vector3(-1.64,0.06,float(eva.get("port_z")))
	check(bool(eva.call("request_exit")),"real exit for antenna repair is blocked")
	check(await wait_phase(eva,2),"EVA did not reach OUTSIDE")
	player.flashlight_flag = true
	player.flashlight.show()
	var model: Node3D = hardware.get("model")
	var face := model.global_basis.z.normalized()
	await aim(model.global_position+Vector3.UP*0.6,model.global_position+face*1.7+Vector3.UP*0.9)
	await screenshot("antenna_game_overall")
	check(not bool(hardware.get("completed")),"new antenna begins already repaired")
	if await press_part("lock"):
		await wait_motion()
		check(not bool(hardware.call("get_state").get("locked",false)),"lock engages before connector and alignment")
	await release()
	await interrupted_part("cover","cover",KEY_ESCAPE)
	await interrupted_part("connector","connector",KEY_E)
	if await press_part("cover"): check(await wait_motion(),"cover cannot close after seating contact")
	await release()
	check(float(hardware.call("get_state").get("cover",1))<0.01,"connector service cover remains open")
	if await press_part("crank"):
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		root.push_input(press,true)
		var deadline := Time.get_ticks_msec()+7000
		while float(hardware.call("get_state").get("direction",0))<0.99 and Time.get_ticks_msec()<deadline:
			var motion := InputEventMouseMotion.new()
			motion.relative = Vector2(8,0)
			motion.screen_relative = motion.relative
			root.push_input(motion,true)
			await process_frame
			audit.observe(hardware)
			var hand: Node3D = hardware.get("hand")
			if not hand_image_saved and hand.visible and float(hand.get("contact_amount"))>0.98:
				await screenshot("antenna_game_hand")
				hand_image_saved = true
		press = InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		root.push_input(press,true)
		await key(KEY_E)
	await release()
	check(float(hardware.call("get_state").get("direction",0))>=0.97,"physical mouse drag does not align the antenna")
	var progress_before: Dictionary = hardware.call("get_state")
	var nightmare: Node = eva.get("nightmare")
	nightmare.set("cinematic_speed",20.0)
	check(bool(nightmare.call("begin")),"released repair prevents existing EVA nightmare")
	var deadline := Time.get_ticks_msec()+6500
	while bool(nightmare.get("active")) and Time.get_ticks_msec()<deadline:
		await process_frame
		audit.observe(hardware)
	check(not bool(nightmare.get("active")),"nightmare does not finish after repair release")
	check(hardware.call("get_state") == progress_before and story.stage == 7,"nightmare loses real antenna repair progress")
	check(not bool(hardware.get("focused")) and not player.camera_position_managed,"antenna competes with nightmare camera")
	player.position = Vector3(-1.64,0.06,float(eva.get("port_z")))
	check(bool(eva.call("request_exit")),"cannot return to partially repaired antenna")
	check(await wait_phase(eva,2),"second exit for final antenna lock failed")
	if await press_part("lock"): check(await wait_motion(),"final physical lock motion did not finish")
	await release()
	check(bool(hardware.get("completed")) and story.stage == 8,"complete physical repair does not unlock the next packet")
	var final_state: Dictionary = story.call("get_state")
	story.call("restore_state",JSON.parse_string(JSON.stringify(final_state)))
	await frames(3)
	check(bool(hardware.get("completed")) and story.stage == 8,"restoring completed real repair loses the next packet stage")
	var metrics: Dictionary = audit.report()
	check(int(metrics.full_contact_samples)>20,"too few full-contact samples for moving hardware")
	for label in ["cover","connector","crank","lock"]:
		check(int(metrics.pivot_pose_counts.get(label,0))>3,"intermediate pivot positions were not sampled: "+label)
	if DisplayServer.get_name() != "headless": check(screenshots.size()>=2,"two game screenshots were not captured")
	finish()

func finish() -> void:
	var report := {"checks":checks,"failures":failures,"elapsed_seconds":float(Time.get_ticks_msec()-started)/1000.0,"uses_test_only_antenna_stub":false,"screenshots":screenshots,"hardware":audit.report(),"not_verified":["exported mesh topology and triangle intersections: separate Blender geometry audit"]}
	var output := FileAccess.open("res://.codex_qa/delayed_course/qa/real_result.json",FileAccess.WRITE)
	output.store_string(JSON.stringify(report,"\t"))
	output.close()
	print("REAL_ANTENNA_QA ",JSON.stringify(report))
	var ok: bool = failures.is_empty() and audit.failures.is_empty()
	if ship: ship.queue_free()
	await process_frame
	await process_frame
	quit(0 if ok else 1)
