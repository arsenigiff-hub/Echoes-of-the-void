extends SceneTree
## Reachable audio states, scene ownership, Mira's silence and short-voice cleanup.
var failures: Array[String] = []
var audio: Node
var cues: Array[String] = []
func _initialize() -> void: run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)
func pause(seconds: float) -> void: await create_timer(seconds).timeout
func run() -> void:
	audio=root.get_node("GameAudio")
	audio.cue_played.connect(func(cue: String): cues.append(cue))
	for bus in ["ShipMusic","ShipUI","ShipSuit","ShipAmbience","ShipFoley","ShipRadio","ShipAlarm"]:
		check(AudioServer.get_bus_index(bus)>0,"missing audio bus: "+bus)
	for settings: Array in audio.TRACKS.values():
		var recording: AudioStream=audio.stream(settings[0],true)
		check(recording!=null and recording.loop and recording.get_length()>.3,"invalid soundscape: "+str(settings[0]))
	for settings: Array in audio.CUES.values():
		var recording: AudioStream=audio.stream(settings[0])
		check(recording!=null and not recording.loop and recording.get_length()>.01,"invalid one-shot cue: "+str(settings[0]))
	var menu: Node=load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	current_scene=menu
	# A long loading frame may expire a SceneTreeTimer before playback can start.
	# Observe actual playback after the menu has had time to process normally.
	var menu_audio_deadline := Time.get_ticks_msec() + 5000
	while not audio.players.menu.playing and Time.get_ticks_msec() < menu_audio_deadline:
		await process_frame
	check(audio.mode=="menu" and audio.players.menu.playing,"main menu has no ambient")
	var settings: Button=menu.get_node("CanvasLayer/UI/MenuList/SettingsButton")
	settings.mouse_entered.emit()
	settings.pressed.emit()
	await pause(.1)
	var back: Button=menu.get_node("CanvasLayer/UI/SettingsOverlay/Panel/BackButton")
	back.pressed.emit()
	check("ui_move" in cues and "ui_accept" in cues and "ui_back" in cues,"menu interactions are silent")
	menu.queue_free()
	await process_frame
	var intro: Node=load("res://scenes/intro_cutscene.tscn").instantiate()
	intro.autoplay=false
	root.add_child(intro)
	current_scene=intro
	intro.seek_for_preview(.5)
	check(intro._audio.ground.playing,"Earth introduction has no wind bed")
	intro.seek_for_preview(intro.departure_time+36)
	check(intro._audio.clouds.playing,"cloud flight has no stereo wind layer")
	intro.seek_for_preview(intro.departure_time+55)
	check(intro._audio.orbit.playing,"orbital flight has no stereo layer")
	intro.seek_for_preview(intro.MESSAGE_START+.5)
	check(intro._audio.environment_is_silent(),"new layers play over Mira")
	for player: AudioStreamPlayer in audio.players.values(): check(not player.playing,"a global/menu bed leaks into Mira's message")
	intro.queue_free()
	for i in 3: await process_frame
	var ship: Node3D=load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene=ship
	var player: Player=ship.get_node("Player")
	var eva: Node=ship.get_node("ShuttleEVA")
	player.set_physics_process(false)
	eva.set_physics_process(false)
	ship.set_powered(true)
	player.eva_mode=true
	eva.phase=eva.Phase.OUTSIDE
	audio.call("_update_targets")
	check(audio.targets.orbit>0 and audio.targets.suit>0,"EVA has no space/suit sound")
	eva.nightmare.set_process(false)
	eva.nightmare.active=true
	audio.call("_update_targets")
	check(audio.targets.nightmare>0 and is_zero_approx(audio.targets.suit),"panic duplicates calm breathing or misses its ambience")
	eva.nightmare.active=false
	eva.phase=eva.Phase.INTERIOR
	player.eva_mode=false
	ship.set_powered(false)
	audio.call("_update_targets")
	check(audio.targets.hull>0 and is_zero_approx(audio.targets.orbit),"unpowered interior uses the wrong soundscape")
	ship.set("_reactor_operator",player)
	audio.call("_update_targets")
	check(audio.get("_reactor").playing,"manual reactor startup has no motor")
	ship.set("_reactor_operator",null)
	audio.call("_update_targets")
	check(not audio.get("_reactor").playing,"cancelled reactor leaves the motor running")
	for cue in ["connector_in","connector_out","cable_clip","solar_latch","crank_tick","tether_attach","tether_detach","jump","flashlight"]:
		audio.play_cue(cue)
	for i in 24: audio.play_cue("ui_accept")
	check(audio.get("_effects").size()<=16,"short sound voices grow without a limit")
	ship.queue_free()
	await pause(5.5)
	check(audio.get("_effects").is_empty(),"finished sound voices were not released")
	for target in audio.targets.values(): check(is_zero_approx(target),"a freed scene keeps an audio bed active")
	for issue in failures: push_error(issue)
	print("AUDIO_SCENES ","OK" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)
