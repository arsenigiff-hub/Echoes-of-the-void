extends SceneTree
## Actual station rays, numeric key events, diegetic displays, sleep and finite oxygen.
var ship: Node3D
var player: Player
var story: Node3D
var oxygen: Node3D
var failures: Array[String] = []
var hand_samples := 0
var max_wrist := 0.0
var max_contact := 0.0
var foley_events := {}
var key_variants: Array[int] = []

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition and not failures.has(message): failures.append(message)

func audit_hand(hand: Node3D) -> void:
	if not hand.visible: return
	var skeleton: Skeleton3D = hand.get("skeleton")
	skeleton.force_update_all_bone_transforms()
	var bones: Array = hand.get("limb_bones")
	var upper := skeleton.get_bone_global_pose(bones[0])
	var forearm := skeleton.get_bone_global_pose(bones[1])
	var wrist := skeleton.get_bone_global_pose(bones[2])
	var lengths: Vector2 = hand.get("limb_lengths")
	check(absf(upper.origin.distance_to(forearm.origin)-lengths.x)<0.001, "interaction stretches the upper arm")
	check(absf(forearm.origin.distance_to(wrist.origin)-lengths.y)<0.001, "interaction stretches the forearm")
	for index in bones:
		check(skeleton.get_bone_pose_scale(index).is_equal_approx(Vector3.ONE), "interaction scales an arm bone")
	if float(hand.get("contact_amount"))<0.98: return
	hand_samples += 1
	var angle := rad_to_deg(acos(clampf((wrist.origin-forearm.origin).normalized().dot(wrist.basis.y.normalized()),-1,1)))
	max_wrist = maxf(max_wrist, angle)
	max_contact = maxf(max_contact, float(hand.get("contact_error")))
	check(float(hand.get("reach_error"))<0.003, "a station control lies beyond anatomical reach")
	check(angle<55.0, "a fully engaged hand bends the wrist more than 55 degrees")
	check(float(hand.get("contact_error"))<0.004, "the hand loses the moving hardware")

func frames(count: int) -> void:
	for i in count: await physics_frame

func meshes_cross(a: MeshInstance3D, b: MeshInstance3D) -> bool:
	if not (a.global_transform*a.get_aabb()).intersects(b.global_transform*b.get_aabb()): return false
	var target := b.mesh.generate_triangle_mesh()
	var transform := b.global_transform.affine_inverse()*a.global_transform
	var faces := a.mesh.get_faces()
	for i in range(0,faces.size(),3):
		for edge in 3:
			var start := transform*faces[i+edge]
			var end := transform*faces[i+(edge+1)%3]
			if start.distance_squared_to(end)>0.00000001 and not target.intersect_segment(start,end).is_empty(): return true
	return false

func aim(target: Vector3, eye: Vector3) -> void:
	var was_interacting := player.is_interacting
	player.is_interacting = true
	player.camera.position = Vector3.ZERO
	player.global_position = eye - Vector3.UP * player.head.position.y
	player.velocity = Vector3.ZERO
	var direction := (target - eye).normalized()
	player.head.rotation = Vector3(0, atan2(-direction.x, -direction.z), 0)
	player.camera.rotation = Vector3(asin(direction.y), 0, 0)
	await frames(3)
	player.interaction_ray.force_raycast_update()
	player.is_interacting = was_interacting

func key(code: int) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	root.push_input(event, true)
	await frames(2)

func use_part(part: Node3D, action: String) -> void:
	var target: Vector3 = part.global_position + oxygen.kit.global_basis.z * 0.04
	await aim(target, Vector3(target.x + 1.05, 1.65, target.z + 0.02))
	var collider: Object = player.interaction_ray.get_collider()
	check(collider != null and collider.get("action_id") == action, "ray missed " + action + ": " + str(collider))
	await key(KEY_E)
	var deadline := Time.get_ticks_msec() + 11000
	while oxygen.busy and Time.get_ticks_msec() < deadline:
		await process_frame
		audit_hand(oxygen.get("_hand"))

