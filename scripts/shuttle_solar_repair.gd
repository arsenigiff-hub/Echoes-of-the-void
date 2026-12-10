extends Node3D
## Persistent, interruptible EVA repair. Board power and airlock interlocks stay independent.
signal repaired
const CONTROL := preload("res://scripts/solar_repair_control.gd")
const EVA := preload("res://scripts/shuttle_eva.gd")
const ASSETS := "res://assetss/blender/solar_repair/"
const CABLE_END := preload("res://scripts/solar_cable_end.gd")
const GRIP := 1 << 6
const EXTERIOR := 1 << 14
const PICK := 1 << 8
var eva: EVA
var player: Player
var ship: Node3D
var art: Node3D
var station: Node3D
var remote: Node3D
var drive: Node3D
var route: Node3D
var cover: Node3D
var blade: Node3D
var crank: Node3D
var spare: Node3D
var remote_plug: Node3D
var spare_rest := Vector3.ZERO
var remote_rest := Vector3.ZERO
var _cable_anchor := Vector3.ZERO
var _cable_end: Node3D
var _plug_tween: Tween
var controls := {}
var collisions: Array[CollisionObject3D] = []
var diagnosed := false
var isolated := false
var latches := [false, false]
var cover_open := false
var dead_removed := false
var source_connected := false
var clips := [false, false, false]
var remote_connected := false
var jam_released := false
var deployment := 0.0
var panel_locked := false
var complete := false
var testing := false
var focused := false
var dragging := false
var objective: Label
var hint: Label
var readout: Label
var beacon: OmniLight3D
var beacon_lens: MeshInstance3D
var _note := ""
var _note_time := 0.0
var _solid_enabled := false
var _hull_triangles: TriangleMesh
var _wall_cache := {}
var _guide: Control

func configure(hub: Node3D, controller: EVA, operator: Player) -> void:
	ship = hub
	eva = controller
	player = operator

