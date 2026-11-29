extends Node3D
## Earth departure, entirely from the playable shuttle's left pilot seat.

@export var skip_enabled := true
@export var mira_voice: AudioStream
@export_range(4.0, 60.0, 0.1) var mira_silent_duration := 12.0
@export var autoplay := true

const ARM := preload("res://scripts/intro_arm.gd")
const SEAT_EYE := Vector3(-0.95, 1.36, 1.80)
const REST_LEFT := Vector3(-1.17, 0.93, 1.40)
const REST_RIGHT := Vector3(-0.68, 0.93, 1.40)
var elapsed := 0.0
var phase := "GROUND"
var message_duration := 12.0
var departure_time := 20.0
var total_duration := 88.0
var _finished := false
var _skipping := false
var _last_elapsed := -1.0
var _scene_ready := false
var _camera: Camera3D
var _rig: Node3D
var _cockpit: Node3D
var _world
var _left
var _right
var _ui
var _audio
var _switches: Array[Node3D] = []
var _switch_base: Array[Vector3] = []
var _screen_labels: Array[Label] = []

func _ready() -> void:
	message_duration = mira_silent_duration
	if mira_voice != null and mira_voice.get_length() > 0:
		message_duration = maxf(4, mira_voice.get_length())
	departure_time = 5.0 + message_duration + 3.0
	total_duration = departure_time + 68.0
	_world = preload("res://scripts/intro_earth_world.gd").new()
	_world.name = "EarthLaunchWorld"
	add_child(_world)
	_rig = Node3D.new()
	_rig.name = "FlightRig"
	add_child(_rig)
	_cockpit = preload("res://scripts/intro_cockpit.gd").new()
	_cockpit.name = "AriadnaCockpit"
	_rig.add_child(_cockpit)
	_camera = Camera3D.new()
	_camera.name = "PilotCamera"
	_camera.near = 0.025
	_camera.far = 30000.0
	_camera.fov = 72
	_camera.position = SEAT_EYE
	_camera.rotation = Vector3(-0.025, -0.23, 0)
	_camera.environment = _world.environment
	_rig.add_child(_camera)
	_camera.make_current()
	_left = ARM.new()
	_left.name = "LeftArm"
	_rig.add_child(_left)
	_left.configure(preload("res://assetss/intro/hands/flight_arm_left.glb"))
	_right = ARM.new()
	_right.name = "RightArm"
	_rig.add_child(_right)
	_right.configure(preload("res://assetss/intro/hands/flight_arm_right.glb"))
	for i in 3:
		var control := _cockpit.find_child("LaunchSwitch%d" % i, true, false) as Node3D
		assert(control != null, "Missing articulated cockpit control")
		_switches.append(control)
		_switch_base.append(control.rotation)
	_build_screens()
	_ui = preload("res://scripts/intro_departure_ui.gd").new()
	_ui.name = "CinematicUI"
	add_child(_ui)
	_ui.skip_hint.visible = skip_enabled
	_audio = preload("res://scripts/intro_departure_audio.gd").new()
	_audio.name = "DepartureAudio"
	add_child(_audio)
	_audio.voice.stream = mira_voice
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_scene_ready = true
	_update_scene(0, true)

func _process(delta: float) -> void:
	if not _scene_ready or _finished or _skipping or not autoplay: return
	elapsed += delta
	_update_scene(elapsed, false)
	_last_elapsed = elapsed
	if elapsed >= total_duration: _finish()

func _unhandled_input(event: InputEvent) -> void:
	if not skip_enabled or _finished or _skipping: return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and (key.physical_keycode in [KEY_ESCAPE, KEY_SPACE] or key.keycode in [KEY_ESCAPE, KEY_SPACE]):
		_skip()
		get_viewport().set_input_as_handled()

