extends Node3D
## Readouts are textures on physical instruments and paper, never screen-space panels.
const FONT := preload("res://assetss/ui/fonts/CascadiaMono.ttf")
const DIGITS := ["-----", ".----", "..---", "...--", "....-", ".....", "-....", "--...", "---..", "----."]
var ship: Node3D
var player: Player
var radio_unit: Node3D
var keypad: Node3D
var knob: Node3D
var replay_button: Node3D
var keys := {}
var nav_status: Label
var nav_values: Label
var oxygen: Label
var tape: Label
var held_tape: Label
var panel: Node3D
var note_open := false
var _note_tween: Tween
var fade: ColorRect
var stress: ColorRect
var _paper_record: Node3D
var _paper_card: Node3D
var _powered := true
var _nav_glass: MeshInstance3D
var _nav_readout: ShaderMaterial

func configure(hub: Node3D, operator: Player) -> void:
	ship = hub
	player = operator

func _ready() -> void:
	_build_radio()
	_build_navigation()
	_build_papers()
	_build_effects()

func surface(parent: Node3D, title: String, size: Vector2, resolution: Vector2i, at: Vector3, paper := false) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.name = title + "Texture"
	viewport.size = resolution
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var background := ColorRect.new()
	background.size = resolution
	background.color = Color(0.76, 0.72, 0.60) if paper else Color(0.006, 0.022, 0.012)
	viewport.add_child(background)
	var mesh := MeshInstance3D.new()
	mesh.name = title
	var quad := QuadMesh.new()
	quad.size = size
	mesh.mesh = quad
	var material := StandardMaterial3D.new()
	material.albedo_texture = viewport.get_texture()
	material.roughness = 1.0
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if not paper:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material_override = material
	parent.add_child(mesh)
	mesh.position = at
	return viewport

func caption(viewport: SubViewport, value: String, at: Vector2, font_size: int, paper := false) -> Label:
	var label := Label.new()
	label.text = value
	label.position = at
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(0.025, 0.028, 0.02) if paper else Color(0.47, 0.77, 0.43))
	viewport.add_child(label)
	return label

func _build_radio() -> void:
	radio_unit = ship.get_node("TripoRadio")
	knob = radio_unit.find_child("FrequencyKnob", true, false)
	replay_button = radio_unit.find_child("ReplayButton", true, false)
	bind(radio_unit, "radio", "[E] Настроить приёмник")
	bind_part(knob, "radio", "[E] Частотная ручка", Vector3(0.16, 0.16, 0.07))
	bind_part(replay_button, "radio_replay", "[E] Повторить сигнал", Vector3(0.14, 0.05, 0.14))

func _build_navigation() -> void:
	var console := ship.get_node("TripoConsole0") as Node3D
	var screen := Node3D.new()
	screen.name = "NavigationGlassMount"
	ship.add_child(screen)
	screen.position = Vector3(-1.1, 1.295, 0.854)
	var viewport := surface(screen, "NavigationCRT", Vector2(0.326, 0.228), Vector2i(384, 268), Vector3.ZERO)
	_nav_glass = screen.get_node("NavigationCRT")
	_nav_glass.hide()
	_nav_readout = ShaderMaterial.new()
	_nav_readout.shader = preload("res://shaders/shuttle_nav_glass.gdshader")
	_nav_readout.set_shader_parameter("readout", viewport.get_texture())
	for mesh: MeshInstance3D in console.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var authored := mesh.get_active_material(i) as BaseMaterial3D
			if authored:
				_nav_readout.set_shader_parameter("base_texture", authored.albedo_texture)
				_nav_readout.set_shader_parameter("base_color", authored.albedo_color)
				mesh.set_surface_override_material(i, _nav_readout)
	nav_status = caption(viewport, "ОЖИДАНИЕ ПАКЕТА", Vector2(28, 7), 24)
	nav_values = caption(viewport, "X _\nY _\nZ _", Vector2(35, 40), 52)
	nav_values.add_theme_color_override("font_color", Color(0.65, 0.94, 0.52))
	bind(console, "nav", "[E] Ввести координаты")
	keypad = load("res://assetss/blender/signal_controls/keypad.glb").instantiate()
	keypad.name = "NavigationKeypad"
	ship.add_child(keypad)
	keypad.position = Vector3(-0.67, 0.9005, 0.66)
	bind(keypad, "nav", "[E] Клавиатура навигации")
	for i in 10: keys[str(i)] = keypad.find_child("Key" + str(i), true, false)
	keys["back"] = keypad.find_child("KeyBack", true, false)
	keys["enter"] = keypad.find_child("KeyEnter", true, false)