func _ready() -> void:
	art = Node3D.new()
	art.name = "ServiceAssemblies"
	add_child(art)
	_hull_triangles = eva.get("_hull_root").mesh.generate_triangle_mesh()
	station = _kit("service_box", Vector3(-3.98, 1.13, eva.port_z - 5.2))
	remote = _kit("remote_box", Vector3(-3.98, 1.40, eva.port_z - 8.8))
	# Approved compact label to the left of the loose plug. Its back seats on
	# the cabinet's lower rim (z=.085); the connector and its interaction stay in place.
	var destination := _part(remote, "DestinationTag")
	destination.scale *= 0.5
	destination.position = Vector3(-0.176, 0.016, 0.0885)
	drive = _kit("solar_drive", Vector3(-3.98, 2.17, eva.port_z - 8.55))
	route = _kit("cable_route", station.position)
	_fit_route()
	for i in 7:
		_kit("service_rail", Vector3(-3.99, 0.0, eva.port_z - 2.8 - float(i)))
	var lamp := _kit("hatch_beacon", Vector3(-3.99, 2.10, eva.port_z - 1.35))
	var return_console := _kit("return_button", Vector3(-3.99, 0.98, eva.port_z - 1.10))
	eva.configure_return_console(return_console)
	beacon_lens = lamp.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	beacon = OmniLight3D.new()
	beacon.position = Vector3(0, 0.13, 0.15)
	beacon.light_color = Color(0.63, 0.78, 0.54)
	beacon.light_energy = 0.35
	beacon.omni_range = 2.4
	beacon.light_cull_mask = EXTERIOR
	beacon.shadow_enabled = true
	beacon.add_to_group("eva_independent_light")
	lamp.add_child(beacon)
	cover = _part(station, "ServiceCover")
	blade = _part(drive, "SolarBlade")
	crank = _part(drive, "DriveCrank")
	spare = _part(station, "SparePlug")
	remote_plug = _part(remote, "RemotePlug")
	spare_rest = spare.position
	remote_rest = remote_plug.position
	_cable_end=CABLE_END.new()
	_cable_end.name="ReserveCableEnd"
	remote.add_child(_cable_end)
	var span: MeshInstance3D=_part(route,"CableSegment3").find_children("*","MeshInstance3D",true,false)[0]
	_cable_end.configure(span,remote_plug,_cable_anchor)
	# The moving leaves carry physical collision throughout their motion.
	for pivot in [cover, blade]:
		var body := AnimatableBody3D.new()
		body.sync_to_physics = false
		pivot.add_child(body)
		collisions.append(body)
		for mesh: MeshInstance3D in pivot.find_children("*", "MeshInstance3D", true, false):
			var shape := CollisionShape3D.new()
			shape.shape = mesh.mesh.create_convex_shape(true, true)
			body.add_child(shape)
			shape.global_transform = mesh.global_transform
	_add_control("isolate", "[E] Изолятор СБ-2 / самотест", _part(station, "IsolationLever"), Vector3.ZERO, Vector3(0.20, 0.26, 0.18))
	for i in 2:
		_add_control("latch%d" % i, "[E] Фиксатор крышки %d" % (i + 1), _part(station, "CoverLatch%d" % i), Vector3.ZERO, Vector3(0.15, 0.09, 0.12))
	# Include the lid's leading edge so it cannot occlude an inset pick box.
	_add_control("cover", "[E] Крышка силового блока", cover, Vector3(0, -0.45, 0.02), Vector3(0.70, 0.98, 0.12))
	_add_control("burnt", "[E] Повреждённый разъём", _part(station, "BurntPlug"), Vector3(0, 0, 0.02), Vector3(0.13, 0.15, 0.13))
	_add_control("source", "[E] Резервный кабель A2", spare, Vector3(0, 0.12, 0.04), Vector3(0.28, 0.37, 0.18))
	for i in 3:
		_add_control("clip%d" % i, "[E] Закрепить резервную линию · %d/3" % (i + 1), _part(route, "CableClip%d" % i), Vector3(0, 0.03, 0.07), Vector3(0.24, 0.42, 0.16))
	for key in ["B1", "A2", "B2"]:
		_add_control("port" + key, "[E] Ввод " + key, remote, Vector3(-0.20 if key == "B1" else 0.20 if key == "B2" else 0.0, 0.31, 0.25), Vector3(0.15, 0.20, 0.11))
	_add_control("jam", "[E] Освободить погнутое крепление", _part(drive, "JammedBracket"), Vector3.ZERO, Vector3(0.15, 0.30, 0.15))
	_add_control("crank", "[E] Ручной привод панели", crank, Vector3(0.07, 0, 0.09), Vector3(0.28, 0.17, 0.19))
	_add_control("lock", "[E] Зафиксировать солнечную секцию", _part(drive, "PanelLock"), Vector3.ZERO, Vector3(0.16, 0.13, 0.14))
	# Static housings, route saddles and rails have authored mesh collision, not giant boxes.
	for kit in art.get_children():
		if kit == return_console: continue
		for mesh: MeshInstance3D in kit.find_children("*", "MeshInstance3D", true, false):
			if cover.is_ancestor_of(mesh) or blade.is_ancestor_of(mesh): continue
			var body := StaticBody3D.new()
			mesh.add_child(body)
			var shape := CollisionShape3D.new()
			shape.shape = mesh.mesh.create_trimesh_shape()
			body.add_child(shape)
			collisions.append(body)
	var display := SubViewport.new()
	display.size = Vector2i(320, 64)
	display.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(display)
	var background := ColorRect.new()
	background.size = display.size
	background.color = Color(0.008, 0.025, 0.015)
	display.add_child(background)
	readout = Label.new()
	readout.position = Vector2(8, 3)
	readout.size = Vector2(304, 58)
	readout.add_theme_font_override("font", preload("res://assetss/ui/fonts/CascadiaMono.ttf"))
	readout.add_theme_font_size_override("font_size", 16)
	readout.add_theme_color_override("font_color", Color(0.26, 0.58, 0.38))
	display.add_child(readout)
	var glass: MeshInstance3D = _part(station, "DiagnosticGlass").find_children("*", "MeshInstance3D", true, false)[0]
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.albedo_texture = display.get_texture()
	glass.material_override = material
	_build_ui()
	_sync_art()
	_set_collision(false)
	art.hide()
	_hull_triangles = null
	_wall_cache.clear()

