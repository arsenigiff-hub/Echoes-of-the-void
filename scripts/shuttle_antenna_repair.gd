extends Node3D
## One authored antenna: service connection, manual aim, mechanical lock.
signal repaired
signal changed
const ARM := preload("res://scripts/antenna_arm.gd")
const GRIP := 1 << 6
const EXTERIOR := 1 << 14
# Fixed anatomical approaches fitted offline against the original arm skeleton.
# Vector components are camera distance along contact normal, height, side.
const HAND_VIEW := {"crank":Vector3(0.40,0.25,0.25)}
@export_file("*.glb") var model_path := "res://assetss/blender/antenna_repair/antenna_hybrid.glb"
@export_file("*.gd") var control_script_path := "res://scripts/antenna_repair_control.gd"
var flow: Node
var ship: Node3D
var player: Player
var eva: Node3D
var model: Node3D
var hand: ARM
var enabled := false
var completed := false
var busy := false
var focused := false
var dragging := false
var hardware_ready := false
var cover := 0.0
var connector := 0.0
var direction := 0.0
var lock_progress := 0.0
var locked := false
var cinematic_speed := 1.0
var pivots := {}
var contacts := {}
var _cover_handle: MeshInstance3D
var _cover_surface: TriangleMesh
var _connector_collar: MeshInstance3D
var controls := {}
var collisions: Array[StaticBody3D] = []
var _rest := {}
var _goal := {}
var _cable_morphs: Array[Dictionary] = []
var _requested_enabled := false
var _phase := ""
var _clock := 0.0
var _action := ""
var _field := ""
var _start := 0.0
var _target := 0.0
var _cover_target := 1.0
var _hand_amount := 0.0
var _release_amount := 0.0
var _saved_camera := Transform3D.IDENTITY
var _return_camera := Transform3D.IDENTITY
var _body_origin := Vector3.ZERO
var _owner: Node3D
var _solid := false
var _task_light_energy := 0.0
var _task_light_active := false

func configure(story: Node, hub: Node3D, operator: Player) -> void:
	flow = story
	ship = hub
	player = operator
	eva = ship.get_node_or_null("ShuttleEVA")

func _ready() -> void:
	if not is_instance_valid(ship) or not ResourceLoader.exists(model_path): return
	var resource := load(model_path) as PackedScene
	if resource == null: return
	model = resource.instantiate()
	model.name = "AntennaArt"
	add_child(model)
	var dock := ship.get_node_or_null("ShuttleEVA/ExteriorMount") as Node3D
	if dock:
		global_transform = dock.global_transform * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(-3.62, 1.13, -3.55))
	var names := {"cover":["CoverPivot","CoverContact","CoverOpenPose"], "connector":["ConnectorPivot","ConnectorGrip","ConnectorSeatedPose"], "crank":["CrankPivot","CrankGrip","CrankAlignedPose"], "lock":["LockPivot","LockContact","LockEngagedPose"]}
	for key: String in names:
		var pivot := model.find_child(names[key][0], true, false) as Node3D
		var contact := model.find_child(names[key][1], true, false) as Node3D
		var pose := model.find_child(names[key][2], true, false) as Node3D
		if pivot == null or contact == null or pose == null:
			model.hide()
			push_error("Authored antenna marker missing: " + key)
			return
		pivots[key] = pivot
		contacts[key] = contact
		_rest[key] = pivot.transform
		_goal[key] = (pivot.get_parent() as Node3D).global_transform.affine_inverse() * pose.global_transform
	_cover_handle = model.find_child("B lower cover grip*",true,false) as MeshInstance3D
	_connector_collar = model.find_child("B plug locking collar*",true,false) as MeshInstance3D
	if _cover_handle == null or _connector_collar == null:
		push_error("Authored antenna service grip geometry is missing")
		return
	_cover_surface = _cover_handle.mesh.generate_triangle_mesh()
	var control_script := load(control_script_path) as Script
	if control_script == null: return
	for visual: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		visual.layers = EXTERIOR
		if visual.mesh == null or visual.mesh.get_blend_shape_count() > 0: continue
		var array_mesh := visual.mesh as ArrayMesh
		if array_mesh:
			for index in array_mesh.get_blend_shape_count():
				var morph_name := str(array_mesh.get_blend_shape_name(index))
				if morph_name in ["ConnectorSeated", "CrankAligned"]:
					_cable_morphs.append({"mesh":visual,"index":index,"field":"connector" if morph_name == "ConnectorSeated" else "direction"})
		var action := ""
		for key: String in pivots:
			if pivots[key].is_ancestor_of(visual):
				action = key
				break
		var body := StaticBody3D.new()
		body.name = "AntennaSurface"
		body.collision_layer = 0
		body.collision_mask = 0
		if not action.is_empty():
			body.set_script(control_script)
			body.set("repair", self)
			body.set("action_id", action)
			body.set_meta("antenna_repair", self)
			if not controls.has(action): controls[action] = body
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(visual.mesh.get_faces())
		shape.backface_collision = true
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
		visual.add_child(body)
		collisions.append(body)
	hand = ARM.new()
	hand.name = "RightAntennaArm"
	add_child(hand)
	hand.configure(load("res://assetss/intro/hands/flight_arm_right.glb"))
	hand.hide()
	hardware_ready = true
	enabled = _requested_enabled
	_sync_art()
	model.hide()

