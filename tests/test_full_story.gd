extends SceneTree
## Integration checkpoint + actual controls. Teleports between instruments;
## this is deliberately not a continuous navigation/walkthrough test.
const OUT := "res://.codex_qa/full_story_20261204/integration/fix_out/"
var ship: Node3D
var player: Player
var flow: Node
var late: Node
var drive: Node
var space: Node
var failures: Array[String] = []
var milestones: Array[Dictionary] = []
var completion_state := {}
var late_finished := 0
var space_finished := 0
var key_events := 0
var mouse_events := 0
var resumed: Array[String] = []
var bus_levels := {}
var started := 0

func _initialize() -> void: run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok and not failures.has(message):
		failures.append(message)
		push_error(message)
func mark(label: String) -> void:
	milestones.append({"event":label,"stage":int(late.get("stage")),"seconds":float(Time.get_ticks_msec()-started)/1000.0})
	print("FULL_STORY_STEP ", label, " late_stage=", late.get("stage"))
func frames(count: int) -> void:
	for i in count: await physics_frame
func until(predicate: Callable, seconds: float, description: String) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not bool(predicate.call()) and Time.get_ticks_msec() < deadline:
		await physics_frame
	var success := bool(predicate.call())
	check(success, "timeout: " + description)
	return success
func key(code: int, pressed := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	root.push_input(event, true)
	key_events += 1
	await frames(2)
func tap(code: int) -> void:
	await key(code)
	await key(code, false)
func aim(target: Vector3, eye: Vector3) -> void:
	check(not player.is_interacting, "teleport attempted while a physical control owns player")
	player.is_interacting = true
	player.camera_position_managed = false
	player.camera.position = Vector3.ZERO
	player.global_position = eye - Vector3.UP * player.head.position.y
	player.velocity = Vector3.ZERO
	var direction := (target - eye).normalized()
	player.head.rotation = Vector3(0, atan2(-direction.x, -direction.z), 0)
	player.camera.rotation = Vector3(asin(direction.y), 0, 0)
	await frames(3)
	player.interaction_ray.force_raycast_update()
	player.is_interacting = false
func interact_at(target: Vector3, eye: Vector3, actions: Array) -> void:
	await aim(target, eye)
	var hit: Object = player.interaction_ray.get_collider()
	var action := str(hit.get("action_id")) if hit else "NONE"
	check(action in actions, "interaction ray expected " + str(actions) + " got " + action)
	await tap(KEY_E)
func nav() -> void:
	await interact_at(Vector3(-0.67,0.93,0.66), Vector3(-0.67,1.52,1.55), ["nav"])
	await until(func(): return str(flow.get("mode")) == "nav", 2.0, "nav focus")
	await frames(30)
func radio() -> void:
	var knob: Node3D = flow.get("ui").get("knob")
	var target := knob.global_position
	await interact_at(target, target + knob.global_basis.z.normalized() * 0.80 + Vector3.UP * 0.25, ["radio"])
	await until(func(): return str(flow.get("mode")) == "radio", 2.0, "radio focus")
	await frames(32)
func leave() -> void:
	if not str(flow.get("mode")).is_empty(): await tap(KEY_ESCAPE)
	await frames(4)
	check(not player.is_interacting, "station exit kept player locked")
func click_key(label: String) -> void:
	var part: Node3D = flow.get("ui").get("keys")[label]
	var point := player.camera.unproject_position(part.global_position + Vector3.UP * 0.012)
	check(str(flow.call("_key_at_screen",point)) == label, "physical keyboard projection misses " + label)
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)
		mouse_events += 1
		await frames(2)
	await until(func(): return not bool(flow.get("_key_busy")), 2.0, "physical key " + label)
func hud_goal() -> void:
	await frames(3)
	var expected := str(late.call("objective_text"))
	var hud: Label = ship.get("_hud_objective")
	check(not expected.is_empty() and hud.visible and hud.text == expected, "late HUD objective missing/stale at stage " + str(late.get("stage")))
