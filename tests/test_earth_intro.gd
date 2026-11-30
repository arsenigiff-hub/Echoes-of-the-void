extends SceneTree
## Verify silence, authored finger contact, floating origin and intro exit contracts.
var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition: failures.append(message)

func _run() -> void:
	var intro = load("res://scenes/intro_cutscene.tscn").instantiate()
	intro.autoplay = false
	root.add_child(intro)
	current_scene = intro
	await process_frame
	if intro._world.earth == null:
		print("FAIL: intro world did not initialize")
		quit(1)
		return
	check(intro._scene_ready, "intro did not finish initialization")
	check(intro._cockpit.get_node_or_null("TripoPilotSeatL") != null, "intro must reuse the playable pilot seat")
	check(intro._left.skeleton.find_bone("Thumb3") >= 0 and intro._right.skeleton.find_bone("Little3") >= 0, "hands must have five articulated fingers")
	check(intro.mira_voice != null, "author's Mira recording is missing")
	intro.seek_for_preview(intro.MESSAGE_BUTTON_TIME)
	check(intro.phase == "OPEN_MESSAGE", "message must be opened by a physical action")
	check(intro.message_button_press > 0.99, "message button did not depress")
	check(intro._left.fingertip().distance_to(intro._message_button_contact()) < 0.008, "left hand misses the message button")
	check(intro._left.reach_error < 0.003, "message button is beyond anatomical reach")
	check(not intro._audio.voice_started, "Mira starts before the button action finishes")
	intro.seek_for_preview(intro.MESSAGE_START + 0.5)
	var hand_pose: Transform3D = intro._left.transform
	check(intro._audio.environment_is_silent(), "environmental audio plays over Mira")
	check(intro.phase == "HOME_MESSAGE", "Mira phase is missing")
	intro.seek_for_preview(intro.MESSAGE_START + 3.0)
	check(intro._left.transform.is_equal_approx(hand_pose), "hands move during the personal message")
	intro.seek_for_preview(intro.MESSAGE_START + intro.message_duration + 1.5)
	check(intro._audio.environment_is_silent(), "the pause after Mira must remain silent")
	for i in 3:
		intro.seek_for_preview(intro.departure_time + float(i) * 4.0 + 1.5)
		await process_frame
		var hand = intro._right
		var error: float = hand.fingertip().distance_to(intro._switch_contact(i))
		check(error < 0.008, "finger misses control %d by %.4f m" % [i, error])
		check(hand.reach_error < 0.003, "control %d is beyond the anatomical arm reach" % i)
	# Sample the whole reach, including transitions, to detect stretching and detached sleeves.
	for step in 65:
		intro.seek_for_preview(intro.departure_time + float(step) * 0.2)
		for hand in [intro._left, intro._right]:
			hand.skeleton.force_update_all_bone_transforms()
			var poses: Array[Vector3] = []
			for bone in hand.limb_bones:
				poses.append(hand.skeleton.get_bone_global_pose(bone).origin)
				check(hand.skeleton.get_bone_pose_scale(bone).is_equal_approx(Vector3.ONE), "arm bone was stretched")
			check(absf(poses[0].distance_to(poses[1]) - hand.limb_lengths.x) < 0.001, "upper arm length changed")
			check(absf(poses[1].distance_to(poses[2]) - hand.limb_lengths.y) < 0.001, "forearm length changed")
			check(hand.find_child("UpperSleeve*", true, false) == null, "separate floating sleeve remains")
	for station in 2:
		var mesh: MeshInstance3D = intro._cockpit.get_node("TripoConsole%d" % station).find_children("*", "MeshInstance3D", true, false)[0]
		check(mesh.material_override is ShaderMaterial, "CRT must use its original glass surface")
	intro.seek_for_preview(intro.departure_time + 37.0)
	check(intro._world.altitude > 1000, "shuttle did not ascend")
	check(intro._camera.position.length() < 5, "cockpit camera must stay near the floating origin")
	intro.seek_for_preview(intro.departure_time + 61.0)
	check(intro._world.earth.visible and not intro._world.ground.visible, "orbital Earth transition is missing")
	check(intro._camera.global_transform.origin.length() < 5, "space ascent moved the cockpit far from the origin")
	# A longer future recording must move every launch event, without truncation.
	intro.free()
	await process_frame
	var longer = load("res://scenes/intro_cutscene.tscn").instantiate()
	longer.autoplay = false
	longer.mira_silent_duration = 4.0
	var recording := AudioStreamWAV.new()
	recording.format = AudioStreamWAV.FORMAT_16_BITS
	recording.mix_rate = 8000
	var samples := PackedByteArray()
	samples.resize(20 * 8000 * 2)
	recording.data = samples
	longer.mira_voice = recording
	root.add_child(longer)
	current_scene = longer
	check(is_equal_approx(longer.departure_time, longer.MESSAGE_START + 23.0), "Mira timing does not shift launch preparation")
	longer._skip()
	await create_timer(0.8).timeout
	check(current_scene != null and current_scene.name == "ShuttleBlockout", "skip did not return to the playable shuttle")
	current_scene.queue_free()
	current_scene = null
	longer = null
	intro = null
	recording = null
	samples.clear()
	await process_frame
	await process_frame
	await create_timer(0.1).timeout
	for failure in failures: print("FAIL: ", failure)
	print("EARTH_INTRO ", "OK" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