func _kit(key: String, at: Vector3) -> Node3D:
	var kit := (load(ASSETS + key + ".glb") as PackedScene).instantiate() as Node3D
	kit.name = key + str(art.get_child_count())
	kit.position = at
	# Sample the complete footprint, including the rear of the mounting feet.
	var footprint := Rect2(-0.65, 0.0, 1.30, 1.0)
	var back := 0.16
	match key:
		"remote_box": footprint = Rect2(-0.35, 0.0, 0.70, 0.60)
		"solar_drive": footprint = Rect2(-0.18, 0.0, 2.63, 1.45)
		"service_rail":
			footprint = Rect2(-0.49, 0.0, 0.98, 1.08)
			back = 0.05
		"hatch_beacon":
			footprint = Rect2(-0.12, 0.0, 0.24, 0.25)
			back = 0.06
		"return_button":
			footprint = Rect2(-0.17, 0.0, 0.34, 0.46)
			back = 0.06
	var wall := INF
	var across := ceili(footprint.size.x / 0.05)
	var high := ceili(footprint.size.y / 0.10)
	for i in across + 1:
		for j in high + 1:
			var z := at.z + footprint.position.x + footprint.size.x * float(i) / across
			var y := at.y + footprint.position.y + footprint.size.y * float(j) / high
			wall = minf(wall, _wall_x(Vector3(0, y, z)))
	kit.position.x = wall - back
	kit.rotation.y = -PI * 0.5
	art.add_child(kit)
	var mounts: Array[Vector3] = []
	match key:
		"service_box":
			mounts = [Vector3(-0.55, 0.10, -0.085), Vector3(0.55, 0.10, -0.085), Vector3(-0.43, 0.88, -0.14), Vector3(0.43, 0.88, -0.14)]
		"remote_box":
			mounts = [Vector3(-0.25, 0.10, -0.105), Vector3(0.25, 0.10, -0.105), Vector3(-0.25, 0.50, -0.105), Vector3(0.25, 0.50, -0.105)]
		"solar_drive":
			mounts = [Vector3(-0.09, 0.07, -0.12), Vector3(0.09, 0.27, -0.12), Vector3(0, 1.32, -0.02)]
		"service_rail":
			# Each handhold seats independently on the lower and upper hull profiles.
			for level in 2:
				var handhold := _part(kit, "Handhold%d" % level)
				var seat := INF
				for i in 25:
					for dy in [-0.05, 0.0, 0.05]:
						var point := handhold.global_position + Vector3(0, dy, -0.48 + 0.04 * i)
						seat = minf(seat, _wall_x(point))
				handhold.global_position.x = seat - 0.05
				for z in [-0.43, 0.43]:
					_add_hull_mount(kit, handhold.to_global(Vector3(z, 0, -0.0275)))
		"hatch_beacon":
			mounts = [Vector3(-0.07, 0.10, -0.04), Vector3(0.07, 0.10, -0.04)]
		"return_button":
			mounts = [Vector3(-0.11, 0.055, -0.0375), Vector3(0.11, 0.405, -0.0375)]
	for point in mounts: _add_hull_mount(kit, kit.to_global(point))
	for mesh: MeshInstance3D in kit.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = EXTERIOR
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as BaseMaterial3D
			if material:
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				material.metallic_specular = 0.15
	return kit

func _fit_route() -> void:
	# Follow the ribs with bounded bends and retain both connector endpoints.
	var samples := PackedFloat32Array()
	var steps := 72
	var spacing := 3.6 / steps
	for i in steps + 1:
		var wall := INF
		for dy in [-0.065, 0.0, 0.065]:
			for dz in [-0.03, 0.0, 0.03]:
				wall = minf(wall, _wall_x(Vector3(0, station.position.y + 0.61 + dy, station.position.z - i * spacing + dz)))
		samples.append(wall - 0.15)
	samples[0] = station.position.x - 0.25
	samples[steps] = remote.position.x - 0.25
	for i in range(1, steps + 1): samples[i] = minf(samples[i], samples[i - 1] + spacing * 0.8)
	for i in range(steps - 1, -1, -1): samples[i] = minf(samples[i], samples[i + 1] + spacing * 0.8)
	var clips_to_move: Array[Node3D] = []
	for i in 3: clips_to_move.append(_part(route, "CableClip%d" % i))
	for mesh: MeshInstance3D in route.find_children("*", "MeshInstance3D", true, false):
		var under_clip := false
		for clip in clips_to_move:
			if clip.is_ancestor_of(mesh): under_clip = true
		if under_clip: continue
		var fitted := ArrayMesh.new()
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i in vertices.size():
				var world := mesh.to_global(vertices[i])
				world.x += _route_offset(world.z, samples)
				vertices[i] = mesh.to_local(world)
			arrays[Mesh.ARRAY_VERTEX] = vertices
			fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			fitted.surface_set_material(surface, mesh.mesh.surface_get_material(surface))
		mesh.mesh = fitted
	for clip in clips_to_move:
		clip.global_position.x += _route_offset(clip.global_position.z, samples)
	for i in range(1, 4):
		var point := route.to_global(Vector3(-0.9 * i, 0.61, 0.135))
		point.x += _route_offset(point.z, samples)
		_add_hull_mount(route, point)
	var last_support:=route.to_global(Vector3(-2.7,.61,.25))
	last_support.x+=_route_offset(last_support.z,samples)
	_cable_anchor=remote.to_local(last_support)

