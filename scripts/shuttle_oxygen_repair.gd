extends Node3D
## Reverse purge using only the original generator's door, knob and button.
signal repaired
signal changed
signal expired
const ARM := preload("res://scripts/interaction_arm.gd")
const FOLEY := preload("res://scripts/shuttle_foley.gd")
const RESERVE_SECONDS := 240.0
const PURGE_SECONDS := 6.0
const DIFFICULTY := preload("res://scripts/difficulty_rules.gd")
var reserve_seconds := RESERVE_SECONDS
var purge_seconds := PURGE_SECONDS
const CLOSED_ANGLE := -1.919862177
var flow: Node
var ship: Node3D
var player: Player
var failed := false
var timer_enabled := false
var remaining := RESERVE_SECONDS
var isolated := false
var door_closed := false
var purged := false
var complete := false
var busy := false
var purge_active := false
var purge_progress := 0.0
var kit: Node3D # Existing generator, never a service add-on.
var valve: Node3D
var door: Node3D
var door_grip: Node3D
var purge_button: Node3D
var control_bodies := {}
var _hand: ARM
var _hand_anchor: Node3D
var _hand_amount := 0.0
var _gesture := ""
var _offset := Vector3.ZERO
var _button_home := Vector3.ZERO
var _camera_saved := Transform3D.IDENTITY
var _action_tween: Tween
var _return_tween: Tween
var _follow := false
var _held := false
var _pressure_value := 1.0
var _materials: Array[ShaderMaterial] = []
var _alarm: AudioStreamPlayer3D
var _breath: AudioStreamPlayer
var _purge_sound: AudioStreamPlayer3D
var _fan_sound: AudioStreamPlayer3D
var _action_sound: AudioStreamPlayer3D
var _foley: FOLEY
var _breath_fade: Tween

func configure(story: Node, hub: Node3D, operator: Player) -> void:
	flow = story
	ship = hub
	player = operator
	var rules := DIFFICULTY.current(hub.get_tree())
	reserve_seconds = float(rules.reserve_seconds)
	purge_seconds = float(rules.purge_seconds)
	remaining = reserve_seconds

func _ready() -> void:
	_foley = ship.get_node("Foley")
	kit = ship.get_node("TripoOxygenGenerator")
	valve = kit.find_child("NativeFlowControl", true, false)
	door = kit.find_child("NativeFilterDoor", true, false)
	purge_button = kit.find_child("NativePurgeButton", true, false)
	assert(valve and door and purge_button, "Native oxygen controls were not imported")
	_button_home = purge_button.position
	door_grip = Marker3D.new()
	door_grip.name = "DoorGrip"
	door.add_child(door_grip)
	door_grip.position = Vector3(0.095, 0.015, 0.172)
	door_grip.rotation.y = deg_to_rad(110)
	_fit_door_contact()
	add_control("oxygen_valve", valve, Vector3(0,0,0.023), Vector3(0.062,0.060,0.050))
	add_control("oxygen_purge", purge_button, Vector3(0,0,0.007), Vector3(0.031,0.029,0.026))
	add_mesh_control("oxygen_door", door)
	var cabinet := kit.find_child("CabinetArt", true, false) as MeshInstance3D
	add_mesh_control("oxygen", cabinet)
	var placeholder := ship.get_node_or_null("OxygenUnit") as CollisionObject3D
	if placeholder: placeholder.collision_layer = 0
	for i in cabinet.mesh.get_surface_count():
		var original := cabinet.get_active_material(i) as BaseMaterial3D
		if not original: continue
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/oxygen_native.gdshader")
		material.set_shader_parameter("base_texture", original.albedo_texture)
		material.set_shader_parameter("base_color", original.albedo_color)
		cabinet.set_surface_override_material(i, material)
		_materials.append(material)
	_hand = ARM.new()
	_hand.name = "RightRepairArm"
	add_child(_hand)
	_hand.configure(load("res://assetss/intro/hands/flight_arm_right.glb"))
	_hand.hide()
	_alarm = AudioStreamPlayer3D.new()
	_alarm.name = "OxygenAlarm"
	_alarm.stream = _foley.stream("oxygen_alarm_loop", true)
	_alarm.bus = &"ShipAlarm"
	_alarm.volume_db = -13
	_alarm.max_db = -11
	_alarm.max_distance = 55
	_alarm.unit_size = 14
	_alarm.attenuation_filter_cutoff_hz = 4000
	kit.add_child(_alarm)
	_purge_sound = AudioStreamPlayer3D.new()
	_purge_sound.name = "ReversePurge"
	_purge_sound.stream = _foley.stream("purge_loop", true)
	_purge_sound.bus = &"ShipFoley"
	_purge_sound.volume_db = -17
	_purge_sound.max_db = -15
	_purge_sound.unit_size = 1.7
	_purge_sound.max_distance = 10
	kit.add_child(_purge_sound)
	_fan_sound = AudioStreamPlayer3D.new()
	_fan_sound.name = "NativeFilterRunning"
	_fan_sound.stream = _foley.stream("filter_run_loop", true)
	_fan_sound.bus = &"ShipAmbience"
	_fan_sound.volume_db = -24
	_fan_sound.max_db = -22
	_fan_sound.unit_size = 1.1
	_fan_sound.max_distance = 6
	kit.add_child(_fan_sound)
	_breath = AudioStreamPlayer.new()
	_breath.stream = get_node("/root/GameAudio").stream("suit_breath",true)
	_breath.bus = &"ShipSuit"
	_breath.volume_db = -30
	add_child(_breath)
	ship.connect("power_changed", _sync_machine_audio.unbind(1))
	_sync()

