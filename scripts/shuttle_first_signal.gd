extends Node3D
## Solar repair -> Morse -> manual course -> sleep -> timed oxygen repair.
signal stage_changed
enum Stage { REPAIR, SIGNAL, COORDINATES, COURSE_SET, OXYGEN, COMPLETE,
	NAV_CHECK, LINK_REPAIR, DELAYED_SIGNAL, DELAYED_COORDINATES,
	DELAYED_COURSE_SET, DELAYED_SLEEP, ARRIVED }
const UI := preload("res://scripts/shuttle_world_displays.gd")
const AUDIO := preload("res://scripts/shuttle_signal_audio.gd")
const OXYGEN := preload("res://scripts/shuttle_oxygen_repair.gd")
const SLEEP := preload("res://scripts/shuttle_sleep.gd")
@export_file("*.json") var delayed_course_data_path := "res://data/delayed_course.json"
var _chapter_data: Dictionary = {}
const NAV_BUFFER := preload("res://scripts/shuttle_nav_buffer.gd")
var nav_buffer = NAV_BUFFER.new()
var late_story: Node
const LATE_SCRIPT_PATH := "res://scripts/shuttle_late_story.gd"
var _antenna: Node3D
var _antenna_snapshot: Dictionary = {}
var _navigation_checked := false
var _navigation_cue: AudioStreamPlayer3D
var _navigation_announced := false
var _navigation_cue_pending := false
var COORDINATES := PackedStringArray(["2", "8", "1"])
const FREQUENCY := 145.80
const LOCK_SECONDS := 3.0

var ship: Node3D
var player: Player
var solar: Node3D
var ui: UI
var oxygen_system: OXYGEN
var sleep_sequence: SLEEP
var stage := Stage.REPAIR
var frequency := 145.10
var lock_time := 0.0
var packet_received := false
var course_set := false
var journal_open := false
var mode := ""
var cinematic := false
var playtime := 0.0
var application_focused := true
var _receiving := false
var _morse: AudioStreamPlayer3D
var _noise: AudioStreamPlayer3D
var _radio_ping: AudioStreamPlayer3D
var _camera_saved := Transform3D.IDENTITY
var _camera_tween: Tween
var _saved_fov := 75.0
var _last_save := 0.0
var _signal_announced := false
var _completion_recorded := false
var _restoring := false
var entered := PackedStringArray(["", "", ""])
var entry_axis := 0
var _dragging := false
var _hand: Node3D
var _hand_anchor: Node3D
var _hand_target := Vector3.ZERO
var _hand_amount := 0.0
var _hand_tween: Tween
var _left_hand: Node3D
var _key_queue: Array[String] = []
var _key_busy := false
var _key_generation := 0
var _replay_tween: Tween
var _replay_home_y := 0.0
var _radio_pose := Transform3D.IDENTITY
var _station_pose := Transform3D.IDENTITY
var _note_camera_tween: Tween
var _note_toggle_pending := false
var _requested_frequency := 145.10
var _dial_roll := 0.0
var _dial_phase := 0
var _dial_clock := 0.0
var _dial_release_roll := 0.0
var _dial_lift := 0.0
var _dial_closure := 1.0
var _dial_sound_distance := 0.0
var _dial_sound_cooldown := 0.0

func configure(hub: Node3D, operator: Player) -> void:
	ship = hub
	player = operator
	solar = ship.get_node("SolarRepair")

func _ready() -> void:
	_load_delayed_course_data()
	ui = UI.new()
	ui.name = "WorldInstruments"
	ui.configure(ship, player)
	add_child(ui)
	nav_buffer.configure(self)
	oxygen_system = OXYGEN.new()
	oxygen_system.name = "OxygenRepair"
	oxygen_system.configure(self, ship, player)
	add_child(oxygen_system)
	ui.attach_oxygen(oxygen_system)
	oxygen_system.repaired.connect(_oxygen_repaired)
	oxygen_system.changed.connect(save_checkpoint)
	oxygen_system.expired.connect(_oxygen_expired)
	sleep_sequence = SLEEP.new()
	sleep_sequence.name = "SleepSequence"
	sleep_sequence.configure(self, ship, player)
	add_child(sleep_sequence)
	sleep_sequence.finished.connect(_woke_up)
	solar.connect("repaired", _solar_repaired)
	_morse = emitter("MorseTransmission", AUDIO.morse(COORDINATES), -10)
	_morse.finished.connect(_packet_finished)
	_noise = emitter("RadioStatic", ship.get_node("Foley").stream("radio_static_loop", true), -38)
	_radio_ping = emitter("IncomingSignal", AUDIO.synthesize([Vector2(1, 0.09), Vector2(0, 0.12), Vector2(1, 0.16)], 820), -16)
	_hand = preload("res://scripts/interaction_arm.gd").new()
	_hand.name = "RightStationArm"
	add_child(_hand)
	_hand.call("configure", load("res://assetss/intro/hands/flight_arm_right.glb"))
	_hand.call("set_gesture", 0.65, 0.5)
	_hand.hide()
	_left_hand = preload("res://scripts/intro_arm.gd").new()
	_left_hand.name = "LeftNoteArm"
	add_child(_left_hand)
	_left_hand.call("configure", load("res://assetss/intro/hands/flight_arm_left.glb"))
	_left_hand.call("set_gesture", 0.5, 0.6)
	_left_hand.hide()
	ui.set_nav_values(entered, entry_axis)
	ui.set_frequency(frequency)
	_navigation_cue = AudioStreamPlayer3D.new()
	_navigation_cue.name = "NavigationAttention"
	_navigation_cue.bus = &"ShipFoley"
	_navigation_cue.stream = ship.get_node("Foley").stream("terminal_confirm")
	_navigation_cue.volume_db = -10.0
	_navigation_cue.max_db = -10.0
	_navigation_cue.unit_size = 5.0
	_navigation_cue.max_distance = 40.0
	add_child(_navigation_cue)
	_navigation_cue.global_position = ui.keypad.global_position + Vector3.UP * 0.1
	_replay_home_y = ui.replay_button.position.y
	ship.child_entered_tree.connect(_ship_child_entered)
	_bind_antenna()
	_ensure_late_story.call_deferred()
	load_checkpoint.call_deferred()