func _route_offset(z: float, samples: PackedFloat32Array) -> float:
	var index := clampf((station.position.z - z) / 3.6, 0.0, 1.0) * (samples.size() - 1)
	var lower := mini(floori(index), samples.size() - 2)
	return lerpf(samples[lower], samples[lower + 1], index - lower) - route.position.x + 0.25

func _add_hull_mount(kit: Node3D, start: Vector3) -> void:
	var end := Vector3(_wall_x(start) - 0.010, start.y, start.z)
	var distance := end.x - start.x
	if distance < 0.003: return
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.22, 0.24, 0.23)
	material.roughness = 0.86
	var index := kit.get_child_count()
	var post := MeshInstance3D.new()
	post.name = "HullMountPost%d" % index
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.022
	cylinder.bottom_radius = 0.028
	cylinder.height = distance + 0.012
	cylinder.radial_segments = 8
	cylinder.material = material
	post.mesh = cylinder
	kit.add_child(post)
	post.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, Vector3.RIGHT)), (start + end) * 0.5)
	# The foot follows the surface under its corners, leaving no unsupported edge.
	var box := BoxMesh.new()
	box.size = Vector3(0.014, 0.10, 0.10)
	var arrays := box.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in vertices.size():
		var point := end + vertices[i]
		point.x = _wall_x(point) - (0.002 if vertices[i].x > 0 else 0.016)
		vertices[i] = kit.to_local(point)
		normals[i] = kit.global_basis.inverse() * normals[i]
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var pad := MeshInstance3D.new()
	pad.name = "HullMountFoot%d" % index
	var fitted := ArrayMesh.new()
	fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	fitted.surface_set_material(0, material)
	pad.mesh = fitted
	kit.add_child(pad)

func _wall_x(point: Vector3) -> float:
	var key := Vector2(point.y, point.z)
	if _wall_cache.has(key): return _wall_cache[key]
	var hull := eva.get("_hull_root") as MeshInstance3D
	var start := hull.to_local(Vector3(-8, point.y, point.z))
	var hit := _hull_triangles.intersect_ray(start, hull.global_basis.inverse() * Vector3.RIGHT)
	var result := hull.to_global(hit["position"]).x if not hit.is_empty() else -3.8
	_wall_cache[key] = result
	return result

func _part(kit: Node, prefix: String) -> Node3D:
	for child in kit.find_children(prefix + "*", "Node3D", true, false):
		if not child is MeshInstance3D: return child as Node3D
	assert(false, "Solar repair: missing pivot " + prefix)
	return null

func _add_control(key: String, title: String, pivot: Node3D, offset: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "Control_" + key
	body.set_script(CONTROL)
	body.set("repair", self)
	body.set("action_id", key)
	body.set("prompt", title)
	pivot.add_child(body)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	shape.position = offset
	body.add_child(shape)
	controls[key] = body
	collisions.append(body)

func control_point(key: String) -> Vector3:
	return controls[key].get_child(0).global_position

func _set_collision(enabled: bool) -> void:
	_solid_enabled = enabled
	for body in collisions: body.collision_layer = (1 | GRIP | (PICK if body.get_script() == CONTROL else 0)) if enabled else 0

func _build_ui() -> void:
	var ui := CanvasLayer.new()
	ui.layer = 114
	add_child(ui)
	objective = Label.new()
	objective.position = Vector2(30, 112)
	objective.add_theme_font_size_override("font_size", 19)
	objective.add_theme_color_override("font_color", Color(0.72, 0.79, 0.73))
	objective.add_theme_color_override("font_shadow_color", Color.BLACK)
	objective.add_theme_constant_override("shadow_offset_x", 2)
	objective.add_theme_constant_override("shadow_offset_y", 2)
	ui.add_child(objective)
	hint = Label.new()
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_left = 35
	hint.offset_right = -35
	hint.offset_top = -180
	hint.offset_bottom = -100
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.offset_top = -235
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 20)
	hint.add_theme_color_override("font_color", Color(0.86, 0.88, 0.77))
	hint.add_theme_color_override("font_shadow_color", Color.BLACK)
	hint.add_theme_constant_override("shadow_offset_x", 2)
	hint.add_theme_constant_override("shadow_offset_y", 2)
	ui.add_child(hint)
	_guide = Control.new()
	_guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guide.draw.connect(func(): _guide.draw_rect(Rect2(-11, -11, 22, 22), Color(0.77, 0.76, 0.58), false, 1.5))
	ui.add_child(_guide)

