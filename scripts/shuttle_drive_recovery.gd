extends Node3D
## Uses only the starter's original manual trim: no main-power switching.
signal changed
signal repaired

const ARM := preload("res://scripts/interaction_arm.gd")
const KNOB_CENTER := Vector3(0.094, 0.151, 0.144)
const TURN := deg_to_rad(32.0)
const HOLD_SECONDS := 4.0
const DIFFICULTY := preload("res://scripts/difficulty_rules.gd")
var hold_seconds := HOLD_SECONDS
var flow: Node
var ship: Node3D
var player: Player
var enabled := false
var completed := false
var busy := false
var hold_progress := 0.0
var hand: ARM
var knob: MeshInstance3D
var starter: Node3D
var messages: Dictionary = {}
var source_triangles := 0
var moved_triangles := 0
var _housing: MeshInstance3D
var _original_mesh: Mesh
var _control: Node3D
var _saved_camera := Transform3D.IDENTITY
var _release_camera := Transform3D.IDENTITY
var _phase := ""
var _clock := 0.0
var _held := false
var _amount := 0.0
var _turn_start := 0.0
var _release_amount := 0.0
var _released_success := false
var _needle_home := 0.0
var _zone_home := 0.0
var _light_energy := 0.0
var _light_changed := false

func configure(story: Node, hub: Node3D, operator: Player) -> void:
	flow = story
	ship = hub
	player = operator
	hold_seconds = float(DIFFICULTY.current(hub.get_tree()).drive_hold_seconds)

func _ready() -> void:
	starter = ship.find_child("ReactorStarter", true, false) as Node3D
	if starter == null: return
	_housing = starter.find_child("StarterHousing", true, false) as MeshInstance3D
	_control = starter.find_child("ReactorStarterControl", true, false) as Node3D
	if _housing == null or _control == null: return
	_original_mesh = _housing.mesh
	_split_native_trim()
	hand = ARM.new()
	hand.name = "RightDriveArm"
	add_child(hand)
	hand.configure(load("res://assetss/intro/hands/flight_arm_right.glb"))
	hand.hide()
	if FileAccess.file_exists("res://data/late_story.json"):
		var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/late_story.json"))
		if data is Dictionary: messages = data.get("drive", {})
	ship.connect("power_changed", _power_changed)
	set_enabled(enabled)

func set_messages(values: Dictionary) -> void:
	messages = values
	_update_prompt()

func _split_native_trim() -> void:
	# Original GLB contains the ten-sided trim and its witness mark in the
	# housing. Select those exact 40 triangles; keep every UV/normal/material.
	var fixed := ArrayMesh.new()
	var moving := ArrayMesh.new()
	for surface in _original_mesh.get_surface_count():
		var arrays := _original_mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			for index in vertices.size(): indices.append(index)
		var kept := PackedInt32Array()
		var moved := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			var is_trim := surface in [3, 5]
			for j in 3:
				var v: Vector3 = vertices[indices[i+j]]
				is_trim = is_trim and v.x >= 0.0669 and v.x <= 0.1211 and v.y >= -0.0281 and v.y <= 0.0261 and v.z >= 0.1009 and v.z <= 0.1441
			for j in 3:
				if is_trim: moved.append(indices[i+j])
				else: kept.append(indices[i+j])
			source_triangles += 1
			if is_trim: moved_triangles += 1
		_append_surface(fixed, arrays, kept, _original_mesh.surface_get_material(surface), Vector3.ZERO)
		_append_surface(moving, arrays, moved, _original_mesh.surface_get_material(surface), KNOB_CENTER - _housing.position)
	assert(moved_triangles == 40, "Starter GLB changed: manual trim must be the same 40 original triangles")
	_housing.mesh = fixed
	knob = MeshInstance3D.new()
	knob.name = "NativeManualTrim"
	knob.mesh = moving
	knob.position = KNOB_CENTER
	starter.add_child(knob)