func emitter(title: String, stream: AudioStream, volume: float) -> AudioStreamPlayer3D:
	var sound := AudioStreamPlayer3D.new()
	sound.name = title
	sound.bus = &"ShipRadio"
	sound.stream = stream
	sound.volume_db = volume
	sound.unit_size = 2.5
	sound.max_distance = 15
	add_child(sound)
	sound.global_position = ship.get_node("TripoRadio").global_position + Vector3.UP * 0.2
	return sound

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		application_focused = false
		_dragging = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		application_focused = true
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_checkpoint()

func _process(delta: float) -> void:
	if application_focused and stage == Stage.NAV_CHECK and not _navigation_announced and not _navigation_cue_pending and bool(ship.get("powered")) and not cinematic and not player.eva_mode:
		_navigation_cue_pending = true
		get_tree().create_timer(2.0).timeout.connect(_announce_navigation)

	if not application_focused: return
	if stage == Stage.ARRIVED: _maybe_begin_late_story()
	if _note_toggle_pending and mode in ["radio", "nav"] and not _key_busy and not (_replay_tween and _replay_tween.is_running()):
		_note_toggle_pending = false
		_toggle_station_note()
	if mode == "radio" and _hand_anchor == ui.knob and _hand_amount > 0.98:
		_advance_dial(delta)
	playtime += delta
	_last_save += delta
	if _last_save > 15.0:
		_last_save = 0
		save_checkpoint()
	if stage == Stage.REPAIR and bool(solar.get("complete")): _solar_repaired()
	if stage == Stage.SIGNAL and bool(ship.get("powered")) and not _signal_announced and not player.eva_mode:
		_signal_announced = true
		_radio_ping.play()
		ship.call("show_message", "РАДИО: НЕСУЩАЯ ЦУП. ПРИЁМНИК — В ОТСЕКЕ ЭКИПАЖА.", 6.0)
	if stage == Stage.DELAYED_SIGNAL and bool(ship.get("powered")) and not _signal_announced and not player.eva_mode:
		_signal_announced = true
		_radio_ping.play()
	if not bool(ship.get("powered")):
		if _receiving:
			_receiving = false
			_morse.stop()
		lock_time = 0
		_noise.stop()
		if mode in ["radio", "nav"]: exit_focus()
	elif mode == "radio" and _can_receive_packet() and not packet_received and not _receiving:
		var distance := absf(frequency - FREQUENCY)
		_noise.volume_db = lerpf(-15, -40, clampf(1.0 - distance / 0.6, 0, 1))
		if not _noise.playing: _noise.play()
		if distance <= 0.025:
			lock_time += delta
		else:
			lock_time = 0
		if lock_time >= LOCK_SECONDS: _begin_receive()
	elif mode == "radio" and stage in [Stage.NAV_CHECK, Stage.LINK_REPAIR]:
		_noise.volume_db = -20
		if not _noise.playing: _noise.play()
	ui.set_powered(bool(ship.get("powered")))
	if mode == "radio":
		ship.get("_hud_prompt").set("text", "ЛКМ / Пробел — повтор · Tab — запись · E / Esc — отойти" if packet_received else "ЛКМ + мышь / колесо — частота · E / Esc — отойти")
		if _late_active():
			var archive_hint := str(late_story.call("radio_prompt"))
			if not archive_hint.is_empty(): ship.get("_hud_prompt").set("text", archive_hint)
	elif mode == "nav":
		ship.get("_hud_prompt").set("text", "ЛКМ — клавиши пульта · Tab — запись · E / Esc — отойти")
	elif mode in ["card", "record", "journal"]:
		ship.get("_hud_prompt").set("text", "E / Esc — опустить запись")
	if _hand.visible:
		# Evaluate after station tweens so the skin touches this frame's control.
		_update_station_hand.call_deferred()
	_left_hand.visible = ui.panel.visible
	if _left_hand.visible:
		_left_hand.call("set_grip", 0.30)
		_left_hand.call("place_fingertip", ui.panel.global_transform * Vector3(-0.155, -0.185, 0.005), player.camera.global_basis * Basis.from_euler(Vector3(0.1, -0.05, -0.08)))
		_left_hand.call("attach_shoulder", player.camera.global_transform * Vector3(-0.20, -0.22, 0.05))
	if stage == Stage.OXYGEN:
		ui.oxygen.text = "%02d:%02d" % [int(ceil(oxygen_system.remaining)) / 60, int(ceil(oxygen_system.remaining)) % 60]
	elif stage >= Stage.COMPLETE: ui.oxygen.text = "НОРМА"