func diagnose() -> void:
	diagnosed = true
	if complete:
		ship.show_message("СБ-2 · РЕЗЕРВНАЯ ЛИНИЯ ИСПРАВНА\nСекция развёрнута и зафиксирована. Контроллер ожидает освещения панели.", 7.0)
		return
	ship.show_message("СБ-2 · ЛЕВЫЙ БОРТ\nОбрыв силовой линии A1. Привод секции заблокирован.\nРезерв A2 хранится под крышкой. Внешний блок — по поручням вперёд от шлюза.", 9.0)

func next_control() -> String:
	if complete or testing: return ""
	if not isolated: return "isolate"
	if not dead_removed or not source_connected:
		if not cover_open:
			for i in 2:
				if not latches[i]: return "latch%d" % i
			return "cover"
		return "burnt" if not dead_removed else "source"
	for i in 3:
		if not clips[i]: return "clip%d" % i
	if not remote_connected: return "portA2"
	if not jam_released: return "jam"
	if deployment < 0.96: return "crank"
	if not panel_locked: return "lock"
	if cover_open: return "cover"
	for i in 2:
		if latches[i]: return "latch%d" % i
	return "isolate"

func cable_status() -> String:
	return "Начало: %s  ·  Скобы: %d/3  ·  Конец: %s" % ["подключено" if source_connected else "в блоке СБ-2", clips.count(true), "подключён" if remote_connected else "свободен"]

func cable_blocker() -> String:
	if not source_connected: return "Сначала подключите НАЧАЛО A2 — бухта справа внутри большого силового блока."
	var missing: Array[String] = []
	for i in 3:
		if not clips[i]: missing.append(str(i + 1))
	if not missing.is_empty(): return "Начало A2 уже подключено. Закройте скобы №%s на жёлтой линии (%d/3)." % [", ".join(missing), clips.count(true)]
	return ""

func target_name(key: String) -> String:
	if key.begins_with("clip"): return "Скоба №" + str(int(key.trim_prefix("clip")) + 1)
	if key.begins_with("latch"): return "Фиксатор крышки №" + str(int(key.trim_prefix("latch")) + 1)
	return {"isolate": "Изолятор I / 0", "cover": "Крышка блока СБ-2", "burnt": "Снять повреждённый A1", "source": "НАЧАЛО кабеля A2", "portA2": "КОНЕЦ A2 → среднее гнездо", "jam": "Погнутое крепление", "crank": "Ручной привод", "lock": "Замок секции"}.get(key, key)

func control_hint(key: String) -> String:
	if key.begins_with("clip"):
		var i := int(key.trim_prefix("clip"))
		if clips[i]: return "Скоба №%d ЗАКРЫТА · %d/3" % [i + 1, clips.count(true)]
		if not source_connected: return "Скоба №%d открыта · сначала подключите начало A2 в большом блоке" % (i + 1)
		return "[E] Закрыть скобу №%d · ОТКРЫТА" % (i + 1)
	if key == "source": return "НАЧАЛО A2 уже подключено" if source_connected else "[E] Подключить НАЧАЛО A2 · бухта справа внутри блока"
	if key.begins_with("port"):
		if key != "portA2": return "Разъём %s · кабелю A2 нужно СРЕДНЕЕ жёлтое гнездо A2" % key.trim_prefix("port")
		if remote_connected: return "КОНЕЦ A2 подключён · линия собрана"
		var blocked := cable_blocker()
		return blocked if not blocked.is_empty() else "[E] Вставить КОНЕЦ A2 в среднее гнездо A2"
	if key == "cover": return "[E] Опустить крышку" if cover_open else "[E] Поднять крышку"
	if key.begins_with("latch"):
		var i := int(key.trim_prefix("latch"))
		if cover_open: return "Фиксатор крышки №%d открыт · сначала опустите крышку" % (i + 1)
		return "[E] %s фиксатор крышки №%d" % ["Закрыть" if latches[i] else "Открыть", i + 1]
	if key == "isolate": return "[E] Подать питание / самотест" if isolated else "[E] Отключить изолятор · положение 0"
	return String(controls[key].get("prompt"))