func _append_surface(target: ArrayMesh, source: Array, selected: PackedInt32Array, material: Material, origin: Vector3) -> void:
	if selected.is_empty(): return
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	builder.set_material(material)
	for index in selected:
		if source[Mesh.ARRAY_NORMAL] != null: builder.set_normal(source[Mesh.ARRAY_NORMAL][index])
		if source[Mesh.ARRAY_TEX_UV] != null: builder.set_uv(source[Mesh.ARRAY_TEX_UV][index])
		if source[Mesh.ARRAY_TEX_UV2] != null: builder.set_uv2(source[Mesh.ARRAY_TEX_UV2][index])
		if source[Mesh.ARRAY_COLOR] != null: builder.set_color(source[Mesh.ARRAY_COLOR][index])
		if source[Mesh.ARRAY_TANGENT] != null:
			var tangent: PackedFloat32Array = source[Mesh.ARRAY_TANGENT]
			builder.set_tangent(Plane(tangent[index*4], tangent[index*4+1], tangent[index*4+2], tangent[index*4+3]))
		builder.add_vertex(source[Mesh.ARRAY_VERTEX][index] - origin)
	builder.index()
	builder.commit(target)

func set_enabled(value: bool) -> void:
	if not value and busy: _begin_release(false)
	enabled = value and not completed
	_update_prompt()

func _message(key: String) -> void:
	var text := str(messages.get(key, ""))
	if not text.is_empty(): ship.call("show_message", text, 7.0)

func _update_prompt() -> void:
	if not is_instance_valid(_control): return
	if enabled and not completed:
		_control.set("prompt", str(messages.get("prompt", "[Удерживать E] Ручная подстройка")))
	else:
		_control.set("prompt", "[E] Реактор" if bool(ship.get("_reactor_ready")) or bool(ship.get("powered")) else "[E] Ручной пуск реактора")

func _aims_at_trim() -> bool:
	if not is_instance_valid(knob): return false
	var eye := player.camera.global_position
	if eye.distance_to(knob.global_position) > 2.4: return false
	# The original ray-only starter collider is intentionally ahead of the
	# reactor's coarse hull. Its broad hit is accepted only at the real trim.
	var direction := knob.global_basis.inverse() * -player.camera.global_basis.z
	return not knob.mesh.generate_triangle_mesh().intersect_ray(knob.to_local(eye), direction).is_empty()

func use_control(operator: CharacterBody3D) -> void:
	if operator != player or not enabled or completed: return
	if busy:
		_begin_release(false)
		return
	if not bool(ship.get("powered")) or bool(flow.get("cinematic")) or not bool(flow.get("application_focused")): return
	if not _aims_at_trim():
		_message("hold")
		player.interacting_object = null
		return
	_saved_camera = player.camera.global_transform
	_needle_home = ship.get("_reactor_needle").rotation.z
	_zone_home = ship.get("_reactor_zone").rotation.z
	busy = true
	_held = true
	_phase = "approach"
	_clock = 0.0
	_amount = 0.0
	hold_progress = 0.0
	player.is_interacting = true
	player.interacting_object = null
	player.camera_position_managed = true
	player.velocity = Vector3.ZERO
	_light_energy = player.flashlight.light_energy
	_light_changed = true
	player.flashlight.light_energy = _light_energy * 0.12
	_message("running")

func _view_pose() -> Transform3D:
	var target := starter.to_global(KNOB_CENTER + Vector3(0.0, 0.0, 0.013))
	var eye := target + starter.global_basis.z.normalized() * 0.38 + Vector3.UP * 0.18
	return Transform3D(Basis.IDENTITY, eye).looking_at(target)

func _input(event: InputEvent) -> void:
	if not busy or not event is InputEventKey: return
	if player._is_key(event, KEY_E):
		if event.pressed and not event.echo:
			_begin_release(false)
		elif not event.pressed:
			_held = false
			_begin_release(false)
		get_viewport().set_input_as_handled()
	elif event.pressed and player._is_key(event, KEY_ESCAPE):
		_begin_release(false)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and busy: _begin_release(false)

func _power_changed(value: bool) -> void:
	if not value and busy: _begin_release(false)
	_update_prompt()