func objective_text() -> String:
	if _late_active(): return str(late_story.call("objective_text"))
	match stage:
		Stage.SIGNAL: return "ЦУП · Настройте приёмник в отсеке экипажа"
		Stage.COORDINATES: return "КУРС · Расшифруйте пакет и введите X / Y / Z в пилотской · Tab — запись"
		Stage.COURSE_SET: return "КУРС ПРИНЯТ · Лягте в капсулу в камбузе"
		Stage.OXYGEN: return "КИСЛОРОД · Продуйте штатный фильтр в реакторном отсеке"
		Stage.COMPLETE: return "КИСЛОРОД В НОРМЕ · Цикл восстановлен"
		Stage.NAV_CHECK: return "ПРОВЕРЬТЕ НАВИГАЦИЮ В ПИЛОТСКОЙ"
		Stage.LINK_REPAIR:
			if not player.eva_mode: return "АНТЕННА · Выйдите через шлюз к левому борту"
			return str(_antenna.call("next_task")) if is_instance_valid(_antenna) else "АНТЕННА · Проверьте узел связи на левом борту"
		Stage.DELAYED_SIGNAL: return "СВЯЗЬ ВОССТАНОВЛЕНА · Примите новый пакет на радио в отсеке экипажа"
		Stage.DELAYED_COORDINATES: return "КУРС · Расшифруйте пакет и введите X / Y / Z в пилотской · Tab — запись"
		Stage.DELAYED_COURSE_SET: return "КУРС ПРИНЯТ · Лягте в капсулу в камбузе"
	return ""

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if cinematic:
			get_viewport().set_input_as_handled()
			return
		if not mode.is_empty() and (player._is_key(event, KEY_ESCAPE) or player._is_key(event, KEY_E)):
			exit_focus()
			get_viewport().set_input_as_handled()
		elif mode in ["radio", "nav"] and player._is_key(event, KEY_TAB):
			_toggle_station_note()
			get_viewport().set_input_as_handled()
		elif mode == "radio" and not packet_received and not _receiving:
			if player._is_key(event, KEY_A) or player._is_key(event, KEY_LEFT):
				tune(_requested_frequency - 0.01)
				get_viewport().set_input_as_handled()
			elif player._is_key(event, KEY_D) or player._is_key(event, KEY_RIGHT):
				tune(_requested_frequency + 0.01)
				get_viewport().set_input_as_handled()
		elif mode == "radio" and player._is_key(event, KEY_SPACE):
			replay()
			get_viewport().set_input_as_handled()
		elif mode == "nav":
			var digit := -1
			var code: int = event.physical_keycode if event.physical_keycode else event.keycode
			if code >= KEY_0 and code <= KEY_9: digit = code - KEY_0
			elif code >= KEY_KP_0 and code <= KEY_KP_9: digit = code - KEY_KP_0
			if digit >= 0: enter_digit(str(digit))
			elif player._is_key(event, KEY_BACKSPACE): erase_digit()
			elif player._is_key(event, KEY_ENTER) or player._is_key(event, KEY_KP_ENTER):
				queue_station_key("enter")
			get_viewport().set_input_as_handled()
	if mode == "nav" and event is InputEventMouseMotion:
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if not ui.panel.visible and not _key_at_screen(event.position).is_empty() else Input.CURSOR_ARROW)
	if mode == "nav" and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var key := _key_at_screen(event.position) if not ui.panel.visible else ""
		if not key.is_empty(): queue_station_key(key)
		get_viewport().set_input_as_handled()
	if mode == "radio" and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if packet_received:
			if event.pressed: replay()
		else: _dragging = event.pressed
		get_viewport().set_input_as_handled()
	if mode == "radio" and event is InputEventMouseMotion and _dragging and not packet_received and not _receiving:
		tune(_requested_frequency + event.relative.x * 0.004)
		get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.pressed and mode == "radio" and not packet_received and not _receiving:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			tune(_requested_frequency + (0.01 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.01))
			get_viewport().set_input_as_handled()

func _key_at_screen(point: Vector2) -> String:
	var origin := player.camera.project_ray_origin(point)
	var direction := player.camera.project_ray_normal(point)
	for key: String in ui.keys:
		var part := ui.keys[key] as Node3D
		if not part: continue
		var normal := part.global_basis.y.normalized()
		var plane := Plane(normal, part.global_position + normal * 0.012)
		var hit: Variant = plane.intersects_ray(origin, direction)
		if hit == null: continue
		var local := part.to_local(hit)
		if absf(local.x) <= 0.035 and absf(local.z) <= 0.019: return key
	return ""

func _reading_pose() -> Transform3D:
	var pose := _station_pose
	pose.origin += pose.basis.z * 0.35
	return pose

func _toggle_station_note() -> void:
	if _key_busy or (_replay_tween and _replay_tween.is_running()):
		_note_toggle_pending = not _note_toggle_pending
		return
	if _camera_tween and _camera_tween.is_valid(): _camera_tween.kill()
	if _note_camera_tween and _note_camera_tween.is_valid(): _note_camera_tween.kill()
	var opening := not ui.note_open
	if opening:
		if _hand_tween and _hand_tween.is_valid(): _hand_tween.kill()
		_hand.hide()
		_hand_anchor = null
		ui.raise_note()
	else: ui.lower_note()
	var start := player.camera.global_transform
	var goal := _reading_pose() if opening else _station_pose
	_note_camera_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_note_camera_tween.tween_method(func(t: float): player.camera.global_transform = start.interpolate_with(goal, t), 0.0, 1.0, 0.35)
	if not opening and mode == "radio":
		_note_camera_tween.tween_callback(func(): reach_station_part(ui.knob, -1))

func tune(value: float) -> void:
	_requested_frequency = snappedf(clampf(value, 144.80, 146.80), 0.01)
	if mode != "radio":
		frequency = _requested_frequency
		ui.set_frequency(frequency)

func _advance_dial(delta: float) -> void:
	_dial_sound_cooldown = maxf(0.0, _dial_sound_cooldown - delta)
	if _dial_phase > 0:
		_dial_clock += delta
		match _dial_phase:
			1:
				var t := smoothstep(0.0, 0.11, _dial_clock)
				_dial_lift = 0.025 * t
				_dial_closure = lerpf(1.0, 0.3, t)
				if t >= 1.0:
					_dial_release_roll = _dial_roll
					_dial_phase = 2
					_dial_clock = 0
			2:
				var t := smoothstep(0.0, 0.16, _dial_clock)
				_dial_roll = lerpf(_dial_release_roll, 0.0, t)
				if t >= 1.0:
					_dial_phase = 3
					_dial_clock = 0
			3:
				var t := smoothstep(0.0, 0.13, _dial_clock)
				_dial_lift = 0.025 * (1.0 - t)
				_dial_closure = lerpf(0.3, 1.0, t)
				if t >= 1.0: _dial_phase = 0
		return
	if packet_received or _receiving: return
	var next := move_toward(frequency, _requested_frequency, 2.0 * delta)
	var turn := -(next - frequency) * deg_to_rad(60)
	if absf(_dial_roll + turn) > 0.78:
		# The dial stops while the fingers release and take a fresh grip.
		_dial_phase = 1
		_dial_clock = 0
		return
	_dial_roll += turn
	_dial_sound_distance += absf(next - frequency)
	if _dial_sound_distance >= 0.04 and _dial_sound_cooldown <= 0.0:
		ship.call("play_foley", "radio_dial", ui.knob)
		_dial_sound_distance = 0.0
		_dial_sound_cooldown = 0.08
	frequency = next
	ui.set_frequency(frequency)