func snapshot_resume(label: String, expected_stage: int) -> void:
	var snapshot: Dictionary = flow.call("get_state").duplicate(true)
	check(snapshot.has("late_story"), "late state missing from main snapshot")
	check(int(snapshot.get("late_story",{}).get("stage",-1)) == expected_stage, "wrong saved stage " + label)
	check(bool(snapshot.get("late_story",{}).get("drive",{}).get("completed",false)), "nested completed drive missing " + label)
	flow.set("application_focused", false)
	flow.call("restore_state", snapshot)
	await frames(2)
	check(int(late.get("stage")) == expected_stage, "resume loop/reset at " + label)
	check(bool(drive.get("completed")) and bool(flow.get("oxygen_system").get("complete")), "resume lost repaired machinery at " + label)
	check(int(late.get("signals_found")) == 4, "resume altered found signal count at " + label)
	flow.set("application_focused", true)
	resumed.append(label)
	mark("resumed_" + label)
func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT + label + ".png")
func initial_checkpoint() -> Dictionary:
	return {"format":"shuttle_signal_v1","stage":12,"packet":true,"course":true,"frequency":145.80,"reactor_ready":true,"powered":true,
		"wiring":{"latched":[1,1,1,1,1,1,1,1,1,1]},
		"solar":{"diagnosed":true,"complete":true,"deployment":1.0,"panel_locked":true,"source_connected":true,"remote_connected":true,"dead_removed":true,"jam_released":true,"clips":[true,true,true],"latches":[false,false],"cover_open":false,"isolated":false},
		"oxygen":{"mechanism":"native_purge_v1","failed":false,"complete":true,"remaining":240.0,"isolated":false,"door_closed":true,"purged":true},
		"delayed_course":{"version":1,"navigation_checked":true,"antenna":{"version":1,"cover":0.0,"connector":1.0,"direction":1.0,"lock_progress":1.0,"locked":true,"completed":true}},
		"entered":["4","1","7"],"position":[0,0.045,2.0],"recorded":true}