func _process(delta: float) -> void:
	if enabled and not completed: _update_prompt()
	if not busy: return
	if _phase != "release" and (not enabled or not _held or not bool(ship.get("powered")) or not bool(flow.get("application_focused"))):
		_begin_release(false)
	_clock += delta
	match _phase:
		"approach":
			var t := smoothstep(0.0, 1.0, minf(_clock / 0.35, 1.0))
			player.camera.global_transform = _saved_camera.interpolate_with(_view_pose(), t)
			if _clock >= 0.35:
				_phase = "reach"
				_clock = 0.0
				hand.show()
		"reach":
			_amount = smoothstep(0.0, 1.0, minf(_clock / 0.35, 1.0))
			if _clock >= 0.35:
				_phase = "hold"
				_clock = 0.0
				ship.call("play_foley", "radio_dial", knob)
		"hold":
			hold_progress = minf(_clock, hold_seconds)
			knob.rotation.z = TURN * smoothstep(0.0, 1.0, minf(_clock / 0.55, 1.0))
			ship.call("_set_reactor_dial", lerpf(0.23, 0.54, hold_progress / hold_seconds), 0.54)
			if hold_progress >= hold_seconds: _begin_release(true)
		"release":
			var t := smoothstep(0.0, 1.0, minf(_clock / 0.3, 1.0))
			knob.rotation.z = lerpf(_turn_start, 0.0, t)
			# Fingers follow the spring return before retreating from the trim.
			_amount = _release_amount * (1.0 - smoothstep(0.3, 1.0, t))
			if _clock >= 0.3:
				hand.hide()
				var back := smoothstep(0.0, 1.0, minf((_clock - 0.3) / 0.35, 1.0))
				player.camera.global_transform = _release_camera.interpolate_with(_saved_camera, back)
			if _clock >= 0.65: _finish_release()
	if hand.visible: _update_hand.call_deferred()

func _update_hand() -> void:
	if not busy or not hand.visible: return
	var axes := knob.global_basis.orthonormalized()
	var grip := Basis(axes.z, deg_to_rad(15.0)) * Basis(axes.x, axes.z, -axes.y)
	hand.place_grip(Transform3D(grip, knob.to_global(Vector3(0.0, 0.0, 0.013))), "knob", _amount, player.camera)

func _begin_release(success: bool) -> void:
	if not busy or _phase == "release": return
	_released_success = success
	_release_camera = player.camera.global_transform
	_turn_start = knob.rotation.z
	_release_amount = _amount
	_clock = 0.0
	_phase = "release"
	if not success: hold_progress = 0.0
	ship.call("play_foley", "radio_dial", knob)

func _finish_release() -> void:
	knob.rotation.z = 0.0
	hand.hide()
	player.camera.global_transform = _saved_camera
	player.camera_position_managed = false
	player.is_interacting = false
	player.interacting_object = null
	_restore_light()
	ship.get("_reactor_needle").rotation.z = _needle_home
	ship.get("_reactor_zone").rotation.z = _zone_home
	busy = false
	_phase = ""
	if _released_success:
		completed = true
		enabled = false
		ship.call("play_foley", "terminal_confirm", knob)
		_message("complete")
		_update_prompt()
		changed.emit()
		repaired.emit()
	else:
		_message("cancelled")
		changed.emit()

func _restore_light() -> void:
	if _light_changed and is_instance_valid(player): player.flashlight.light_energy = _light_energy
	_light_changed = false

func get_state() -> Dictionary:
	# In-flight checks are intentionally retried after loading; never save a
	# partially held control as repaired or leave a hand/camera in a checkpoint.
	return {"mechanism":"native_trim_recovery_v1", "completed":completed}

func restore_state(state: Dictionary) -> void:
	if busy:
		_released_success = false
		_finish_release()
	completed = bool(state.get("completed", false))
	if completed: enabled = false
	hold_progress = hold_seconds if completed else 0.0
	_update_prompt()

func _exit_tree() -> void:
	_restore_light()
	enabled = false
	_update_prompt()
	if busy and is_instance_valid(player):
		player.camera.global_transform = _saved_camera
		player.camera_position_managed = false
		player.is_interacting = false
		player.interacting_object = null
		if is_instance_valid(ship.get("_reactor_needle")): ship.get("_reactor_needle").rotation.z = _needle_home
		if is_instance_valid(ship.get("_reactor_zone")): ship.get("_reactor_zone").rotation.z = _zone_home
	if is_instance_valid(_housing): _housing.mesh = _original_mesh
	if is_instance_valid(knob): knob.queue_free()