func set_enabled(value: bool) -> void:
	_requested_enabled = value
	enabled = value and hardware_ready
	if not value: release_control()

func _outside() -> bool:
	return is_instance_valid(eva) and int(eva.get("phase")) == 2

func _available() -> bool:
	return hardware_ready and enabled and not completed and _outside() and bool(ship.get("powered"))

func next_task() -> String:
	if completed: return "СВЯЗЬ ВОССТАНОВЛЕНА · Вернитесь к радио в отсеке экипажа"
	if connector < 0.999:
		return "АНТЕННА · Откройте сервисную крышку" if cover < 0.99 else "АНТЕННА · Установите разъём в гнездо"
	if cover > 0.01: return "АНТЕННА · Закройте сервисную крышку"
	if direction < 0.97: return "АНТЕННА · Наведите привод до зелёной отметки"
	return "АНТЕННА · Отпустите привод и установите фиксатор"

func control_hint(action: String) -> String:
	if completed: return "АНТЕННА · СВЯЗЬ ВОССТАНОВЛЕНА"
	if not enabled: return "АНТЕННА · Сначала проверьте навигацию в пилотской"
	if not bool(ship.get("powered")): return "АНТЕННА · НЕТ ПИТАНИЯ"
	match action:
		"cover":
			if cover >= 0.99: return "[E] Закрыть сервисную крышку"
			if cover > 0.01: return "[E] Продолжить открывать крышку" if _cover_target > cover else "[E] Продолжить закрывать крышку"
			return "[E] Открыть сервисную крышку"
		"connector":
			if connector >= 0.999: return "РАЗЪЁМ УСТАНОВЛЕН · Закройте крышку"
			return "[E] Установить разъём" if cover >= 0.99 else "Сначала откройте сервисную крышку"
		"crank":
			if connector < 0.999: return "Сначала установите разъём под крышкой"
			return "[E] Взяться за привод антенны" if cover <= 0.01 else "Сначала закройте сервисную крышку"
		"lock":
			if connector < 0.999: return "Сначала установите разъём под крышкой"
			if cover > 0.01: return "Сначала закройте сервисную крышку"
			return "[E] Зафиксировать антенну" if direction >= 0.97 else "Сначала наведите антенну до зелёной отметки"
	return ""

func _update_control_hints(outside: bool) -> void:
	for action: String in controls: controls[action].set("prompt",control_hint(action))
	if not outside or not is_instance_valid(eva): return
	var hint := eva.get("_hint") as Label
	if hint == null: return
	if busy:
		hint.show()
		if _phase in ["withdraw","return"]: hint.text = "АНТЕННА · РУКА УБИРАЕТСЯ"
		elif _action == "crank":
			if direction >= 0.97: hint.text = "ПРИВОД · ЗЕЛЁНАЯ ОТМЕТКА\nE / Esc — отпустить и перейти к фиксатору"
			else: hint.text = "ПРИВОД · %03d%%\nУдерживайте ЛКМ + мышь вправо · E / Esc — отпустить" % int(direction*100)
		else:
			var motion := "КРЫШКА · ОТКРЫВАНИЕ" if _action == "cover" and _target > _start else "КРЫШКА · ЗАКРЫВАНИЕ" if _action == "cover" else "РАЗЪЁМ · УСТАНОВКА" if _action == "connector" else "ФИКСАТОР · УСТАНОВКА"
			hint.text = motion+"\nE / Esc — прервать"
	else:
		var target := _aim_control()
		if target != null:
			hint.text = control_hint(str(target.get("action_id")))
			hint.show()