func _update_station_hand() -> void:
	if not _hand.visible: return
	if mode == "radio" and _hand_anchor == ui.knob:
		var normal := ui.knob.global_basis.z.normalized()
		var right := Vector3.UP.cross(normal).normalized()
		var up := normal.cross(right).normalized()
		var grip_basis := Basis(normal, deg_to_rad(25) + _dial_roll) * Basis(right, normal, -up)
		var origin := ui.knob.global_position + normal * (-0.008 + _dial_lift)
		_hand.call("place_grip", Transform3D(grip_basis, origin), "knob", _hand_amount, player.camera, _dial_closure)
	else:
		var target := _hand_target
		var normal := Vector3.UP
		if _hand_anchor:
			normal = _hand_anchor.global_basis.y.normalized()
			target = _hand_anchor.global_position + normal * (0.012 if mode == "nav" else 0.004)
		_hand.call("place_press", target, normal, _hand_amount, player.camera)

func interact(action: String) -> void:
	if cinematic: return
	if _late_active() and bool(late_story.call("handle_interaction", action)): return
	if action.begins_with("oxygen_"):
		oxygen_system.use_control(action)
		return
	if stage >= Stage.NAV_CHECK and _interact_delayed(action): return
	match action:
		"radio_replay":
			if mode.is_empty(): enter_focus("radio")
			replay()
		"radio_card": enter_focus("card")
		"radio_record": enter_focus("record")
		"radio":
			if not ship.get("powered"):
				ship.call("show_message", "ПРИЁМНИК НЕ ПОЛУЧАЕТ ПИТАНИЯ.")
			elif not solar.get("complete"):
				ship.call("show_message", "СИГНАЛ ТОНЕТ В ПОМЕХАХ. ВОССТАНОВИТЕ ЛИНИЮ СБ-2.")
			else: enter_focus("radio")
		"nav":
			if not ship.get("powered"):
				ship.call("show_message", "КОНСОЛЬ ОБЕСТОЧЕНА.")
			elif not solar.get("complete"): solar.call("diagnose")
			elif not packet_received: ship.call("show_message", "НЕТ ДАННЫХ КУРСА. ПРИМИТЕ ПАКЕТ НА РАДИО В ОТСЕКЕ ЭКИПАЖА.")
			elif stage >= Stage.OXYGEN: ship.call("show_message", "ПЕРЕХОД ЗАВЕРШЁН. КУРС В АРХИВЕ. ОТПРАВЛЕНО РАНЬШЕ ТЕКУЩЕГО ВРЕМЕНИ БОРТА.")
			else: enter_focus("nav")
		"capsule":
			if stage == Stage.COURSE_SET:
				save_checkpoint()
				exit_focus(true)
				sleep_sequence.begin(false)
			elif stage == Stage.OXYGEN: ship.call("show_message", "КАПСУЛА: АВАРИЙНОЕ ПРОБУЖДЕНИЕ. СНАЧАЛА ВОССТАНОВИТЕ КИСЛОРОД.")
			else: ship.call("show_message", "КАПСУЛА: СНАЧАЛА ПРИМИТЕ И ЗАДАЙТЕ КУРС В ПИЛОТСКОЙ.")
		"oxygen":
			ship.call("show_message", oxygen_system.next_task() if stage == Stage.OXYGEN else "КИСЛОРОД: ДАВЛЕНИЕ В НОРМЕ.")

func _solar_repaired() -> void:
	if stage != Stage.REPAIR: return
	stage = Stage.SIGNAL
	stage_changed.emit()
	save_checkpoint()

func _begin_receive() -> void:
	if not _can_receive_packet() or packet_received: return
	_receiving = true
	_noise.stop()
	_morse.play()

func _packet_finished() -> void:
	if not _receiving: return
	_receiving = false
	if _late_active():
		late_story.call("packet_finished")
		return
	packet_received = true
	stage = Stage.DELAYED_COORDINATES if stage == Stage.DELAYED_SIGNAL else Stage.COORDINATES
	stage_changed.emit()
	ui.show_mode(mode, true, UI.encode(COORDINATES), frequency)
	if stage == Stage.DELAYED_COORDINATES:
		_refresh_delayed_readout()
	else:
		ship.call("show_message", "ПАКЕТ ЦУП ЗАПИСАН. РАСШИФРУЙТЕ ТРИ ЦИФРЫ И ЗАДАЙТЕ КУРС. Tab — ЗАПИСЬ.", 7.0)
	save_checkpoint()

func replay() -> void:
	if packet_received:
		if _replay_tween and _replay_tween.is_running(): return
		if _note_camera_tween and _note_camera_tween.is_valid(): _note_camera_tween.kill()
		var reading := ui.note_open
		if reading: ui.lower_note(true)
		var button := ui.replay_button
		button.position.y = _replay_home_y
		if mode == "radio":
			reach_station_part(button, 0.35)
			_replay_tween = create_tween()
			var start := player.camera.global_transform
			var target := button.global_position
			var eye := target + Vector3(-0.39, 0.20, 0.15)
			var pose := Transform3D(Basis.looking_at((target - eye).normalized()), eye)
			_replay_tween.tween_method(func(t: float): player.camera.global_transform = start.interpolate_with(pose, t), 0.0, 1.0, 0.26)
			_replay_tween.tween_callback(func():
				ship.call("play_foley", "radio_button", button)
				_morse.play())
			_replay_tween.tween_property(button, "position:y", _replay_home_y - 0.006, 0.1)
			_replay_tween.tween_property(button, "position:y", _replay_home_y, 0.15)
			var return_pose := _reading_pose() if reading else _radio_pose
			_replay_tween.tween_method(func(t: float): player.camera.global_transform = pose.interpolate_with(return_pose, t), 0.0, 1.0, 0.26)
			if reading: _replay_tween.tween_callback(ui.raise_note)
		else: _morse.play()