func next_task() -> String:
	if complete: return "СБ-2 · РЕМОНТ ЗАВЕРШЁН\nВернитесь в шлюз"
	if testing: return "СБ-2 · САМОТЕСТ\nПерезапуск контроллера линии…"
	var key := next_control()
	var action := ""
	match key:
		"isolate": action = "Отключите красный изолятор слева от большого блока" if not isolated else "Верните изолятор в I — запустится проверка"
		"latch0", "latch1": action = ("Закройте" if latches[int(key.trim_prefix("latch"))] else "Откройте") + " " + target_name(key).to_lower()
		"cover": action = "Опустите крышку большого блока" if cover_open else "Поднимите крышку большого блока"
		"burnt": action = "Снимите обгоревший разъём A1 внутри блока"
		"source": action = "Подключите НАЧАЛО A2 · бухта справа внутри большого блока"
		"clip0", "clip1", "clip2": action = "Закройте скобу №%d на жёлтом кабеле → дальше к носу" % (int(key.trim_prefix("clip")) + 1)
		"portA2": action = "Подключите КОНЕЦ A2 → среднее жёлтое гнездо малого блока"
		"jam": action = "Поднимитесь к шарниру: погнутое крепление находится над рукояткой"
		"crank": action = "[E] Взяться за привод · затем ЛКМ + мышь вправо"
		"lock": action = "Закройте замок солнечной секции"
	return "СБ-2 · РЕМОНТ\n" + cable_status() + "\n" + action

func _say(message: String) -> void:
	_note = message
	_note_time = 4.0

func use_control(key: String, operator: CharacterBody3D) -> void:
	if operator != player or eva.phase != eva.Phase.OUTSIDE or testing: return
	if focused:
		end_focus()
		return
	# The visible surface can be in reach while the part's pivot is farther away.
	var target := _aim_control()
	if target == null or target != controls.get(key): return
	if complete:
		_say("СБ-2 · линия исправна, привод зафиксирован")
		return
	if key == "isolate":
		if not isolated:
			isolated = true
			_say("Линия СБ-2 отключена. Можно вскрывать блок.")
		else:
			var missing := _missing_for_test()
			if not missing.is_empty():
				_say("САМОТЕСТ НЕ РАЗРЕШЁН: " + missing)
				return
			_run_test()
	elif key.begins_with("latch"):
		if not isolated:
			_say("Сначала отключите изолятор I / 0 слева от крышки")
			return
		if cover_open:
			_say("Сначала опустите крышку")
			return
		var index := int(key.trim_prefix("latch"))
		latches[index] = not latches[index]
	elif key == "cover":
		if not isolated or latches.has(false):
			_say("Изолируйте линию и откройте оба фиксатора крышки")
			return
		cover_open = not cover_open
	elif key == "burnt" or key == "source":
		if not isolated or not cover_open:
			_say("Разъёмы доступны после изоляции и открытия крышки")
			return
		if key == "burnt": dead_removed = true
		elif not dead_removed:
			_say("Сначала снимите обгоревший разъём A1")
			return
		else:
			if source_connected:
				_say("НАЧАЛО A2 уже подключено. Следуйте по жёлтой линии к скобам 1–3.")
				return
			source_connected = true
			_say("НАЧАЛО A2 подключено. Кабель лежит в направляющих: закройте скобы 1–3, затем подключите конец в малом блоке.")
	elif key.begins_with("clip"):
		if not source_connected:
			_say("Сначала подключите резерв A2 в силовом блоке")
			return
		var i := int(key.trim_prefix("clip"))
		if clips[i]:
			_say("Скоба №%d уже ЗАКРЫТА. %s" % [i + 1, cable_blocker()])
			return
		clips[i] = true
		_say("Скоба №%d закрыта · %d/3. %s" % [i + 1, clips.count(true), "Теперь вставьте КОНЕЦ A2 в среднее гнездо малого блока." if not clips.has(false) else "Следующая — №" + str(clips.find(false) + 1)])
	elif key.begins_with("port"):
		var blocked := cable_blocker()
		if not blocked.is_empty():
			_say(blocked)
			return
		if key != "portA2":
			_say("Несовместимый ключ разъёма. На резервном кабеле маркировка A2.")
			return
		remote_connected = true
		_say("Резерв A2 замкнут. Осталось восстановить привод секции.")
	elif key == "jam":
		if not isolated:
			_say("Отключите изолятор перед работой с приводом")
			return
		jam_released = true
	elif key == "crank":
		if not jam_released:
			_say("Привод упирается в погнутое крепление у шарнира")
			return
		if panel_locked:
			_say("Секция уже зафиксирована")
			return
		begin_focus()
	elif key == "lock":
		if deployment < 0.96:
			_say("Доведите секцию ручным приводом до зелёной отметки")
			return
		panel_locked = true
		deployment = 1.0
	_sync_art(true)
	_contact_sound(key)

