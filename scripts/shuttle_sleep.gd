extends Node
## First-person capsule entry, lid motion and emergency waking.
signal finished
var flow: Node
var ship: Node3D
var player: Player
var active := false
var cinematic_speed := 1.0
var view_position := Vector3.ZERO
var view_rotation := Vector3.ZERO
var lid: Node3D
var _capsule: Node3D
var _stand := Vector3.ZERO
var _fov := 75.0
var _lid_rest := Vector3.ZERO
var _lid_closed := Quaternion.IDENTITY
var _clock := 0.0
var _waking := false
var _room_levels := {}
var _oxygen_emergency := true

func configure(story: Node, hub: Node3D, operator: Player) -> void:
	flow = story
	ship = hub
	player = operator

func _ready() -> void:
	_capsule = ship.get_node("TripoCapsule")
	lid = _capsule.find_child("LidPivot", true, false) as Node3D
	if lid:
		_lid_rest = lid.rotation
		var pose := _capsule.find_child("LidClosedPose", true, false) as Node3D
		_lid_closed = pose.quaternion if pose else Quaternion(Vector3.RIGHT, deg_to_rad(38))
	_stand = Vector3(-0.10, 0.045, _capsule.global_position.z + 0.18)

func begin(retry := false, reset_progress := true, oxygen_emergency := true) -> void:
	if active: return
	active = true
	_oxygen_emergency = oxygen_emergency
	flow.set("cinematic", true)
	flow.call("exit_focus", true)
	_fov = player.camera.fov
	player.is_interacting = true
	player.interacting_object = null
	player.camera_position_managed = true
	player.velocity = Vector3.ZERO
	player.flashlight.hide()
	player.flashlight_flag = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var hud := ship.get_node_or_null("Hud") as CanvasLayer
	if hud: hud.hide()
	flow.get("ui").get("panel").hide()
	view_position = player.camera.global_position
	view_rotation = player.camera.global_rotation
	_clock = 0
	_waking = false
	_sequence.call_deferred(retry, reset_progress)

func duration(seconds: float) -> float:
	return seconds / maxf(cinematic_speed, 0.01)

func pause(seconds: float) -> void:
	await get_tree().create_timer(duration(seconds)).timeout

func move_view(position: Vector3, rotation: Vector3, seconds: float) -> void:
	var motion := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.tween_property(self, "view_position", position, duration(seconds))
	motion.tween_property(self, "view_rotation", rotation, duration(seconds))
	await motion.finished

func eyes(alpha: float, seconds: float) -> void:
	var curtain: ColorRect = flow.get("ui").get("fade")
	var motion := create_tween()
	motion.tween_property(curtain, "color:a", alpha, duration(seconds))
	await motion.finished

func _sequence(retry: bool, reset_progress: bool) -> void:
	var capsule_position := _capsule.global_position
	if not retry:
		await move_view(capsule_position + Vector3(0.64, 1.30, 0.32), Vector3(-0.32, PI / 2, 0), 1.0)
		await move_view(capsule_position + Vector3(0.25, 0.86, -0.35), Vector3(0.65, PI, 0.025), 1.5)
		ship.call("play_foley", "capsule_close", _capsule)
		if lid:
			var closing := create_tween()
			closing.tween_property(lid, "quaternion", _lid_closed, duration(1.7)).set_trans(Tween.TRANS_SINE)
		await eyes(1.0, 1.4)
		for loop: AudioStreamPlayer3D in ship.get("_room_loops"):
			_room_levels[loop] = loop.volume_db
			var quiet := create_tween()
			quiet.tween_property(loop, "volume_db", loop.volume_db - 18, duration(1.0))
		ship.get_node("/root/GameAudio").play_cue("jump")
		await pause(2.6)
		flow.call("apply_transition_view")
	else:
		await eyes(1.0, 0.55)
	if _oxygen_emergency: flow.get("oxygen_system").call("fail_system", reset_progress)
	player.global_position = _stand
	player.head.rotation = Vector3.ZERO
	player.camera.position = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	view_position = capsule_position + Vector3(0.25, 0.86, -0.35)
	view_rotation = Vector3(0.65, PI, 0.025)
	_waking = _oxygen_emergency
	await pause(1.0)
	ship.call("play_foley", "capsule_open", _capsule)
	if lid:
		var opening := create_tween()
		opening.tween_property(lid, "rotation", _lid_rest, duration(1.2)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await eyes(0.18, 0.18)
	await eyes(0.85, 0.10)
	await eyes(0.0, 0.5)
	await move_view(capsule_position + Vector3(0.25, 1.13, 0.35), Vector3(-0.16, PI, -0.02), 1.15)
	await pause(0.25)
	# Leave the open front edge before rising, as in the verified EVA recovery.
	await move_view(_stand + Vector3.UP * 1.5, Vector3(-0.08, PI * 1.5, 0), 1.2)
	await move_view(_stand + Vector3.UP * 1.5, Vector3(-0.08, PI, 0), 0.45)
	for loop in _room_levels:
		if is_instance_valid(loop):
			var restore := create_tween()
			restore.tween_property(loop, "volume_db", _room_levels[loop], duration(1.0))
	_room_levels.clear()
	player.global_position = _stand
	player.head.rotation = Vector3(0, PI, 0)
	player.camera.position = Vector3.ZERO
	player.camera.rotation = Vector3(-0.08, 0, 0)
	player.camera.fov = _fov
	player.camera_position_managed = false
	player.is_interacting = false
	player.interacting_object = null
	var hud := ship.get_node_or_null("Hud") as CanvasLayer
	if hud: hud.show()
	active = false
	flow.set("cinematic", false)
	if _oxygen_emergency: ship.call("show_message", "АВАРИЯ КИСЛОРОДА. ЗАПАС ВОЗДУХА ОГРАНИЧЕН. ГЕНЕРАТОР — В РЕАКТОРНОМ ОТСЕКЕ.", 7.0)
	finished.emit()

func _process(delta: float) -> void:
	if not active: return
	_clock += delta * cinematic_speed
	var shake := Vector3(sin(_clock * 10), sin(_clock * 13), 0) * (0.003 if _waking else 0.0)
	player.camera.global_transform = Transform3D(Basis.from_euler(view_rotation), view_position + shake)