func submit_course(values: PackedStringArray) -> bool:
	if _late_active(): return bool(late_story.call("submit_course", values))
	if not packet_received or not bool(ship.get("powered")) or stage not in [Stage.COORDINATES, Stage.COURSE_SET, Stage.DELAYED_COORDINATES, Stage.DELAYED_COURSE_SET]: return false
	var correct := values == COORDINATES
	if not correct:
		ship.call("play_foley", "terminal_error", ui.keypad)
		ui.nav_status.text = "СВЕРЬТЕ ЗАПИСЬ МОРЗЕ"
		return false
	course_set = true
	ship.call("play_foley", "terminal_confirm", ui.keypad)
	stage = Stage.DELAYED_COURSE_SET if stage >= Stage.DELAYED_COORDINATES else Stage.COURSE_SET
	ui.set_nav_values(values, entry_axis, true)
	if stage == Stage.DELAYED_COURSE_SET: _refresh_delayed_readout()
	stage_changed.emit()
	save_checkpoint()
	return true

func enter_focus(station: String) -> void:
	if not mode.is_empty(): exit_focus(true)
	if player.eva_mode or cinematic: return
	mode = station
	journal_open = station == "journal"
	_camera_saved = player.camera.global_transform
	_saved_fov = player.camera.fov
	player.is_interacting = true
	player.interacting_object = null
	player.camera_position_managed = true
	player.velocity = Vector3.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if station == "nav" else Input.MOUSE_MODE_CAPTURED
	var hud := ship.get_node_or_null("Hud") as CanvasLayer
	if hud: hud.show()
	var prompt: Label = ship.get("_hud_prompt")
	prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt.offset_left = -700
	prompt.offset_right = 700
	prompt.offset_top = -65
	prompt.offset_bottom = -27
	prompt.add_theme_font_size_override("font_size", 19)
	ship.get("_hud_message").hide()
	ship.get("_flashlight_hint").hide()
	ui.show_mode(mode, packet_received, UI.encode(COORDINATES), frequency)
	if station == "nav":
		player.camera.fov = 80.0
		ui.set_nav_values(entered, entry_axis, course_set)
	var target := ui.knob.global_position if station == "radio" else Vector3(-0.88, 1.16, 0.70)
	var eye := target + Vector3(-0.38, 0.20, 0) if station == "radio" else Vector3(-0.78, 1.40, 1.05)
	# Read-only late diagnostics centre the native CRT; normal course entry keeps its original view.
	if station == "nav" and _late_active() and int(late_story.get("stage")) != 3:
		player.camera.fov = 68.0
		target = Vector3(-0.99, 1.24, 0.78)
	if station in ["card", "record"]:
		var paper := ui.get("_paper_card" if station == "card" else "_paper_record") as Node3D
		target = paper.global_position
		eye = target + Vector3(-0.25, 0.35, 0)
	if station != "journal":
		var pose := Transform3D(Basis.looking_at((target - eye).normalized()), eye)
		_station_pose = pose
		if station == "radio": _radio_pose = pose
		_camera_tween = create_tween()
		_camera_tween.tween_method(func(t: float): player.camera.global_transform = _camera_saved.interpolate_with(pose, t), 0.0, 1.0, 0.42).set_trans(Tween.TRANS_SINE)
	if stage >= Stage.NAV_CHECK: _refresh_delayed_readout()
	if station == "radio": reach_station_part(ui.knob, -1)
	if station == "radio":
		_requested_frequency = frequency
		_dial_roll = 0
		_dial_phase = 0
		_dial_lift = 0
		_dial_closure = 1
		_dial_sound_distance = 0
		_dial_sound_cooldown = 0

func exit_focus(immediate := false) -> void:
	nav_buffer.close()
	if mode.is_empty(): return
	if _camera_tween and _camera_tween.is_valid(): _camera_tween.kill()
	if _note_camera_tween and _note_camera_tween.is_valid(): _note_camera_tween.kill()
	if _replay_tween and _replay_tween.is_valid(): _replay_tween.kill()
	ui.replay_button.position.y = _replay_home_y
	_key_generation += 1
	_key_queue.clear()
	_key_busy = false
	_note_toggle_pending = false
	mode = ""
	journal_open = false
	_dragging = false
	ui.lower_note(immediate)
	_hand.hide()
	_hand_anchor = null
	_noise.stop()
	player.camera.global_transform = _camera_saved
	player.camera.fov = _saved_fov
	player.camera_position_managed = false
	player.is_interacting = false
	player.interacting_object = null
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	var hud := ship.get_node_or_null("Hud") as CanvasLayer
	if hud: hud.show()
	var prompt: Label = ship.get("_hud_prompt")
	prompt.set_anchors_preset(Control.PRESET_CENTER)
	prompt.offset_left = -300
	prompt.offset_right = 300
	prompt.offset_top = 40
	prompt.offset_bottom = 80
	prompt.add_theme_font_size_override("font_size", 22)
	ship.get("_hud_message").show()
	if not immediate: save_checkpoint()

func toggle_journal() -> void:
	if cinematic or player.eva_mode: return
	if journal_open: exit_focus()
	elif mode.is_empty() and not player.is_interacting: enter_focus("journal")