func _missing_for_test() -> String:
	if not dead_removed: return "повреждённый разъём не снят"
	if not source_connected or not remote_connected or clips.has(false): return "резерв A2 не собран"
	if not panel_locked: return "секция панели не зафиксирована"
	if cover_open: return "крышка силового блока открыта"
	if latches.has(true): return "фиксаторы крышки открыты"
	return ""

func _contact_sound(action := "isolate") -> void:
	# These are vibrations transmitted through the held service unit, not sound in vacuum.
	var cue := "solar_latch"
	if action == "cover": cue = "solar_cover"
	elif action == "burnt": cue = "connector_out"
	elif action == "source" or action.begins_with("port"): cue = "connector_in"
	elif action.begins_with("clip"): cue = "cable_clip"
	get_node("/root/GameAudio").play_cue(cue, controls.get(action) as Node3D)

func begin_focus() -> void:
	focused = true
	dragging = false
	eva.call("_stop_grip")
	eva.set("drift", Vector3.ZERO)
	player.is_interacting = true
	player.camera_position_managed = true
	player.interacting_object = controls["crank"]
	_say("ЛКМ + мышь вправо — вращать рукоятку. E или Esc — отпустить.")

func turn_crank(pixels: float) -> void:
	if not focused or panel_locked: return
	var previous := deployment
	deployment = clampf(deployment + pixels * 0.0012, 0, 1)
	if not is_equal_approx(previous,deployment): get_node("/root/GameAudio").play_cue("crank_tick",controls.get("crank") as Node3D)
	_sync_art()

func end_focus() -> void:
	focused = false
	dragging = false
	player.is_interacting = false
	player.camera_position_managed = false
	player.interacting_object = null
	eva.set("drift", Vector3.ZERO)

func _input(event: InputEvent) -> void:
	if not focused:
		if eva.phase == EVA.Phase.OUTSIDE and event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_E or event.keycode == KEY_E):
			var target := _aim_control()
			if target:
				use_control(target.get("action_id"), player)
				get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode in [KEY_E, KEY_ESCAPE] or event.keycode in [KEY_E, KEY_ESCAPE]):
		end_focus()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if dragging: turn_crank(event.relative.x - event.relative.y * 0.25)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and focused: end_focus()

func _run_test() -> void:
	testing = true
	beacon.light_energy = 0.0
	readout.text = "САМОТЕСТ\nПЕРЕЗАПУСК…"
	_say("Контроллер перезапускается…")
	_contact_sound()
	await get_tree().create_timer(2.2).timeout
	complete = true
	testing = false
	isolated = false
	beacon.light_energy = 0.35
	_sync_art()
	_say("СБ-2 · резервная линия исправна. Секция зафиксирована. Возвращайтесь в шлюз.")
	repaired.emit()

func _pose(node: Node3D, property: String, target: Variant, animated: bool) -> void:
	if animated:
		create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT).tween_property(node, property, target, 0.7 if node == cover else 0.3)
	else:
		node.set_indexed(NodePath(property), target)

func _sync_art(animated := false) -> void:
	_pose(cover, "rotation:x", deg_to_rad(-105.0) if cover_open else 0.0, animated)
	for i in 2:
		_pose(_part(station, "CoverLatch%d" % i), "rotation:z", PI * 0.5 if latches[i] else 0.0, animated)
	_pose(_part(station, "IsolationLever"), "rotation:z", PI * 0.5 if isolated else 0.0, animated)
	_part(station, "BurntPlug").visible = not dead_removed
	spare.position = Vector3(-0.19, 0.49, 0.22) if source_connected else spare_rest
	_part(station, "SpareCoil").visible = not source_connected
	_part(route, "SourceTail").visible = source_connected
	if _plug_tween and _plug_tween.is_valid():_plug_tween.kill()
	var plug_target:=remote_rest if remote_connected else remote_rest+Vector3(0,-.15,.15)
	if animated and not remote_plug.position.is_equal_approx(plug_target):
		_plug_tween=create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_plug_tween.tween_method(_move_remote_plug,remote_plug.position,plug_target,.3)
	else:_move_remote_plug(plug_target)
	for i in 3:
		_part(route, "CableClip%d" % i).rotation.x = 0.0 if clips[i] else deg_to_rad(-65)
	_part(drive, "JammedBracket").visible = not jam_released
	blade.rotation.y = deg_to_rad(-68.0) * deployment
	crank.rotation.z = -TAU * 3.0 * deployment
	_part(drive, "PanelLock").rotation.z = PI * 0.5 if panel_locked else 0.0
	for body in collisions:
		body.collision_layer = (1 | GRIP | (PICK if body.get_script() == CONTROL else 0)) if _solid_enabled and body.get_parent().is_visible_in_tree() else 0
	readout.text = "СБ-2  РЕЗЕРВ ГОТОВ\nПРИВОД ЗАФИКСИРОВАН\nОЖИДАНИЕ СВЕТА" if complete else "A1  ОБРЫВ\nA2  %s\nПРИВОД  %03d%%" % ["ЗАМКНУТ" if remote_connected else "РАЗОМКНУТ", int(deployment * 100)]
	controls["burnt"].collision_layer = 0 if dead_removed or not _solid_enabled else 1 | GRIP | PICK
	controls["source"].set("prompt", "[E] Резерв A2 подключён" if source_connected else "[E] Подключить резервный кабель A2")
	for key in controls: controls[key].set("prompt", control_hint(key))

