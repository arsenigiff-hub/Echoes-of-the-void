extends CanvasLayer

var lines := PackedStringArray()
var line_starts := PackedFloat32Array()
var reference_duration := 8.359
var fade: ColorRect
var speaker: Label
var subtitle: Label
var status: Label
var skip_hint: Label

func _ready() -> void:
	layer = 100
	var pixels := ColorRect.new()
	pixels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pixels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/pixel_psx.gdshader")
	var parameters := {"pixel_size": 2.0, "grain": 0.012, "dither": 0.5, "color_levels": 32.0, "brightness": 1.0, "vignette": 0.22}
	for parameter: String in parameters:
		material.set_shader_parameter(parameter, parameters[parameter])
	material.set_shader_parameter("tint", Vector3(0.99, 1, 1.01))
	pixels.material = material
	add_child(pixels)
	fade = ColorRect.new()
	fade.name = "FadeToBlack"
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.color = Color.BLACK
	add_child(fade)
	speaker = _label(18, Color(0.67, 0.74, 0.72))
	var message: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/intro_departure.json"))
	lines = PackedStringArray(message["mira_lines"])
	line_starts = PackedFloat32Array(message["mira_line_starts"])
	reference_duration = message["recording_duration"]
	speaker.text = message["speaker"]
	_bottom(speaker, -132, -104)
	subtitle = _label(27, Color(0.92, 0.92, 0.86))
	_bottom(subtitle, -96, -35)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status = _label(19, Color(0.72, 0.77, 0.74))
	status.position = Vector2(40, 34)
	skip_hint = _label(15, Color(0.50, 0.55, 0.54))
	skip_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	skip_hint.offset_left = -240
	skip_hint.offset_right = -32
	skip_hint.offset_top = 32
	skip_hint.offset_bottom = 60
	skip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	skip_hint.text = "Esc — пропустить"

func _bottom(label: Label, top: float, bottom: float) -> void:
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_left = 70
	label.offset_right = -70
	label.offset_top = top
	label.offset_bottom = bottom
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _label(size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", preload("res://assetss/ui/fonts/CascadiaMono.ttf"))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.01, 0.02, 0.02, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 2)
	add_child(label)
	return label

func update_time(time: float, departure: float, duration: float, total: float, message_start: float) -> void:
	var message_end := message_start + duration
	var local := time - departure
	speaker.visible = time >= message_start and time <= message_end + 1.7
	subtitle.visible = speaker.visible
	var recorded_time := maxf(0, time - message_start) * reference_duration / duration
	var line_index := 0
	for i in line_starts.size():
		if recorded_time >= line_starts[i]: line_index = i
	subtitle.text = lines[line_index]
	var opacity := smoothstep(message_start, message_start + 0.2, time) * (1.0 - smoothstep(message_end + 1.0, message_end + 1.7, time))
	speaker.modulate.a = opacity
	subtitle.modulate.a = opacity
	status.text = ""
	if time < 3.7: status.text = "АРИАДНА\nЗемля · предстартовая подготовка"
	elif local >= 12 and local < 17: status.text = "Системы проверены"
	elif local >= 17 and local < 20: status.text = "Отключение наземного обслуживания"
	elif local >= 20 and local < 23: status.text = "СТАРТ ЧЕРЕЗ %02d" % maxi(1, int(ceil(23.0 - local)))
	elif local >= 64.0 and time < total - 2.5: status.text = "СБОЙ БОРТОВОГО ПИТАНИЯ"
	elif time >= total - 1.4: status.text = "Некоторое время спустя"
	fade.color.a = maxf(1.0 - smoothstep(0.0, 2.4, time), smoothstep(total - 3.0, total - 1.5, time))
	skip_hint.visible = time < total - 3.0

func prepare_skip() -> void:
	speaker.hide()
	subtitle.hide()
	skip_hint.hide()
	status.text = ""