func _woke_up() -> void:
	if _late_active():
		late_story.call("woke_up")
		return
	if stage == Stage.DELAYED_SLEEP:
		stage = Stage.ARRIVED
		_maybe_begin_late_story()
		_refresh_delayed_readout()
		stage_changed.emit()
		save_checkpoint()
		return
	stage = Stage.OXYGEN
	stage_changed.emit()
	oxygen_system.start_timer()
	save_checkpoint()

func _oxygen_expired() -> void:
	exit_focus(true)
	var checkpoint := get_state()
	checkpoint["oxygen"] = {"failed":true, "remaining":oxygen_system.reserve_seconds, "isolated":false, "door_closed":false, "purged":false, "complete":false}
	_store_checkpoint(checkpoint)
	sleep_sequence.begin(true)

func _oxygen_repaired() -> void:
	if _restoring or stage >= Stage.NAV_CHECK: return
	stage = Stage.COMPLETE
	stage_changed.emit()
	ship.call("show_message", "КИСЛОРОДНЫЙ ЦИКЛ ВОССТАНОВЛЕН. ДАВЛЕНИЕ СТАБИЛЬНО.\nПРОВЕРЬТЕ НАВИГАЦИЮ В ПИЛОТСКОЙ.", 10.0)
	save_checkpoint()
	# recorded is a legacy slice marker; only LateStory records a new full-game result.
	_start_delayed_course()

func apply_transition_view() -> void:
	if _late_active() and bool(late_story.call("apply_transition_view")): return
	var arrival: Dictionary = _chapter_data.get("arrival_view", {}) if stage in [Stage.DELAYED_SLEEP, Stage.ARRIVED] else {}
	var destination: Array = arrival.get("position", [-85, -12, -360])
	var scale_factor := float(arrival.get("scale", 0.62))
	var ring_angles: Array = arrival.get("ring_rotation", [24, 0, -18])
	var planet := ship.get_node_or_null("WindowPlanet") as Node3D
	var ring := ship.get_node_or_null("WindowPlanetRing") as Node3D
	if planet:
		planet.position = Vector3(float(destination[0]), float(destination[1]), float(destination[2]))
		planet.scale = Vector3.ONE * scale_factor
	if ring:
		ring.position = Vector3(float(destination[0]), float(destination[1]), float(destination[2]))
		ring.scale = Vector3.ONE * scale_factor
		ring.rotation_degrees = Vector3(float(ring_angles[0]), float(ring_angles[1]), float(ring_angles[2]))

func get_state() -> Dictionary:
	var safe_position := player.global_position
	if player.eva_mode or cinematic: safe_position = Vector3(0, 0.05, 11.6)
	var snapshot := {"format":"shuttle_signal_v1", "stage":stage, "packet":packet_received, "course":course_set, "entered":Array(entered), "axis":entry_axis, "frequency":frequency, "powered":ship.get("powered"), "reactor_ready":ship.get("_reactor_ready"), "wiring":ship.get("_breaker_wiring").call("get_repair_state"), "solar":solar.call("get_repair_state"), "oxygen":oxygen_system.get_state(), "position":[safe_position.x, safe_position.y, safe_position.z], "playtime":playtime, "recorded":_completion_recorded}

	if is_instance_valid(_antenna): _antenna_snapshot = _antenna.call("get_state").duplicate(true)
	if is_instance_valid(late_story): snapshot["late_story"] = late_story.call("get_state")
	snapshot["nav_buffer"] = nav_buffer.get_state()
	snapshot["delayed_course"] = {"version":1, "navigation_checked":_navigation_checked, "antenna":_antenna_snapshot.duplicate(true)}
	return snapshot

func restore_state(state: Dictionary) -> void:
	_navigation_announced = false
	if is_instance_valid(_navigation_cue): _navigation_cue.stop()
	_restoring = true
	if is_instance_valid(late_story): late_story.set("active", false)
	exit_focus(true)
	nav_buffer.restore_state(state.get("nav_buffer",{}))
	_receiving = false
	_morse.stop()
	_noise.stop()
	lock_time = 0
	stage = clampi(int(state.get("stage", 0)), Stage.REPAIR, Stage.ARRIVED)
	# A cinematic is never a resumable checkpoint; return to its accepted course.
	if stage == Stage.DELAYED_SLEEP: stage = Stage.DELAYED_COURSE_SET
	var continuation: Dictionary = state.get("delayed_course", {})
	_navigation_checked = bool(continuation.get("navigation_checked", stage >= Stage.LINK_REPAIR))
	_antenna_snapshot = continuation.get("antenna", {}).duplicate(true)
	COORDINATES = PackedStringArray(_chapter_data.get("coordinates", ["2", "8", "1"])) if stage >= Stage.DELAYED_SIGNAL else PackedStringArray(["2", "8", "1"])
	_morse.stream = AUDIO.morse(COORDINATES)
	packet_received = bool(state.get("packet", false))
	course_set = bool(state.get("course", false))
	if stage == Stage.DELAYED_SIGNAL:
		packet_received = false
		course_set = false
	elif stage == Stage.DELAYED_COORDINATES:
		packet_received = true
		course_set = false
	elif stage in [Stage.DELAYED_COURSE_SET, Stage.ARRIVED]:
		packet_received = true
		course_set = true
	frequency = clampf(float(state.get("frequency", 145.10)), 144.80, 146.80)
	playtime = float(state.get("playtime", 0))
	_completion_recorded = bool(state.get("recorded", false))
	entered = PackedStringArray(state.get("entered", ["", "", ""]))
	if entered.size() != 3: entered = PackedStringArray(["", "", ""])
	if course_set: entered = COORDINATES.duplicate()
	entry_axis = clampi(int(state.get("axis", 0)), 0, 2)
	if not course_set:
		for value in entered:
			if value.length() > 1:
				entered = PackedStringArray(["", "", ""])
				entry_axis = 0
				break
	ui.show_mode("", packet_received, UI.encode(COORDINATES), frequency)
	ui.set_nav_values(entered, entry_axis, course_set)
	ship.set("_reactor_ready", bool(state.get("reactor_ready", false)))
	ship.get("_breaker_wiring").call("restore_repair_state", state.get("wiring", {}))
	ship.call("set_powered", bool(state.get("powered", false)))
	solar.call("restore_repair_state", state.get("solar", {}))
	oxygen_system.restore_state(state.get("oxygen", {}))
	var point: Array = state.get("position", [0, 0.05, 11.6])
	if point.size() == 3:
		player.global_position = Vector3(clampf(float(point[0]), -1.6, 1.6), maxf(0.04, float(point[1])), clampf(float(point[2]), 1.6, 32.4))
	if stage >= Stage.OXYGEN: apply_transition_view()
	_bind_antenna()
	if is_instance_valid(_antenna):
		_antenna.call("restore_state", _antenna_snapshot)
		_antenna.call("set_enabled", stage == Stage.LINK_REPAIR)
	_ensure_late_story()
	if stage == Stage.ARRIVED and is_instance_valid(late_story): late_story.call("restore_state", state.get("late_story", {}))
	elif is_instance_valid(late_story): late_story.call("deactivate")
	if stage == Stage.COMPLETE: _start_delayed_course()
	_refresh_delayed_readout()
	_restoring = false
	# Power restoration happens before the nested story. Refresh its objective now.
	stage_changed.emit()
	if stage == Stage.OXYGEN: sleep_sequence.begin(true, false)
	elif stage == Stage.LINK_REPAIR: _antenna_repaired()
	if stage >= Stage.NAV_CHECK: save_checkpoint()