func set_display_texture(texture: Texture2D) -> void:
	for material in _materials: material.set_shader_parameter("reserve_display", texture)

func add_control(action: String, pivot: Node3D, at: Vector3, size: Vector3) -> void:
	var body := _control_body(action)
	pivot.add_child(body)
	body.position = at
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)

func _control_body(action: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = action + "Control"
	body.set_script(preload("res://scripts/shuttle_interactable.gd"))
	body.set("hub", ship)
	body.set("action_id", action)
	control_bodies[action] = body
	return body

func add_mesh_control(action: String, pivot: Node3D) -> void:
	var body := _control_body(action)
	pivot.add_child(body)
	var meshes: Array[MeshInstance3D] = []
	if pivot is MeshInstance3D: meshes.append(pivot)
	for child: MeshInstance3D in pivot.find_children("*", "MeshInstance3D", true, false): meshes.append(child)
	for mesh in meshes:
		var shape := CollisionShape3D.new()
		shape.shape = mesh.mesh.create_trimesh_shape()
		body.add_child(shape)
		shape.global_transform = mesh.global_transform

func next_task() -> String:
	if complete: return "КИСЛОРОД: ДАВЛЕНИЕ В НОРМЕ."
	if not failed: return "КИСЛОРОД: ЦИКЛ РАБОТАЕТ."
	if not isolated and not purged: return "ПЕРЕКРОЙТЕ ПОДАЧУ РОДНОЙ РУЧКОЙ СПРАВА ОТ ПЕРЕКЛЮЧАТЕЛЕЙ."
	if not door_closed: return "ЗАКРОЙТЕ КРУГЛУЮ КРЫШКУ ФИЛЬТРА."
	if not purged: return "УДЕРЖИВАЙТЕ E НА КНОПКЕ ПРОДУВКИ ДО ВОССТАНОВЛЕНИЯ ДАВЛЕНИЯ."
	return "ПРОДУВКА ЗАВЕРШЕНА. ВЕРНИТЕ РУЧКУ ПОДАЧИ В РАБОЧЕЕ ПОЛОЖЕНИЕ."

func _sync() -> void:
	ship.call("set_oxygen_alarm",failed and not complete)
	_sync_machine_audio()
	valve.rotation.z = -PI * 0.25 if isolated else 0.0
	door.rotation.y = CLOSED_ANGLE if door_closed else 0.0
	purge_button.position = _button_home
	control_bodies.oxygen_valve.set("prompt", "[E] Рабочий режим" if isolated else "[E] Перекрыть подачу")
	control_bodies.oxygen_door.set("prompt", "Крышка закрыта" if door_closed else "[E] Закрыть крышку фильтра")
	control_bodies.oxygen_purge.set("prompt", "Продувка завершена" if purged else "[Удерживать E] Обратная продувка")
	control_bodies.oxygen.set("prompt", "[E] Кислородный узел")

func _sync_machine_audio() -> void:
	var powered := bool(ship.get("powered"))
	var alarmed := failed and not complete and powered
	if alarmed and not _alarm.playing: _alarm.play()
	elif not alarmed: _alarm.stop()
	var running := powered and not failed and not purge_active
	if running and not _fan_sound.playing: _fan_sound.play()
	elif not running: _fan_sound.stop()

func fail_system(reset_progress := true) -> void:
	if _breath_fade and _breath_fade.is_valid(): _breath_fade.kill()
	failed = true
	complete = false
	timer_enabled = false
	if reset_progress:
		remaining = reserve_seconds
		isolated = false
		door_closed = false
		purged = false
	purge_active = false
	purge_progress = 0
	_pressure_value = 0
	_sync()
	if not _breath.playing: _breath.play()

func start_timer() -> void: timer_enabled = true

func _input(event: InputEvent) -> void:
	if not busy: return
	if event is InputEventKey:
		if player._is_key(event, KEY_E):
			_held = event.pressed
			get_viewport().set_input_as_handled()
		elif event.pressed and player._is_key(event, KEY_ESCAPE):
			if purge_active: _stop_purge(false)
			else: _cancel_action()
			get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if _hand.visible: _update_hand.call_deferred()
	if purge_active:
		if not _held or not bool(flow.get("application_focused")) or not bool(ship.get("powered")):
			_stop_purge(false)
		else:
			purge_progress = minf(purge_seconds, purge_progress + delta)
			_purge_sound.pitch_scale = lerpf(0.88, 1.04, purge_progress / purge_seconds)
			_pressure_value = 0.65 * purge_progress / purge_seconds
			ship.get("_hud_prompt").set("text", "Удерживайте E — продувка · Esc — отпустить")
			if purge_progress >= purge_seconds: _stop_purge(true)
	else:
		_pressure_value = move_toward(_pressure_value, 1.0 if not failed else 0.65 if purged else 0.0, delta * 0.6)
	for material in _materials:
		material.set_shader_parameter("pressure", _pressure_value)
		material.set_shader_parameter("alarmed", failed)
	if failed:
		var stress := clampf(1.0 - remaining / reserve_seconds, 0, 1)
		_breath.volume_db = lerpf(-29, -13, stress)
		flow.get("ui").call("set_stress", stress * 0.45, sin(Time.get_ticks_msec() * 0.004))
		if timer_enabled and bool(flow.get("application_focused")) and not bool(flow.get("cinematic")):
			remaining = maxf(0, remaining - delta)
			if remaining <= 0:
				timer_enabled = false
				_cancel_action()
				expired.emit()

func use_control(action: String) -> void:
	if busy or not failed or complete or bool(flow.get("cinematic")): return
	if not bool(ship.get("powered")):
		ship.call("show_message", "НЕТ ПИТАНИЯ. ВКЛЮЧИТЕ ЩИТ АВТОМАТОВ.")
		return
	match action:
		"oxygen_valve":
			if isolated and not purged:
				ship.call("show_message", next_task())
				return
			_begin_action(valve, "knob", Vector3(0,0,0.034))
			_action_tween.tween_callback(_start_action_sound.bind("valve_turn", valve))
			_action_tween.tween_property(valve, "rotation:z", 0.0 if isolated else -PI*0.25, 0.9)
			_action_tween.tween_callback(func():
				isolated = not isolated
				if not isolated: _repair_complete()
				else: _finish_action())
		"oxygen_door":
			if not isolated:
				ship.call("show_message", "СНАЧАЛА ПЕРЕКРОЙТЕ ПОДАЧУ.")
				return
			if door_closed: return
			_begin_action(door_grip, "palm", Vector3.ZERO)
			_action_tween.tween_callback(_start_action_sound.bind("filter_door", door_grip))
			_action_tween.tween_property(door, "rotation:y", CLOSED_ANGLE, 1.6)
			_action_tween.tween_callback(func():
				door_closed = true
				_foley.play("filter_latch", door_grip)
				_finish_action())
		"oxygen_purge":
			if not isolated or not door_closed or purged:
				ship.call("show_message", next_task())
				return
			_held = true
			_begin_action(purge_button, "press", Vector3(0,0,0.009))
			_action_tween.tween_callback(_start_action_sound.bind("purge_press", purge_button))
			_action_tween.tween_property(purge_button, "position:z", _button_home.z-0.0025, 0.08)
			_action_tween.tween_callback(func():
				purge_active = true
				purge_progress = 0
				_purge_sound.pitch_scale = 0.88
				_purge_sound.play())

func _start_action_sound(cue: String, source: Node3D) -> void:
	_action_sound = _foley.play(cue, source)

func _view_at_anchor() -> Transform3D:
	var target := _hand_anchor.to_global(_offset)
	var normal := _hand_anchor.global_basis.z.normalized()
	var distance := 0.35 if _gesture == "palm" else 0.48 if _gesture == "press" else 0.38
	var height := -0.05 if _gesture == "palm" else 0.20 if _gesture == "press" else 0.18
	var eye := target + normal * distance + Vector3.UP * height
	return Transform3D(Basis.looking_at((target-eye).normalized()), eye)

func _fit_door_contact() -> void:
	# Resolve the real outer surface once, including the original cover's thickness.
	var mesh: MeshInstance3D = door.find_children("*", "MeshInstance3D", true, false)[0]
	var normal := door_grip.global_basis.z.normalized()
	var start := door_grip.global_position + normal * 0.5
	var local_direction := mesh.global_basis.inverse() * -normal
	var hit := mesh.mesh.generate_triangle_mesh().intersect_ray(mesh.to_local(start), local_direction)
	assert(not hit.is_empty(), "Native cover has no palm contact surface")
	door_grip.global_position = mesh.to_global(hit.position) + normal * 0.002

func _door_contact_frame() -> Transform3D:
	return door_grip.global_transform.orthonormalized()

func _begin_action(anchor: Node3D, gesture: String, offset: Vector3) -> void:
	busy = true
	_follow = false
	_hand_anchor = anchor
	_gesture = gesture
	_offset = offset
	_hand_amount = 0
	_camera_saved = player.camera.global_transform
	player.is_interacting = true
	player.interacting_object = null
	player.camera_position_managed = true
	player.velocity = Vector3.ZERO
	_hand.visible = gesture != "palm"
	_action_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var pose := _view_at_anchor()
	_action_tween.tween_method(func(t: float): player.camera.global_transform = _camera_saved.interpolate_with(pose,t),0.0,1.0,0.35)
	if gesture == "palm": _action_tween.tween_callback(func(): _update_hand(); _hand.show())
	_action_tween.tween_property(self,"_hand_amount",1.0,0.3)
	_action_tween.tween_callback(func(): _follow = true)

func _update_hand() -> void:
	if not _hand_anchor: return
	if _follow: player.camera.global_transform = _view_at_anchor()
	var target := _hand_anchor.to_global(_offset)
	var axes := _hand_anchor.global_basis.orthonormalized()
	if _gesture == "palm":
		_hand.place_palm(_door_contact_frame(), _hand_amount, player.camera)
	elif _gesture == "knob":
		var grip := Basis(axes.x,axes.z,-axes.y)
		if _hand_anchor == valve: grip = Basis(axes.z, deg_to_rad(15)) * grip
		_hand.place_grip(Transform3D(grip,target),"knob",_hand_amount,player.camera)
	else: _hand.place_press(target,axes.z,_hand_amount,player.camera)

func _stop_purge(success: bool) -> void:
	purge_active = false
	_purge_sound.stop()
	_foley.play("pressure_release", purge_button)
	purged = success
	if not success: purge_progress = 0
	_finish_action()

func _finish_action() -> void:
	_follow = false
	_sync()
	ship.call("show_message",next_task())
	changed.emit()
	var start := player.camera.global_transform
	_return_tween = create_tween().set_trans(Tween.TRANS_SINE)
	if _gesture == "palm":
		_return_tween.tween_property(self,"_hand_amount",0.0,0.25)
		_return_tween.tween_callback(_hand.hide)
		_return_tween.tween_method(func(t: float): player.camera.global_transform = start.interpolate_with(_camera_saved,t),0.0,1.0,0.3)
	else:
		_return_tween.set_parallel()
		_return_tween.tween_method(func(t: float): player.camera.global_transform = start.interpolate_with(_camera_saved,t),0.0,1.0,0.3)
		_return_tween.tween_property(self,"_hand_amount",0.0,0.3)
	_return_tween.chain().tween_callback(func():
		_hand.hide()
		_hand_anchor = null
		busy = false
		player.camera_position_managed = false
		player.is_interacting = false
		player.interacting_object = null)

func _cancel_action() -> void:
	_follow = false
	if purge_active: _foley.play("pressure_release", purge_button)
	purge_active = false
	_purge_sound.stop()
	if is_instance_valid(_action_sound): _foley.stop_voice(_action_sound)
	_action_sound = null
	purge_progress = 0
	if _action_tween and _action_tween.is_valid(): _action_tween.kill()
	if _return_tween and _return_tween.is_valid(): _return_tween.kill()
	if busy: player.camera.global_transform = _camera_saved
	busy = false
	_hand.hide()
	_hand_anchor = null
	player.camera_position_managed = false
	player.is_interacting = false
	player.interacting_object = null
	_sync()

func _repair_complete() -> void:
	failed = false
	complete = true
	timer_enabled = false
	_alarm.stop()
	_foley.play("filter_restart", valve)
	flow.get("ui").call("set_stress",0.0,0.0)
	_breath_fade = create_tween()
	_breath_fade.tween_property(_breath,"volume_db",-48.0,3.0)
	_breath_fade.tween_callback(_breath.stop)
	_finish_action()
	repaired.emit()

func get_state() -> Dictionary:
	return {"mechanism":"native_purge_v1","failed":failed,"remaining":remaining,"isolated":isolated,"door_closed":door_closed,"purged":purged,"complete":complete}

func restore_state(state: Dictionary) -> void:
	failed = bool(state.get("failed",false))
	remaining = clampf(float(state.get("remaining",reserve_seconds)),1,reserve_seconds)
	isolated = bool(state.get("isolated",false))
	complete = bool(state.get("complete",false))
	door_closed = bool(state.get("door_closed",complete))
	purged = bool(state.get("purged",complete))
	_pressure_value = 0.0 if failed else 1.0
	if _breath_fade and _breath_fade.is_valid(): _breath_fade.kill()
	if failed and not complete:
		if not _breath.playing: _breath.play()
	else: _breath.stop()
	_sync()