func paper(title: String, at: Vector3, size: Vector2, resolution: Vector2i) -> Dictionary:
	var mount := Node3D.new()
	mount.name = title
	ship.add_child(mount)
	mount.position = at
	# Text reads from the central passage, towards the starboard desk.
	mount.basis = Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP)
	var viewport := surface(mount, title + "Sheet", size, resolution, Vector3.ZERO, true)
	var backing := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(size.x, size.y, 0.0015)
	backing.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.42, 0.32)
	mat.roughness = 1
	backing.material_override = mat
	mount.add_child(backing)
	backing.position.z = -0.001
	return {"mount":mount, "viewport":viewport}

func _build_papers() -> void:
	var record := paper("MorseRecorderPaper", Vector3(1.81, 0.952, 6.20), Vector2(0.30, 0.20), Vector2i(512, 352))
	_paper_record = record.mount
	caption(record.viewport, "ЦУП / ЗАПИСЬ 01", Vector2(20, 12), 28, true)
	tape = caption(record.viewport, "НЕТ ПАКЕТА", Vector2(20, 88), 28, true)
	caption(record.viewport, "КОРОТКИЙ = .  ДЛИННЫЙ = -", Vector2(20, 305), 20, true)
	bind_part(_paper_record, "radio_record", "[E] Прочитать запись Морзе", Vector3(0.37, 0.25, 0.012))
	var card := paper("MorseDigitCard", Vector3(1.87, 0.952, 5.26), Vector2(0.37, 0.25), Vector2i(512, 352))
	_paper_card = card.mount
	caption(card.viewport, "КАРТОЧКА РАДИСТА", Vector2(20, 12), 28, true)
	caption(card.viewport, "ЦУП 145.80 МГц", Vector2(20, 47), 22, true)
	caption(card.viewport, digit_card(), Vector2(12, 84), 28, true)
	bind_part(_paper_card, "radio_card", "[E] Прочитать коды цифр", Vector3(0.37, 0.25, 0.012))
	panel = Node3D.new()
	panel.name = "HeldRadioNote"
	player.camera.add_child(panel)
	var note := surface(panel, "RadioNote", Vector2(0.32, 0.40), Vector2i(512, 640), Vector3.ZERO, true)
	caption(note, "ЦУП / ЗАПИСЬ ПАКЕТА", Vector2(20, 12), 30, true)
	caption(note, "ОДНА ЦИФРА НА КАЖДУЮ ОСЬ", Vector2(20, 54), 23, true)
	held_tape = caption(note, "НЕТ ПАКЕТА", Vector2(24, 102), 42, true)
	caption(note, "КОДЫ ЦИФР", Vector2(20, 300), 30, true)
	caption(note, digit_card(), Vector2(12, 350), 28, true)
	caption(note, "ТОЧКА — КОРОТКО / ТИРЕ — ДОЛГО", Vector2(20, 595), 22, true)
	panel.position = Vector3(0, -0.65, -0.45)
	panel.hide()

func attach_oxygen(system: Node3D) -> void:
	# Render on the generator's existing blue glass, without adding a screen mesh.
	var viewport := SubViewport.new()
	viewport.name = "NativeOxygenReadout"
	viewport.size = Vector2i(256, 72)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var background := ColorRect.new()
	background.size = viewport.size
	background.color = Color(0.005, 0.012, 0.022)
	viewport.add_child(background)
	oxygen = caption(viewport, "НОРМА", Vector2(8, 8), 46)
	system.call("set_display_texture", viewport.get_texture())

func _build_effects() -> void:
	var effects := CanvasLayer.new()
	effects.name = "EyelidsAndBreathing"
	effects.layer = 118
	add_child(effects)
	stress = ColorRect.new()
	stress.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/eva_panic.gdshader")
	stress.material = material
	effects.add_child(stress)
	stress.hide()
	fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 0)
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	effects.add_child(fade)