func save_checkpoint() -> void:
	if _restoring or cinematic or not is_instance_valid(oxygen_system): return
	_store_checkpoint(get_state())

func _store_checkpoint(state: Dictionary) -> void:
	var db := get_node_or_null("/root/ProfileDB")
	if db and int(db.get("active_profile_id")) > 0:
		var chapter := int(late_story.call("chapter_index")) if _late_active() else (3 if stage >= Stage.NAV_CHECK else (2 if stage >= Stage.OXYGEN else 1))
		var signals_count := int(late_story.get("signals_found")) if _late_active() else (1 if packet_received else 0)
		db.call("save_progress", chapter, stage, playtime, signals_count, state)

func load_checkpoint() -> void:
	var db := get_node_or_null("/root/ProfileDB")
	if db and bool(db.get("resume_requested")):
		db.set("resume_requested", false)
		var saved: Dictionary = db.call("load_progress")
		var payload: Dictionary = saved.get("payload", {})
		if payload.get("format", "") == "shuttle_signal_v1": restore_state(payload)

func enter_digit(digit: String) -> void:
	queue_station_key(digit)

func _apply_digit(digit: String) -> void:
	if course_set: return
	if entered[entry_axis].length() >= 1: entered[entry_axis] = ""
	entered[entry_axis] += digit
	if entered[entry_axis].length() >= 1 and entry_axis < 2: entry_axis += 1
	ui.set_nav_values(entered, entry_axis)

func erase_digit() -> void:
	queue_station_key("back")

func _apply_erase() -> void:
	if course_set: return
	if entered[entry_axis].is_empty() and entry_axis > 0: entry_axis -= 1
	entered[entry_axis] = entered[entry_axis].left(maxi(0, entered[entry_axis].length() - 1))
	ui.set_nav_values(entered, entry_axis)

func queue_station_key(key: String) -> void:
	if not nav_buffer.accepts_key(key):
		if _late_active():
			if mode != "nav" or not bool(late_story.call("allows_key",key)): return
		elif mode != "nav" or course_set or stage not in [Stage.COORDINATES, Stage.DELAYED_COORDINATES]: return
	if _key_queue.size() < 12: _key_queue.append(key)
	if not _key_busy: _play_next_key()

func _play_next_key() -> void:
	if _key_queue.is_empty() or mode != "nav":
		_key_busy = false
		return
	_key_busy = true
	var key: String = _key_queue.pop_front()
	var generation := _key_generation
	var part := ui.keys.get(key) as Node3D
	if part: reach_station_part(part, -1)
	await get_tree().create_timer(0.24).timeout
	if generation != _key_generation or mode != "nav": return
	ui.press_key(key)
	ship.call("play_foley", "key", part if part else ui.keypad)
	if not nav_buffer.handle_key(key):
		if key == "enter": submit_course(entered)
		elif key == "back": _apply_erase()
		else: _apply_digit(key)
	await get_tree().create_timer(0.18).timeout
	if generation != _key_generation or mode != "nav": return
	if _key_queue.is_empty():
		if _hand_tween and _hand_tween.is_valid(): _hand_tween.kill()
		_hand_tween = create_tween()
		_hand_tween.tween_property(self, "_hand_amount", 0.0, 0.20)
		_hand_tween.tween_callback(_hand.hide)
	_play_next_key()

func reach_station_part(part: Node3D, release_after: float) -> void:
	if _hand_tween and _hand_tween.is_valid(): _hand_tween.kill()
	_hand_anchor = part
	_hand_amount = 0
	_hand.show()
	_hand_tween = create_tween()
	_hand_tween.tween_property(self, "_hand_amount", 1.0, 0.22)
	if release_after >= 0:
		_hand_tween.tween_interval(release_after)
		_hand_tween.tween_property(self, "_hand_amount", 0.0, 0.22)
		_hand_tween.tween_callback(func():
			if mode == "radio" and not ui.note_open:
				_hand_anchor = ui.knob
				_hand_amount = 1.0
			else: _hand.hide())


func _load_delayed_course_data() -> void:
	if not FileAccess.file_exists(delayed_course_data_path):
		push_error("Delayed course data is missing: " + delayed_course_data_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(delayed_course_data_path))
	if not parsed is Dictionary or parsed.get("coordinates", []).size() != 3:
		push_error("Invalid delayed course data")
		return
	_chapter_data = parsed