func _aim_control() -> Node3D:
	if not hardware_ready or not _outside(): return null
	var origin := player.camera.global_position
	var ray := PhysicsRayQueryParameters3D.create(origin, origin - player.camera.global_basis.z * 2.75, 1)
	ray.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty(): return null
	var node := hit.get("collider") as Node3D
	return node if node and node.has_meta("antenna_repair") and node.get_meta("antenna_repair") == self else null

func use_control(action: String, operator: CharacterBody3D) -> void:
	if operator != player: return
	if busy or focused:
		release_control()
		return
	if not _available(): return
	var hit := _aim_control()
	if hit == null or str(hit.get("action_id")) != action: return
	match action:
		"cover":
			if cover <= 0.01: _cover_target = 1.0
			elif cover >= 0.99: _cover_target = 0.0
			_begin_action(action, "cover", _cover_target)
		"connector":
			if cover >= 0.99 and connector < 0.999: _begin_action(action, "connector", 1.0)
		"crank":
			if cover <= 0.01 and connector >= 0.999 and not locked: begin_crank(operator)
		"lock":
			if cover <= 0.01 and connector >= 0.999 and direction >= 0.97:
				_begin_action(action, "lock_progress", 1.0)

func begin_crank(operator: CharacterBody3D) -> void:
	if operator != player or not _available() or cover > 0.01 or connector < 0.999 or locked: return
	_begin_action("crank", "direction", direction)

func _begin_action(action: String, field: String, target: float) -> void:
	_action = action
	_field = field
	_start = float(get(field))
	_target = target
	_clock = 0
	_phase = "approach"
	busy = true
	focused = action == "crank"
	dragging = false
	_hand_amount = 0
	_task_light_energy = player.flashlight.light_energy
	_task_light_active = true
	_saved_camera = player.camera.global_transform
	_body_origin = player.global_position
	_owner = controls.get(action)
	_stop_eva_pending()
	player.is_interacting = true
	player.camera_position_managed = true
	player.interacting_object = _owner
	player.velocity = Vector3.ZERO

func _stop_eva_pending() -> void:
	if not is_instance_valid(eva): return
	eva.call("_stop_grip")
	eva.set("drift", Vector3.ZERO)
	for key in ["_press_pending", "_release_pending", "_pointer_down"]: eva.set(key, false)
	eva.set("_pending_drag", Vector2.ZERO)
	eva.set("_pull", Vector3.ZERO)

func _view_at_contact() -> Transform3D:
	if _action in ["cover", "connector"]:
		# Inspect the whole service box from its front. The lid's rotating normal
		# must not carry the camera around the hinge or into the connector well.
		var lift := smoothstep(0.0,1.0,cover) if _action == "cover" else 0.0
		var depth := 0.70
		if _action == "cover": depth = model.to_local(_cover_handle.to_global(_cover_handle.get_aabb().get_center())).z+lerpf(0.48,0.33,lift)
		var eye := model.to_global(Vector3(0.0, lerpf(0.50,1.16,lift), depth))
		var target := model.to_global(Vector3(0.0, lerpf(0.32,0.80,lift), 0.42))
		return Transform3D(Basis.looking_at((target-eye).normalized(), model.global_basis.y.normalized()), eye)
	var anchor: Node3D = contacts[_action]
	var normal := anchor.global_basis.z.normalized()
	var view: Vector3 = HAND_VIEW.get(_action,Vector3(0.45,0.12,0.0))
	var eye := anchor.global_position + normal * view.x + Vector3.UP * view.y + model.global_basis.x.normalized() * view.z
	var direction_to_contact := (anchor.global_position - eye).normalized()
	var up := Vector3.UP if absf(direction_to_contact.dot(Vector3.UP)) < 0.96 else model.global_basis.x.normalized()
	return Transform3D(Basis.looking_at(direction_to_contact, up), eye)