func _move_remote_plug(position: Vector3) -> void:
	remote_plug.position=position
	_cable_end.rebuild()

func _process(delta: float) -> void:
	if not is_instance_valid(eva): return
	var outside: bool = eva.phase == eva.Phase.OUTSIDE
	art.visible = eva.get("_hull_root").visible
	if outside != _solid_enabled:
		_set_collision(outside)
		_sync_art()
	objective.visible = not focused and (outside or (ship.get("powered") and not complete))
	hint.visible = outside
	objective.text = next_task()
	if not outside:
		objective.text = "СБ-2 · НЕТ ЗАРЯДА\nДиагностика — на пилотском компьютере" if not diagnosed else "СБ-2 · ПОВРЕЖДЕНЫ ЛИНИЯ И ПРИВОД\nВыйдите через шлюз. Блок — по поручням вперёд вдоль левого борта."
	_note_time = maxf(0, _note_time - delta)
	var hit := _aim_control() if outside else null
	if focused:
		hint.text = "ПРИВОД · %03d%%\nЛКМ + мышь вправо · E / Esc — отпустить%s" % [int(deployment * 100), " · ЗЕЛЁНАЯ ОТМЕТКА" if deployment >= 0.96 else ""]
	else:
		var context := control_hint(hit.get("action_id")) if hit else ""
		hint.text = context + ("\n" if not context.is_empty() else "") + _note if _note_time > 0 and _note != context else context
	_update_guide(outside)

func _update_guide(outside: bool) -> void:
	var key := next_control()
	_guide.visible = false
	if not outside or focused or key.is_empty(): return
	var point := control_point(key)
	var camera := player.camera
	if camera.is_position_behind(point) or camera.global_position.distance_to(point) > 5.0: return
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, point, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and camera.global_position.distance_to(hit["position"]) + 0.16 < camera.global_position.distance_to(point): return
	var screen := camera.unproject_position(point)
	var viewport := get_viewport().get_visible_rect().size
	if screen.x < 30 or screen.x > viewport.x - 220 or screen.y < 210 or screen.y > viewport.y - 230: return
	_guide.visible = true
	_guide.position = screen

func _aim_control() -> CollisionObject3D:
	var start := player.camera.global_position
	var end := start - player.camera.global_basis.z * 2.75
	var query := PhysicsRayQueryParameters3D.create(start, end, PICK)
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)
	if hit.is_empty(): return null
	query.collision_mask = 1
	var solid := space.intersect_ray(query)
	if not solid.is_empty() and start.distance_to(solid["position"]) + 0.12 < start.distance_to(hit["position"]): return null
	return hit["collider"] as CollisionObject3D

func get_repair_state() -> Dictionary:
	return {"diagnosed": diagnosed, "isolated": isolated, "latches": latches.duplicate(), "cover_open": cover_open, "dead_removed": dead_removed, "source_connected": source_connected, "clips": clips.duplicate(), "remote_connected": remote_connected, "jam_released": jam_released, "deployment": deployment, "panel_locked": panel_locked, "complete": complete}

func restore_repair_state(state: Dictionary) -> void:
	if focused: end_focus()
	for key in ["diagnosed", "isolated", "cover_open", "dead_removed", "source_connected", "remote_connected", "jam_released", "panel_locked", "complete"]:
		set(key, bool(state.get(key, false)))
	latches = state.get("latches", [false, false]).duplicate()
	clips = state.get("clips", [false, false, false]).duplicate()
	deployment = clampf(float(state.get("deployment", 0)), 0, 1)
	_sync_art()