func run() -> void:
	ship = load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene = ship
	player = ship.get_node("Player")
	story = ship.get_node("StoryProgression")
	oxygen = story.get_node("OxygenRepair")
	var foley: Node3D = ship.get_node("Foley")
	foley.cue_played.connect(func(cue: String, variant: int):
		foley_events[cue] = int(foley_events.get(cue, 0)) + 1
		if cue == "key": key_variants.append(variant))
	for bus in ["ShipFoley", "ShipRadio", "ShipAlarm", "ShipAmbience"]:
		check(AudioServer.get_bus_index(bus) > 0, "missing audio mix bus: " + bus)
	for cue: String in foley.CUES:
		for file: String in foley.CUES[cue].files:
			var recording: AudioStream = foley.stream(file)
			check(recording != null and recording.get_length() > 0.01 and not recording.loop, "invalid/looping one-shot: " + file)
	for audio: AudioStreamPlayer3D in [oxygen.get("_alarm"), oxygen.get("_fan_sound"), oxygen.get("_purge_sound"), story.get("_noise")]:
		check(audio.stream != null and audio.stream.loop, "missing continuous audio loop: " + audio.name)
	var keypad_base := story.ui.keypad.find_child("keypadArt",true,false) as MeshInstance3D
	check(keypad_base != null and not meshes_cross(keypad_base,ship.get_node("CockpitEquipment/NavPlinth")),"keypad base crosses the adjacent navigation panel")
	var postfx: ShaderMaterial = ship.get("_psx_material")
	var normal_room_colors := {}
	for light: Light3D in ship.find_children("*","Light3D",true,false):
		if light.is_in_group("oxygen_alarm_room_light"): normal_room_colors[light] = light.light_color
	var normal_fixture_colors := {}
	for label in ["CrewLamp","MedLamp","CargoLamp","AirlockLamp","ReactorStripL"]:
		var fixture: MeshInstance3D = ship.get_node(label).get_child(0)
		normal_fixture_colors[fixture.material_override] = fixture.material_override.emission
	var normal_ambient: Color = ship.get("_environment").ambient_light_color
	var normal_filter := {}
	for parameter in ["pixel_size", "dither", "grain"]: normal_filter[parameter] = postfx.get_shader_parameter(parameter)
	check(story.ui.radio_unit == ship.get_node("TripoRadio"), "tuning uses an additional receiver instead of the existing radio")
	check(ship.find_child("RadioTuningModule", true, false) == null, "an extra tuning module was added")
	await frames(3)
	var db := root.get_node("ProfileDB")
	var profile_name := "QA_signal_" + str(int(Time.get_unix_time_from_system()) % 1000000000)
	var registration: Dictionary = db.call("register_profile", profile_name, "qa-signal-test")
	check(bool(registration.get("ok", false)), "cannot create the isolated checkpoint test profile")
	var profile_id := int(db.get("active_profile_id"))
	ship.set_powered(true)
	await frames(2)
	check(oxygen.get("_fan_sound").playing and not oxygen.get("_alarm").playing, "healthy filter has incorrect machine/alarm audio")
	story.interact("capsule")
	check(not story.cinematic, "sleep is allowed before accepting the course")
	check(not oxygen.failed, "oxygen is broken before the first transition")
	ship.get_node("SolarRepair").restore_repair_state({"complete":true, "deployment":1.0, "panel_locked":true})
	await create_timer(0.08).timeout
	check(story.stage == story.Stage.SIGNAL, "completed solar repair did not unlock the signal")
	var knob: Node3D = story.ui.knob
	await aim(knob.global_position, Vector3(1.10, 1.45, 5.74))
	check(player.interaction_ray.is_colliding(), "radio has no physical interaction")
	await key(KEY_E)
	check(story.mode == "radio", "E on radio did not begin tuning")
	await create_timer(0.55).timeout
	for parameter in normal_filter: check(postfx.get_shader_parameter(parameter) == normal_filter[parameter], "radio changes the normal VHS filter")
	check(story.get("_hand").visible, "no hand on the radio dial")
	print("RADIO_REACH_ERROR ", story.get("_hand").get("reach_error"))
	check(float(story.get("_hand").get("reach_error")) < 0.045, "radio hand cannot reach the dial")
	check(story.find_children("*", "PanelContainer", true, false).is_empty(), "the new flow adds a popup panel")
	var regrips := 0
	for target in [146.80,144.80,145.80]:
		story.tune(target)
		var dial_deadline := Time.get_ticks_msec()+6000
		var previous_phase := 0
		while (absf(story.frequency-target)>0.001 or int(story.get("_dial_phase"))>0) and Time.get_ticks_msec()<dial_deadline:
			await process_frame
			audit_hand(story.get("_hand"))
			var phase := int(story.get("_dial_phase"))
			if phase==1 and previous_phase==0: regrips += 1
			previous_phase = phase
		check(absf(story.frequency-target)<0.001, "tuning cannot reach both frequency limits")
	check(regrips>=2, "large tuning turns do not release and renew the grip")
	story.tune(145.80)
	story.get("_morse").pitch_scale = 8.0
	var deadline := Time.get_ticks_msec() + 12000
	while not story.packet_received and Time.get_ticks_msec() < deadline: await process_frame
	check(story.packet_received, "Morse transmission did not finish recording")
	check(story.ui.tape.text.contains(". . - - -"), "the paper does not carry the original Morse")
	check(story.ui.tape.text.find("2  8  1") == -1, "Morse was automatically decoded for the player")
	var replay_click := InputEventMouseButton.new()
	replay_click.button_index = MOUSE_BUTTON_LEFT
	replay_click.pressed = true
	root.push_input(replay_click, true)
	await create_timer(0.30).timeout
	check(story.get("_morse").playing, "physical replay button does not replay the Morse")
	await key(KEY_TAB)
	await create_timer(0.5).timeout
	check(story.ui.note_open and story.ui.panel.visible, "Tab does not raise the physical Morse note at the radio")
	await key(KEY_ESCAPE)
	check(not player.is_interacting and story.mode.is_empty(), "cannot leave radio")
	check(story.packet_received, "leaving the radio erased its recording")
	story.enter_focus("nav")
	await create_timer(0.5).timeout
	for parameter in normal_filter: check(postfx.get_shader_parameter(parameter) == normal_filter[parameter], "navigation changes the normal VHS filter")
	await key(KEY_TAB)
	await create_timer(0.5).timeout
	check(story.ui.note_open and story.ui.panel.visible and story.ui.panel.scale.x > 0.99, "navigation note is hidden or reduced to unreadable size")
	await key(KEY_TAB)
	await key(KEY_TAB)
	await create_timer(0.5).timeout
	check(story.ui.note_open and story.ui.panel.visible, "a previous lower tween hides the reopened Morse note")
	await key(KEY_TAB)
	await create_timer(0.4).timeout
	check(not story.ui.panel.visible, "cannot lower the Morse note before using the keypad")
	check(not story.submit_course(PackedStringArray(["11", "22", "33"])), "an incorrect course is accepted")
	for digit in ["2", "8", "1", "enter"]:
		var button: Node3D = story.ui.keys[digit]
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = player.camera.unproject_position(button.global_position)
		root.push_input(click, true)
		var key_deadline := Time.get_ticks_msec() + 520
		while Time.get_ticks_msec() < key_deadline:
			await process_frame
			audit_hand(story.get("_hand"))
	deadline = Time.get_ticks_msec() + 7000
	while not story.course_set and Time.get_ticks_msec() < deadline:
		await process_frame
		audit_hand(story.get("_hand"))
	check(story.course_set and story.stage == story.Stage.COURSE_SET, "physical keyboard did not accept the decoded course")
	check(story.entered == PackedStringArray(["2", "8", "1"]), "numeric keys were lost or reordered")
	story.exit_focus()
	var state: Dictionary = story.get_state()
	check(state.packet and state.course and state.solar.complete, "checkpoint loses radio, course or solar progress")
	story.save_checkpoint()
	var on_disk: Dictionary = db.call("load_progress")
	check(bool(on_disk.get("payload", {}).get("course", false)), "the checkpoint was not saved to SQLite")
	var sleep: Node = story.get_node("SleepSequence")
	check(sleep.lid != null, "capsule has no articulated lid")
	sleep.cinematic_speed = 15.0
	story.interact("capsule")
	await create_timer(0.55).timeout
	if story.cinematic:
		story.save_checkpoint()
		var sleeping_save: Dictionary = db.call("load_progress")
		check(not bool(sleeping_save.get("payload", {}).get("oxygen", {}).get("failed", false)), "an unfinished sleep overwrites the safe pre-transition checkpoint")
	deadline = Time.get_ticks_msec() + 7000
	while story.cinematic and Time.get_ticks_msec() < deadline: await process_frame
	check(story.stage == story.Stage.OXYGEN and oxygen.failed, "first transition did not lead to the oxygen failure")
	check(oxygen.get("_alarm").playing and not oxygen.get("_fan_sound").playing, "oxygen failure does not replace the running fan with the alarm")
	check(normal_room_colors.size() >= 7,"not all compartments participate in the oxygen alarm")
	for light: Light3D in normal_room_colors:
		check(light.light_color.r > 0.95 and light.light_color.g < 0.1 and light.light_color.b < 0.08,"oxygen failure leaves a room light outside the red alarm")
	ship.set_powered(false)
	await frames(2)
	check(not oxygen.get("_alarm").playing and not oxygen.get("_fan_sound").playing, "oxygen speakers/motor keep running with board power off")
	for light: Light3D in normal_room_colors: check(not light.visible and is_zero_approx(light.light_energy),"alarm bypasses the electrical breaker")
	ship.set_powered(true)
	await frames(2)
	check(oxygen.get("_alarm").playing, "restoring board power does not resume the unresolved alarm")
	for light: Light3D in normal_room_colors: check(light.light_color.g < 0.1,"restoring board power clears an unresolved oxygen alarm")
	check(not player.eva_mode and not player.is_interacting and not player.camera_position_managed, "waking did not return walking/camera control")
	check(oxygen.remaining > 235, "oxygen countdown ran during the sleep animation")
	var eva: Node = ship.get_node("ShuttleEVA")
	player.global_position = Vector3(-1.64, 0.05, eva.get("port_z"))
	check(not bool(eva.call("request_exit")), "airlock opens during the cabin oxygen failure")
	var before: float = oxygen.remaining
	story.application_focused = false
	await frames(8)
	check(is_equal_approx(before, oxygen.remaining), "oxygen counts down while the application has no focus")
	story.application_focused = true
	oxygen.remaining = 0.01
	story.save_checkpoint()
	await frames(2)
	var retry_save: Dictionary = db.call("load_progress")
	check(float(retry_save.get("payload", {}).get("oxygen", {}).get("remaining", 0)) > 235, "oxygen retry saves an already depleted reserve")
	deadline = Time.get_ticks_msec() + 7000
	while story.cinematic and Time.get_ticks_msec() < deadline: await process_frame
	check(oxygen.remaining > 235 and story.course_set and story.packet_received, "unconsciousness does not restart the oxygen checkpoint safely")
	check(ship.get_node("SolarRepair").complete, "oxygen retry erased completed solar repair")
	check(ship.find_child("FilterServiceUnit", true, false) == null, "an external oxygen service panel is still present")
	check(ship.find_child("FreshCartridge", true, false) == null, "repair still spawns a replacement cartridge")
	check(oxygen.kit == ship.get_node("TripoOxygenGenerator"), "repair does not use the original oxygen generator")
	oxygen.use_control("oxygen_purge")
	check(not oxygen.busy and not oxygen.purged, "purge is allowed with the supply on and door open")
	check(not oxygen.get("_purge_sound").playing, "purge audio plays before the native safety steps")
	await use_part(oxygen.valve, "oxygen_valve")
	check(oxygen.isolated, "original flow knob did not isolate the filter")
	oxygen.use_control("oxygen_purge")
	check(not oxygen.busy, "purge is allowed with the native door open")
	await use_part(oxygen.door_grip, "oxygen_door")
	check(oxygen.door_closed, "native round door did not close")
	var native_checkpoint: Dictionary = oxygen.get_state()
	oxygen.restore_state(native_checkpoint)
	check(oxygen.isolated and oxygen.door_closed and not oxygen.purged, "checkpoint loses native repair steps")
	check(oxygen.get("_alarm").playing and not oxygen.get("_fan_sound").playing, "loading the failed checkpoint loses the alarm state")
	var cap: Node3D = oxygen.purge_button
	var cap_target: Vector3 = cap.global_position + oxygen.kit.global_basis.z * 0.015
	await aim(cap_target, Vector3(cap_target.x + 1.05, 1.65, cap_target.z + 0.02))
	await key(KEY_E)
	check(not oxygen.get("_purge_sound").playing, "purge audio starts before the hand reaches the button")
	await create_timer(1.0).timeout
	check(oxygen.get("_purge_sound").playing, "held purge button has no machinery audio")
	var release := InputEventKey.new()
	release.keycode = KEY_E
	release.physical_keycode = KEY_E
	release.pressed = false
	root.push_input(release, true)
	await create_timer(0.5).timeout
	check(not oxygen.busy and not oxygen.purged and oxygen.purge_progress == 0, "releasing the native button does not cancel an incomplete purge")
	check(not oxygen.get("_purge_sound").playing, "releasing the purge button leaves the pressure loop running")
	await use_part(oxygen.purge_button, "oxygen_purge")
	check(oxygen.purged and oxygen.failed and not oxygen.complete, "holding the native purge button did not clear the filter")
	for light: Light3D in normal_room_colors: check(light.light_color.g < 0.1,"alarm clears before the repaired filter returns to working mode")
	var navigation_finishes := [0]
	var navigation_cue := story.get("_navigation_cue") as AudioStreamPlayer3D
	navigation_cue.finished.connect(func(): navigation_finishes[0] += 1)
	await use_part(oxygen.valve, "oxygen_valve")
	check(story.stage == story.Stage.NAV_CHECK and oxygen.complete and not oxygen.failed, "returning the native flow knob did not restore oxygen")
	check(not oxygen.get("_alarm").playing and not oxygen.get("_purge_sound").playing and oxygen.get("_fan_sound").playing, "completed filter leaves the wrong audio loops running")
	for light: Light3D in normal_room_colors: check(light.light_color.is_equal_approx(normal_room_colors[light]),"oxygen repair does not restore a room's original light color")
	for material: BaseMaterial3D in normal_fixture_colors: check(material.emission.is_equal_approx(normal_fixture_colors[material]),"oxygen repair leaves a lamp lens red")
	check(ship.get("_environment").ambient_light_color.is_equal_approx(normal_ambient),"oxygen repair leaves the ambient light tinted red")
	check(not player.is_interacting, "repair leaves walking locked")
	await frames(2) # The objective refresh follows the released interaction.
	var navigation_hint := ship.get("_hud_objective") as Label
	check(navigation_hint.visible and navigation_hint.text.contains("НАВИГАЦИЮ") and navigation_hint.text.contains("ПИЛОТСКОЙ"), "oxygen repair gives no persistent navigation direction")
	await create_timer(3.0).timeout
	check(navigation_finishes[0] == 1, "navigation attention does not play once after oxygen repair")
	check(navigation_cue.global_position.distance_to(story.ui.keypad.global_position) < 0.15, "navigation attention comes from the wrong compartment")
	check(navigation_cue.max_distance > navigation_cue.global_position.distance_to(oxygen.kit.global_position), "navigation attention cannot reach the repaired generator")
	var restored: Dictionary = story.get_state()
	story.restore_state(restored)
	check(story.stage == story.Stage.NAV_CHECK and oxygen.complete and story.packet_received, "completed state did not round-trip")
	check(not oxygen.get("_alarm").playing and oxygen.get("_fan_sound").playing, "loading the repaired checkpoint restarts the alarm")
	story.interact("nav")
	story.exit_focus(true)
	await frames(2)
	check(navigation_hint.visible and navigation_hint.text.contains("АНТЕННА") and not navigation_hint.text.contains("ПРОВЕРЬТЕ НАВИГАЦИЮ"), "navigation inspection does not advance the objective to antenna repair")
	await create_timer(2.6).timeout
	check(navigation_finishes[0] == 1, "navigation attention repeats after inspection")
	for cue in ["radio_dial", "radio_button", "paper_raise", "paper_lower", "key", "terminal_error", "terminal_confirm", "capsule_close", "capsule_open", "valve_turn", "filter_door", "filter_latch", "purge_press", "pressure_release", "filter_restart"]:
		check(int(foley_events.get(cue, 0)) > 0, "gameplay never plays its Foley cue: " + cue)
	for i in range(1, key_variants.size()): check(key_variants[i] != key_variants[i-1], "successive keypad presses repeat the same recording")
	print("FOLEY_EVENTS ", foley_events)
	if profile_id > 0:
		var deleted: Dictionary = db.call("delete_profile", profile_id, "qa-signal-test")
		check(bool(deleted.get("ok", false)), "temporary checkpoint profile was not removed")
	ship.queue_free()
	ship = null
	story = null
	player = null
	oxygen = null
	for i in 3: await process_frame
	await create_timer(0.12).timeout
	print("HAND_SAMPLES ",hand_samples," max_wrist=",max_wrist," max_contact=",max_contact)
	if failures.is_empty(): print("FIRST_SIGNAL_OK")
	else:
		for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)