func _update_scene(time: float, preview: bool) -> void:
	var local := time - departure_time
	phase = "HOME_MESSAGE" if time >= 5 and time < 5 + message_duration + 2 else "GROUND"
	if local >= 0: phase = "PREPARATION"
	if local >= 17: phase = "RELEASE"
	if local >= 22: phase = "LIFTOFF"
	if local >= 34: phase = "CLOUDS"
	if local >= 48: phase = "SPACE"
	_world.set_flight(_altitude(local), smoothstep(17.0, 20.5, local))
	var vibration := 0.0
	if local >= 13 and local < 58:
		vibration = lerpf(0.0007, 0.006, smoothstep(18.0, 27.0, local)) * (1.0 - smoothstep(48.0, 58.0, local))
	if local >= 64 and local < 65.5:
		vibration = 0.012 * (1.0 - smoothstep(64.0, 65.5, local))
	_rig.position = Vector3(sin(time * 47), sin(time * 63) * 0.6, sin(time * 39) * 0.5) * vibration
	_rig.rotation = Vector3(sin(time * 19), 0, sin(time * 23)) * vibration * 0.3
	_left.set_gesture(0)
	_right.set_gesture(0)
	_left.position = REST_LEFT
	_right.position = REST_RIGHT
	_left.rotation = Vector3(-0.12, -0.10, -0.06)
	_right.rotation = Vector3(-0.12, 0.10, 0.06)
	var eye := SEAT_EYE
	var head := Vector3(-0.025, -0.23, 0)
	for i in 3:
		var contact := float(i) * 4.0 + 1.5
		_switches[i].rotation = _switch_base[i] + Vector3(-0.48 * smoothstep(contact - 0.12, contact + 0.12, local), 0, 0)
	if local >= 0 and local <= 12.8:
		var rest_tip: Vector3 = _right.fingertip()
		var index := mini(2, int(local / 4.0))
		var progress := (local - float(index) * 4.0) / 4.0
		var touch := _switch_contact(index)
		var hover := touch + Vector3(0, 0.08, 0.10)
		var contact := smoothstep(0.25, 0.35, progress) * (1.0 - smoothstep(0.45, 0.55, progress))
		var tip := hover.lerp(touch, contact)
		if index < 2 and progress > 0.55:
			var next_hover := _switch_contact(index + 1) + Vector3(0, 0.08, 0.10)
			tip = hover.lerp(next_hover, smoothstep(0.55, 1.0, progress))
		if index == 0:
			tip = rest_tip.lerp(tip, smoothstep(0.0, 1.0, local))
		var retract := smoothstep(10.2, 12.8, local)
		tip = tip.lerp(rest_tip, retract)
		var gesture := smoothstep(0.0, 0.8, local) * (1.0 - retract)
		_right.set_gesture(gesture)
		var wrist_basis := Basis.from_euler(Vector3(-0.12, 0.10, 0.06)).slerp(Basis.from_euler(Vector3(-0.18, 0.08, 0)), gesture)
		_right.place_fingertip(tip, wrist_basis)
		var lean := smoothstep(0.0, 1.0, local) * (1.0 - smoothstep(10.2, 12.8, local))
		var lean_eye := Vector3(lerpf(-0.72, -0.46, smoothstep(1.5, 9.5, local)), 1.38, 1.22)
		eye = SEAT_EYE.lerp(lean_eye, lean)
		head = head.lerp(Vector3(-0.43, -0.32, 0), lean)
	if local >= 12.8:
		var settled := smoothstep(12.8, 17.0, local)
		eye = SEAT_EYE.lerp(Vector3(-0.95, 1.42, 1.83), settled)
		head = head.lerp(Vector3(0.015, -0.23, 0), settled)
	if local >= 58.0:
		var home_glance := smoothstep(58.0, 62.0, local)
		eye = eye.lerp(Vector3(-0.95, 1.50, 1.45), home_glance)
		head = head.lerp(Vector3(-0.11, -0.23, 0), home_glance)
	_camera.position = eye
	_camera.rotation = head
	_left.position += (eye - SEAT_EYE) * 0.5
	_left.attach_shoulder(_rig.to_global(eye + Vector3(-0.19, -0.25, 0.06)))
	_right.attach_shoulder(_rig.to_global(eye + Vector3(0.19, -0.25, 0.06)))
	_camera.fov = lerpf(72.0, 74.0, smoothstep(22.0, 38.0, local))
	_ui.update_time(time, departure_time, message_duration, total_duration)
	_ui.skip_hint.visible = skip_enabled and time < total_duration - 3
	_audio.update_time(time, departure_time, 5 + message_duration, _last_elapsed, preview)
	for label in _screen_labels:
		var display_power := 1.0
		if local >= 64.0:
			display_power = (1.0 - smoothstep(64.0, 64.8, local)) * (0.5 + 0.5 * sin(local * 45.0))
		label.modulate.a = display_power
		if local < 0:
			label.text = "АРИАДНА\n\nЛИЧНОЕ СООБЩЕНИЕ" if time >= 4 else "АРИАДНА\n\nСВЯЗЬ С ЗЕМЛЁЙ\n\nОЖИДАНИЕ"
		else:
			label.text = "АРИАДНА\nПИТАНИЕ    %s\nНАСОСЫ     %s\nДВИГАТЕЛЬ  %s\n\nВЫСОТА %05d М" % ["ВКЛ" if local >= 1.5 else "---", "ВКЛ" if local >= 5.5 else "---", "ГОТОВ" if local >= 9.5 else "---", int(_world.altitude)]