func bind(node: Node3D, action: String, prompt: String) -> void:
	var body := StaticBody3D.new()
	body.name = action + "Station"
	body.set_script(preload("res://scripts/shuttle_interactable.gd"))
	body.set("hub", ship)
	body.set("action_id", action)
	body.set("prompt", prompt)
	node.add_child(body)
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is QuadMesh: continue
		var shape := CollisionShape3D.new()
		shape.shape = mesh.mesh.create_trimesh_shape()
		body.add_child(shape)
		shape.global_transform = mesh.global_transform

func bind_part(node: Node3D, action: String, prompt: String, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.set_script(preload("res://scripts/shuttle_interactable.gd"))
	body.set("hub", ship)
	body.set("action_id", action)
	body.set("prompt", prompt)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	node.add_child(body)

static func digit_card() -> String:
	var lines := PackedStringArray()
	for i in 5: lines.append("%d %s   %d %s" % [i, spaced(DIGITS[i]), i+5, spaced(DIGITS[i+5])])
	return "\n".join(lines)

static func spaced(code: String) -> String:
	return " ".join(code.split(""))

static func encode(values: PackedStringArray) -> String:
	var lines := PackedStringArray()
	for i in values.size():
		var symbols := PackedStringArray()
		for number in values[i]: symbols.append(spaced(DIGITS[number.to_int()]))
		lines.append("%s  %s" % [["X", "Y", "Z"][i], "   ".join(symbols)])
	return "\n".join(lines)

func show_mode(mode: String, received: bool, code: String, frequency: float, note_position := Vector3(0, -0.06, -0.45)) -> void:
	set_frequency(frequency)
	tape.text = code if received else "НЕТ ПАКЕТА"
	held_tape.text = tape.text
	if mode == "nav": nav_status.text = "ВВЕДИТЕ X / Y / Z" if received else "ОЖИДАНИЕ ПАКЕТА"
	if mode == "journal":
		raise_note(note_position)

func raise_note(note_position := Vector3(0, -0.03, -0.40)) -> void:
	if _note_tween and _note_tween.is_valid(): _note_tween.kill()
	if not note_open: ship.call("play_foley", "paper_raise", panel)
	note_open = true
	panel.scale = Vector3.ONE
	if not panel.visible: panel.position = Vector3(note_position.x, -0.65, note_position.z)
	panel.show()
	_note_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_note_tween.tween_property(panel, "position", note_position, 0.45)

func lower_note(immediate := false) -> void:
	if _note_tween and _note_tween.is_valid(): _note_tween.kill()
	if note_open and not immediate: ship.call("play_foley", "paper_lower", panel)
	note_open = false
	if immediate:
		panel.hide()
		return
	if not panel.visible: return
	_note_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_note_tween.tween_property(panel, "position", Vector3(panel.position.x, -0.65, panel.position.z), 0.3)
	_note_tween.tween_callback(panel.hide)

func set_frequency(frequency: float) -> void:
	# A physical potentiometer has limited travel; the pilot's wrist cannot spin.
	knob.rotation.z = -(frequency - 145.10) * deg_to_rad(60)

func set_powered(value: bool) -> void:
	if value == _powered: return
	_powered = value
	_nav_readout.set_shader_parameter("powered", value)

func set_story_readout(title: String, lines: PackedStringArray) -> void:
	# Reuse the authored navigation glass; no new screen or screen-space panel.
	nav_status.add_theme_font_size_override("font_size", 20)
	nav_values.add_theme_font_size_override("font_size", 18)
	nav_status.text = title
	nav_values.text = "\n".join(lines)

func set_nav_values(values: PackedStringArray, axis: int, accepted := false) -> void:
	nav_status.add_theme_font_size_override("font_size", 24)
	nav_values.add_theme_font_size_override("font_size", 52)
	var lines := PackedStringArray()
	for i in 3: lines.append("%s %s%s" % [["X", "Y", "Z"][i], values[i].rpad(1, "_"), " <" if i == axis and not accepted else ""])
	nav_values.text = "\n".join(lines)
	if accepted: nav_status.text = "КУРС ПРИНЯТ"

func press_key(key: String) -> Node3D:
	var node := keys.get(key) as Node3D
	if node:
		var home := node.position.y
		var press := create_tween()
		press.tween_property(node, "position:y", home - 0.003, 0.06)
		press.tween_property(node, "position:y", home, 0.10)
	return node

func set_stress(amount: float, pulse: float) -> void:
	stress.visible = amount > 0.01
	(stress.material as ShaderMaterial).set_shader_parameter("amount", amount)
	(stress.material as ShaderMaterial).set_shader_parameter("pulse", pulse)