func _sync_art() -> void:
	if not hardware_ready: return
	for key: String in pivots:
		var amount := cover if key == "cover" else connector if key == "connector" else direction if key == "crank" else lock_progress
		pivots[key].transform = (_rest[key] as Transform3D).interpolate_with(_goal[key], clampf(amount, 0, 1))
	for cable: Dictionary in _cable_morphs:
		(cable["mesh"] as MeshInstance3D).set_blend_shape_value(int(cable["index"]), float(get(cable["field"])))

func _update_hand() -> void:
	if not hardware_ready or not hand.visible or _action.is_empty(): return
	var anchor: Node3D = contacts[_action]
	var frame := anchor.global_transform.orthonormalized()
	if _action == "crank":
		var grip := Transform3D(Basis(frame.basis.y, frame.basis.z, frame.basis.x) * Basis(Vector3.RIGHT, deg_to_rad(-45)), frame.origin - frame.basis.z * (0.0355 * 0.013 / 0.034))
		hand.place_grip(grip, "bar", _hand_amount, player.camera)
	elif _action == "cover":
		# Grip the yellow handle, rather than putting it through an open palm.
		var center := _cover_handle.to_global(_cover_handle.get_aabb().get_center())+model.global_basis.x*0.075
		# As the lid rises, roll onto its outer face, keeping the knuckles above it.
		var orientation := model.global_basis.orthonormalized()*Basis(Vector3.RIGHT,deg_to_rad(-65.0*cover))*Basis(Vector3.BACK,-PI/2)
		var normal := orientation.z.normalized()
		var hit := _cover_surface.intersect_segment(_cover_handle.to_local(center+normal*0.10),_cover_handle.to_local(center-normal*0.10))
		var contact := _cover_handle.to_global(hit.position)+normal*0.009 if not hit.is_empty() else center+normal*0.04
		var grasp := Transform3D(orientation,contact)
		hand.place_grip(grasp, "cover", _hand_amount, player.camera)
		# Keep the approaching fingers on the camera side of the open lid.
		hand.global_position += model.global_basis.z*sin(PI*_hand_amount)*0.10
		hand.call("_solve",player.camera)
	elif _action == "lock": hand.place_press(frame.origin, frame.basis.z, _hand_amount, player.camera)
	else:
		# Connector axis is its outward normal, not the thin crank's bar axis.
		var grip := Transform3D(model.global_basis.orthonormalized()*Basis(Vector3.BACK,PI),_connector_collar.to_global(_connector_collar.get_aabb().get_center()))
		hand.place_grip(grip, "connector", _hand_amount, player.camera)

func turn_crank(pixels: float) -> void:
	if not focused or _phase != "crank" or not _available(): return
	direction = clampf(direction + pixels * 0.003, 0, 1)
	_sync_art()
	changed.emit()

func release_control(immediate := false) -> void:
	if not busy and not focused: return
	focused = false
	dragging = false
	changed.emit()
	if immediate or not _outside():
		_finish_release(_outside())
		return
	_release_amount = _hand_amount
	_return_camera = player.camera.global_transform
	_phase = "withdraw"
	_clock = 0

func _finish_release(restore_camera: bool) -> void:
	_restore_task_light()
	if is_instance_valid(hand): hand.hide()
	if is_instance_valid(player) and player.interacting_object == _owner:
		if restore_camera: player.camera.global_transform = _saved_camera
		player.is_interacting = false
		player.camera_position_managed = false
		player.interacting_object = null
	if is_instance_valid(eva) and _outside():
		var eva_hint := eva.get("_hint") as CanvasItem
		if eva_hint: eva_hint.show()
	_stop_eva_pending()
	busy = false
	focused = false
	dragging = false
	_phase = ""
	_action = ""
	_owner = null
	_hand_amount = 0