func _altitude(time: float) -> float:
	if time <= 22: return 0
	if time < 34: return 1000.0 * pow((time - 22.0) / 12.0, 2.0)
	if time < 42: return lerpf(1000, 6000, smoothstep(34.0, 42.0, time))
	return lerpf(6000, 85000, smoothstep(42.0, 60.0, time))

func _switch_contact(index: int) -> Vector3:
	var mesh := _switches[index] as MeshInstance3D
	if mesh == null:
		mesh = _switches[index].find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	return mesh.global_transform * mesh.get_aabb().get_center() + Vector3(0, 0.012, 0)

func _build_screens() -> void:
	for station in 2:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(384, 296)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(viewport)
		var background := ColorRect.new()
		background.size = viewport.size
		background.color = Color(0.012, 0.025, 0.019)
		viewport.add_child(background)
		var label := Label.new()
		label.position = Vector2(18, 18)
		label.size = Vector2(348, 260)
		label.add_theme_font_override("font", preload("res://assetss/ui/fonts/CascadiaMono.ttf"))
		label.add_theme_font_size_override("font_size", 21)
		label.add_theme_color_override("font_color", Color(0.36, 0.62, 0.42))
		viewport.add_child(label)
		_screen_labels.append(label)
		var console := _cockpit.get_node("TripoConsole%d" % station)
		var visual := console.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var authored := visual.get_active_material(0) as BaseMaterial3D
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/intro_crt_surface.gdshader")
		material.set_shader_parameter("body_texture", authored.albedo_texture)
		material.set_shader_parameter("body_tint", authored.albedo_color)
		material.set_shader_parameter("body_roughness", authored.roughness)
		material.set_shader_parameter("body_specular", authored.metallic_specular)
		material.set_shader_parameter("screen_texture", viewport.get_texture())
		visual.material_override = material

func seek_for_preview(seconds: float) -> void:
	_audio.stop_all()
	elapsed = clampf(seconds, 0, total_duration)
	_audio.voice_started = false
	_last_elapsed = elapsed
	_update_scene(elapsed, true)

func _skip() -> void:
	_skipping = true
	_audio.stop_all()
	_ui.prepare_skip()
	var tween := create_tween()
	tween.tween_property(_ui.fade, "color:a", 1.0, 0.45)
	tween.tween_callback(_finish)

func _finish() -> void:
	if _finished: return
	_finished = true
	_audio.stop_all()
	get_tree().change_scene_to_file("res://scenes/shuttle_blockout.tscn")