func _can_receive_packet() -> bool:
	if _late_active(): return bool(late_story.call("can_receive_packet"))
	return stage in [Stage.SIGNAL, Stage.DELAYED_SIGNAL]

func _start_delayed_course() -> void:
	if stage != Stage.COMPLETE or _chapter_data.is_empty(): return
	stage = Stage.NAV_CHECK
	_navigation_checked = false
	_refresh_delayed_readout()
	stage_changed.emit()
	save_checkpoint()

func inspect_navigation() -> bool:
	if stage != Stage.NAV_CHECK or not bool(ship.get("powered")) or player.eva_mode or cinematic: return false
	_navigation_checked = true
	stage = Stage.LINK_REPAIR
	_bind_antenna()
	if is_instance_valid(_antenna): _antenna.call("set_enabled", true)
	_refresh_delayed_readout()
	stage_changed.emit()
	save_checkpoint()
	return true

func _ship_child_entered(child: Node) -> void:
	if child.name == "AntennaRepair": _bind_antenna.call_deferred()

func _bind_antenna() -> bool:
	if is_instance_valid(_antenna): return true
	var candidate := ship.get_node_or_null("AntennaRepair") as Node3D
	if candidate == null: return false
	for method in ["configure", "get_state", "restore_state", "set_enabled"]:
		if not candidate.has_method(method): return false
	if not candidate.has_signal("repaired") or not candidate.has_signal("changed"): return false
	_antenna = candidate
	_antenna.call("configure", self, ship, player)
	_antenna.connect("repaired", _antenna_repaired)
	_antenna.connect("changed", _antenna_changed)
	if not _antenna_snapshot.is_empty(): _antenna.call("restore_state", _antenna_snapshot)
	_antenna.call("set_enabled", stage == Stage.LINK_REPAIR)
	return true

func _antenna_changed() -> void:
	if _restoring or not is_instance_valid(_antenna): return
	_antenna_snapshot = _antenna.call("get_state").duplicate(true)
	save_checkpoint()

func _antenna_repaired() -> void:
	if _restoring or stage != Stage.LINK_REPAIR or not _navigation_checked: return
	if not is_instance_valid(_antenna) or not bool(_antenna.get("completed")): return
	_antenna_snapshot = _antenna.call("get_state").duplicate(true)
	_antenna.call("set_enabled", false)
	stage = Stage.DELAYED_SIGNAL
	COORDINATES = PackedStringArray(_chapter_data["coordinates"])
	packet_received = false
	course_set = false
	entered = PackedStringArray(["", "", ""])
	entry_axis = 0
	_receiving = false
	_signal_announced = false
	lock_time = 0
	_morse.stop()
	_morse.stream = AUDIO.morse(COORDINATES)
	ui.show_mode(mode, false, UI.encode(COORDINATES), frequency)
	_refresh_delayed_readout()
	stage_changed.emit()
	save_checkpoint()

func _interact_delayed(action: String) -> bool:
	match action:
		"nav":
			if bool(ship.get("powered")):
				inspect_navigation()
				enter_focus("nav")
		"radio", "radio_replay":
			if bool(ship.get("powered")):
				if mode.is_empty(): enter_focus("radio")
				if action == "radio_replay": replay()
		"capsule":
			if stage == Stage.DELAYED_COURSE_SET and oxygen_system.complete and bool(ship.get("powered")):
				save_checkpoint()
				exit_focus(true)
				stage = Stage.DELAYED_SLEEP
				stage_changed.emit()
				sleep_sequence.call("begin", false, true, false)
		"oxygen":
			_refresh_delayed_readout()
		_: return false
	return true

func _refresh_delayed_readout() -> void:
	if nav_buffer.is_open():
		nav_buffer.render()
		return
	if _late_active():
		late_story.call("render_readout")
		return
	if stage < Stage.NAV_CHECK or _chapter_data.is_empty() or not is_instance_valid(ui): return
	if stage == Stage.DELAYED_COORDINATES:
		ui.set_nav_values(entered, entry_axis, false)
		ui.nav_status.text = str(_chapter_data.get("entry_title", ""))
		return
	var key := "navigation_check"
	if stage == Stage.DELAYED_SIGNAL: key = "awaiting_packet"
	elif stage in [Stage.DELAYED_COURSE_SET, Stage.DELAYED_SLEEP]: key = "course_set"
	elif stage == Stage.ARRIVED: key = "arrived"
	var readout: Dictionary = _chapter_data.get("readouts", {}).get(key, {})
	var lines := PackedStringArray(readout.get("lines", []))
	for i in lines.size(): lines[i] = lines[i].format({"course":" / ".join(COORDINATES)})
	ui.call("set_story_readout", str(readout.get("title", "")), lines)
	nav_buffer.decorate()

func _announce_navigation() -> void:
	_navigation_cue_pending = false
	if not application_focused or stage != Stage.NAV_CHECK or _restoring or cinematic or player.eva_mode or not bool(ship.get("powered")): return
	_navigation_announced = true
	_navigation_cue.play()


func _late_active() -> bool:
	return is_instance_valid(late_story) and bool(late_story.get("active"))

func _ensure_late_story() -> void:
	if is_instance_valid(late_story): return
	late_story = ship.get_node_or_null("LateStory")
	if late_story == null:
		var script := load(LATE_SCRIPT_PATH) as Script
		if script == null: return
		late_story = script.new()
		late_story.name = "LateStory"
		late_story.call("configure", self, ship, player)
		ship.add_child(late_story)
	else: late_story.call("configure", self, ship, player)
	late_story.connect("changed", _late_stage_changed)

func _maybe_begin_late_story() -> void:
	if stage != Stage.ARRIVED: return
	_ensure_late_story()
	if not _late_active() and is_instance_valid(late_story) and not bool(late_story.get("completed")):
		late_story.call("begin")

func _late_stage_changed() -> void:
	stage_changed.emit()
	save_checkpoint()