func _process(delta: float) -> void:
	if not hardware_ready: return
	var outside := _outside()
	if is_instance_valid(flow) and int(flow.get("stage")) >= 6:
		var solar := ship.get_node_or_null("SolarRepair")
		if solar:
			for key in ["objective", "hint", "_guide"]:
				var old_label := solar.get(key) as CanvasItem
				if old_label: old_label.hide()
	model.visible = outside
	if outside != _solid:
		_solid = outside
		for body in collisions: body.collision_layer = (1 | GRIP) if outside else 0
	_update_control_hints(outside)
	if busy and (not outside or not bool(ship.get("powered")) or (not enabled and not completed)):
		release_control(true)
		return
	if not busy: return
	if player.global_position.distance_to(_body_origin) > 0.6:
		_finish_release(false)
		return
	_clock += delta * maxf(cinematic_speed, 0.01)
	if _phase == "approach":
		player.camera.global_transform = _saved_camera.interpolate_with(_view_at_contact(), smoothstep(0, 0.32, _clock))
		if _clock >= 0.32:
			_phase = "reach"
			_clock = 0
			hand.show()
	elif _phase == "reach":
		player.camera.global_transform = _view_at_contact()
		_hand_amount = smoothstep(0, 0.28, _clock)
		if _clock >= 0.28:
			_hand_amount = 1
			_phase = "crank" if _action == "crank" else "move"
			_clock = 0
	elif _phase == "move":
		set(_field, lerpf(_start, _target, smoothstep(0, 0.85, _clock)))
		_sync_art()
		player.camera.global_transform = _view_at_contact()
		if _clock >= 0.85:
			set(_field, _target)
			_sync_art()
			if _action == "lock":
				locked = true
				completed = true
				# Lower the hand before the flow disables a completed mechanism.
				release_control()
				repaired.emit()
			else: release_control()
	elif _phase == "crank": player.camera.global_transform = _view_at_contact()
	elif _phase == "withdraw":
		_hand_amount = _release_amount * (1.0 - smoothstep(0, 0.24, _clock))
		if _clock >= 0.24:
			hand.hide()
			_phase = "return"
			_clock = 0
	elif _phase == "return":
		player.camera.global_transform = _return_camera.interpolate_with(_saved_camera, smoothstep(0, 0.30, _clock))
		if _clock >= 0.30: _finish_release(true)
	_update_task_light()
	_update_hand.call_deferred()

func _input(event: InputEvent) -> void:
	if not busy and not focused: return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode in [KEY_E, KEY_ESCAPE] or event.physical_keycode in [KEY_E, KEY_ESCAPE]):
		release_control()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed and focused
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if dragging: turn_crank(event.relative.x - event.relative.y * 0.25)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and (event.keycode == KEY_Q or event.physical_keycode == KEY_Q):
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT: release_control(true)

func get_state() -> Dictionary:
	return {"version":1,"cover":cover,"cover_target":_cover_target,"connector":connector,"direction":direction,"lock_progress":lock_progress,"locked":locked,"completed":completed}

func restore_state(state: Dictionary) -> void:
	release_control(true)
	cover = clampf(float(state.get("cover", 0)), 0, 1)
	_cover_target = clampf(float(state.get("cover_target", 1)), 0, 1)
	connector = clampf(float(state.get("connector", 0)), 0, 1)
	direction = clampf(float(state.get("direction", 0)), 0, 1)
	lock_progress = clampf(float(state.get("lock_progress", 0)), 0, 1)
	locked = bool(state.get("locked", false)) and connector >= 0.999 and cover <= 0.01 and direction >= 0.97 and lock_progress >= 0.999
	completed = locked and bool(state.get("completed", false))
	_sync_art()

func _update_task_light() -> void:
	if not _task_light_active or not is_instance_valid(player): return
	var close_amount := 1.0
	if _phase == "approach": close_amount = smoothstep(0, 0.32, _clock)
	elif _phase == "return": close_amount = 1.0 - smoothstep(0, 0.30, _clock)
	player.flashlight.light_energy = lerpf(_task_light_energy, _task_light_energy * (0.20 if _action == "crank" else 0.12), close_amount)

func _restore_task_light() -> void:
	if _task_light_active and is_instance_valid(player) and is_instance_valid(player.flashlight):
		player.flashlight.light_energy = _task_light_energy
	_task_light_active = false

func _exit_tree() -> void:
	_restore_task_light()