func finish_report() -> void:
	var report := {"pass":failures.is_empty(),"failures":failures,"scope":"integration with teleports; one ARRIVED seed; actual instrument input", "milestones":milestones,"resumed":resumed,"key_events":key_events,"mouse_events":mouse_events,"late_finished":late_finished,"space_finished":space_finished,"completion_state":completion_state,"actual_menu":current_scene.scene_file_path if is_instance_valid(current_scene) else ""}
	var file := FileAccess.open(OUT + "report.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	print("FULL_STORY_INTEGRATION ", JSON.stringify({"pass":failures.is_empty(),"failures":failures,"resumed":resumed,"late_finished":late_finished,"space_finished":space_finished,"seconds":float(Time.get_ticks_msec()-started)/1000.0}))
	quit(0 if failures.is_empty() else 1)
func run() -> void:
	started = Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(OUT)
	var db := root.get_node_or_null("ProfileDB")
	if db:
		db.set("active_profile_id",0)
		db.set("resume_requested",false)
	ship = load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene = ship
	player = ship.get_node("Player")
	player.bob_enabled = false
	flow = ship.get_node("StoryProgression")
	await frames(5)
	flow.call("restore_state",initial_checkpoint()) # The only fabricated checkpoint.
	flow.set("application_focused", true)
	await frames(4)
	late = ship.get_node_or_null("LateStory")
	drive = ship.get_node_or_null("DriveRecovery")
	space = ship.get_node_or_null("FinalSpace")
	check(late != null and drive != null and space != null,"canonical late-story components missing")
	if late == null or drive == null or space == null:
		finish_report()
		return
	late.connect("finished",func():
		late_finished += 1
		completion_state = flow.call("get_state").duplicate(true))
	space.connect("finished",func(): space_finished += 1)
	flow.get("sleep_sequence").set("cinematic_speed",30.0)
	(flow.get("_morse") as AudioStreamPlayer3D).pitch_scale = 4.0
	space.set("finale_seconds",8.0)
	space.set("title_seconds",0.25)
	space.set("credit_seconds",0.25)
	check(int(late.get("stage")) == 0,"ARRIVED seed did not begin drive fault")
	await hud_goal()
	await nav()
	check(int(late.get("stage")) == 1 and bool(drive.get("enabled")),"nav diagnosis did not enable real drive trim")
	await leave()
	await hud_goal()
	mark("drive_diagnosed")
	var trim: Node3D = drive.get("knob")
	var target := trim.to_global(Vector3(0,0,0.019))
	await aim(target,target + drive.get("starter").global_basis.z * 0.9 + Vector3.UP * 0.25)
	check(player.interaction_ray.get_collider() != null and str(player.interaction_ray.get_collider().get("action_id")) == "reactor","real drive ray failed")
	await key(KEY_E)
	await until(func(): return not bool(drive.get("busy")),8.0,"physical trim hold")
	await key(KEY_E,false)
	check(int(late.get("stage")) == 2 and bool(drive.get("completed")),"physical drive did not unlock third signal")
	mark("drive_repaired")
	await hud_goal()
	await radio()
	if not await until(func(): return int(late.get("stage")) == 3,18.0,"actual third Morse finished"):
		finish_report()
		return
	check(flow.get("COORDINATES") == PackedStringArray(["7","3","6"]),"third Morse coordinates changed")
	mark("third_packet_received")
	await leave()
	await hud_goal()
	await nav()
	for digit in ["7","3","6"]: await click_key(digit)
	check(flow.get("entered") == PackedStringArray(["7","3","6"]),"physical keyboard failed 736")
	await click_key("enter")
	check(int(late.get("stage")) == 4,"physical Enter did not accept third course")
	await leave()
	await hud_goal()
	mark("third_course_set")
	var capsule: Node3D = ship.get_node("SleepCapsule")
	await interact_at(capsule.global_position + Vector3(0,0.2,0),capsule.global_position + Vector3(1.0,0.9,0.1),["capsule"])
	if not await until(func(): return int(late.get("stage")) == 6 and not bool(flow.get("cinematic")),8.0,"healthy capsule and final signal"):
		finish_report()
		return
	check(bool(flow.get("oxygen_system").get("complete")) and not bool(flow.get("oxygen_system").get("failed")),"late capsule retriggered oxygen failure")
	mark("healthy_third_waking")
	await hud_goal()
	await radio()
	if not await until(func(): return int(late.get("stage")) == 7,18.0,"actual last Morse finished"):
		finish_report()
		return
	check(int(late.get("signals_found")) == 4,"last transmission not counted")
	await leave()
	await snapshot_resume("LAST_COMPARE",7)
	await hud_goal()
	await nav()
	await capture("last_compare")
	await click_key("enter")
	check(int(late.get("stage")) == 8,"archive comparison Enter did not reach horizon")
	await snapshot_resume("HORIZON",8)
	await hud_goal()
	await radio()
	await tap(KEY_SPACE)
	await frames(24)
	var archive: AudioStreamPlayer3D = flow.get("_morse")
	check(archive.playing and archive.stream.resource_path == "res://assetss/audio/intro/mira_message.wav","physical radio button did not play Mira archive")
	check(not bool(late.call("can_receive_packet")) and int(late.get("signals_found")) == 4,"new signals continued after final contact")
	await leave()
	mark("mira_archive_played")
	for bus in ["ShipAmbience","ShipFoley","ShipMusic","ShipRadio","ShipVoice","ShipSuit"]:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0: bus_levels[bus] = AudioServer.get_bus_volume_db(index)
	await aim(Vector3(0,1.6,-40),Vector3(0,1.6,2.0))
	await capture("horizon")
	late.set("cinematic_speed",60.0)
	await until(func(): return int(late.get("stage")) == 9,3.0,"gradual horizon becomes finale")
	await frames(70)
	var elapsed_before: float = space.get("elapsed")
	await snapshot_resume("FINALE",9)
	check(float(space.get("elapsed")) >= elapsed_before and float(space.get("elapsed")) < elapsed_before + 0.2,"finale snapshot restarted timeline")
	mark("finale_resumed")
	if not await until(func(): return is_instance_valid(current_scene) and current_scene.scene_file_path == "res://scenes/main_menu.tscn",12.0,"actual final menu transition"):
		finish_report()
		return
	await frames(5)
	check(late_finished == 1 and space_finished == 1,"completion signals duplicated or missing")
	check(bool(completion_state.get("late_story",{}).get("completed",false)),"full completion absent from nested final state")
	check(db == null or int(db.get("active_profile_id")) == 0,"integration touched a real profile")
	for bus: String in bus_levels:
		check(is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus)),float(bus_levels[bus])),"finale did not restore audio bus " + bus)
	finish_report()
