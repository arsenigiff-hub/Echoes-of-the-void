extends Node3D
## Late views use the original window, gas giant and authored exterior geometry.
## The only final overlay is a noninteractive black cinematic/title card.
signal finished

@export var finale_seconds := 105.0
@export var title_seconds := 5.0
@export var credit_seconds := 5.0
@export var advance_while_unfocused := false
const BH_ASSET := "res://assetss/full_story/celestial/canary_blackhole.glb"
const DOCK := "res://assetss/blender/eva_shuttle_dock/eva_shuttle_dock.glb"
const PHASES := ["foreign_route", "last_contact", "horizon", "finale"]
var flow: Node
var ship: Node3D
var player: Node3D
var phase := ""
var progress := 0.0
var elapsed := 0.0
var space_age := 0.0
var active := false
var complete := false
var _emitted := false
var _view: Node3D
var _planet: Node3D
var _ring: Node3D
var _sun: Node3D
var _black_hole: Node3D
var _wreck: Node3D
var _source_planet: Node3D
var _source_ring: Node3D
var _source_visibility := {}
var _screen: CanvasLayer
var _fade: ColorRect
var _title: Label
var _light_levels := {}
var _emission_levels := {}
var _bus_levels := {}
var _sky_energy := -1.0
var _ambient_energy := -1.0
var _powered_before := true
var _shutdown := false
var _owns_control_lock := false

const DISK_SHADER := """shader_type spatial;
render_mode unshaded,cull_disabled,depth_prepass_alpha,fog_disabled;
uniform float brightness=1.0;
void fragment(){
 float r=UV.x;float a=UV.y*6.2831853;
 float braid=a*5.0+r*22.0+sin(a*9.0-r*19.0)*.62-TIME*.10;
 float fil=smoothstep(.22,.88,.5+.5*sin(braid));
 float edge=smoothstep(.0,.10,r)*(1.0-smoothstep(.78,1.0,r));
 vec3 c=mix(vec3(.18,.032,.008),vec3(.85,.38,.085),1.0-r);
 c=mix(c,vec3(.95,.74,.40),fil*(1.0-r)*.48);
 c=floor(c*31.0)/31.0;ALBEDO=c*brightness;EMISSION=c*brightness*.7;
 ALPHA=edge*(.42+.45*fil);
}"""
const BODY_SHADER := """shader_type spatial;
render_mode unshaded,fog_disabled;
uniform sampler2D skin:source_color,filter_nearest;
uniform vec3 source_direction=vec3(0.0,0.0,-1.0);
uniform vec3 tint=vec3(.62,.54,.42);
varying vec3 world_normal;
void vertex(){world_normal=normalize(MODEL_NORMAL_MATRIX*NORMAL);}
void fragment(){float day=max(dot(normalize(world_normal),normalize(source_direction)),0.0);
 vec3 tex=texture(skin,UV).rgb*tint;
 ALBEDO=floor(tex*(.018+day*.68)*31.0)/31.0;
}"""

func configure(story: Node, hub: Node3D, operator: Node3D) -> void:
	flow = story
	ship = hub
	player = operator

func _ready() -> void:
	_view = Node3D.new()
	_view.name = "LateCelestialViews"
	add_child(_view)
	_source_planet = ship.get_node_or_null("WindowPlanet")
	_source_ring = ship.get_node_or_null("WindowPlanetRing")
	if _source_planet:
		_planet = _source_planet.duplicate() as Node3D
		_planet.name = "LatePlanet"
		_view.add_child(_planet)
		for obj in _planet.find_children("*", "MeshInstance3D", true, false):
			var material := ShaderMaterial.new()
			var shader := Shader.new()
			shader.code = BODY_SHADER
			material.shader = shader
			material.set_shader_parameter("skin", load("res://assetss/space/planet_gas.png"))
			(obj as MeshInstance3D).material_override = material
	if _source_ring:
		_ring = _source_ring.duplicate() as Node3D
		_view.add_child(_ring)
	_build_star()
	_build_hole()
	_build_wreck()
	_build_titles()
	_view.hide()
	_screen.hide()

func _load_model(path: String) -> Node3D:
	if ResourceLoader.exists(path):
		var packed := load(path) as PackedScene
		if packed: return packed.instantiate() as Node3D
	# QA can read the original GLB before an editor import. Production imports
	# this same asset normally; the GLB and CC BY attribution stay together.
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) == OK:
		return document.generate_scene(state) as Node3D
	return null

func _annulus(inner: float, outer: float, segments := 96, radial := 5, start := 0.0, sweep := TAU) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring_index in radial:
		for slice in segments:
			var uv := [Vector2(float(ring_index)/radial, float(slice)/segments), Vector2(float(ring_index+1)/radial, float(slice)/segments), Vector2(float(ring_index+1)/radial, float(slice+1)/segments), Vector2(float(ring_index)/radial, float(slice+1)/segments)]
			for index in [0,1,2,0,2,3]:
				var point: Vector2 = uv[index]
				var r: float = lerpf(inner, outer, point.x)
				var a: float = start + sweep * point.y
				surface.set_uv(uv[index])
				surface.set_normal(Vector3.BACK)
				surface.add_vertex(Vector3(cos(a)*r,sin(a)*r,0))
	return surface.commit()

func _emissive(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.disable_fog = true
	return material

func _disk(name_hint: String, mesh: Mesh, brightness: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = name_hint
	node.mesh = mesh
	var shader := Shader.new()
	shader.code = DISK_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("brightness", brightness)
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

func _build_star() -> void:
	_sun = Node3D.new()
	_sun.name = "DistantOccultedStar"
	_view.add_child(_sun)
	var photosphere := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 70
	sphere.height = 140
	sphere.radial_segments = 48
	sphere.rings = 24
	photosphere.mesh = sphere
	photosphere.material_override = _emissive(Color(.62,.50,.29))
	_sun.add_child(photosphere)
	_sun.add_child(_disk("StellarLimb", _annulus(69,84), .42))
	_sun.position = Vector3(0,1.8,-700)

func _build_hole() -> void:
	_black_hole = Node3D.new()
	_black_hole.name = "SagittariusA"
	_view.add_child(_black_hole)
	var imported := _load_model(BH_ASSET)
	if imported:
		imported.name = "CanaryGamesVortex"
		_black_hole.add_child(imported)
		imported.scale = Vector3.ONE * .025
		var vortex := imported.find_child("Vortex_1",true,false)
		for mesh in imported.find_children("*","MeshInstance3D",true,false):
			var body := mesh as MeshInstance3D
			body.visible = vortex != null and vortex.is_ancestor_of(body)
			if body.visible:
				body.material_override = _emissive(Color(.001,.001,.001))
		var animation := imported.find_child("AnimationPlayer",true,false) as AnimationPlayer
		if animation: animation.stop()
	else:
		push_error("FinalSpace: licensed Canary Games GLB is missing")
	var disk := _disk("AccretionFlow",_annulus(37,76,144,12),.78)
	disk.rotation_degrees.x = 64
	_black_hole.add_child(disk)
	var upper := _disk("LensedFarSide",_annulus(33.8,49,96,7,0,PI),.64)
	upper.position.z = .6
	_black_hole.add_child(upper)
	var lower := _disk("LensedLowerEcho",_annulus(33.8,41,64,5,PI,PI),.23)
	lower.position.z = .8
	_black_hole.add_child(lower)
	var rim := _disk("PhotonOrbit",_annulus(33.0,35.6),.54)
	rim.position.z = 1.0
	_black_hole.add_child(rim)
	_black_hole.hide()

func _build_wreck() -> void:
	_wreck = _load_model(DOCK)
	if not _wreck: return
	_wreck.name = "PreviousExpeditionHull"
	_view.add_child(_wreck)
	for geometry in _wreck.find_children("*","MeshInstance3D",true,false):
		var mesh := geometry as MeshInstance3D
		# The source hatch contains collapsed triangles; use the intact hull only.
		mesh.visible = mesh.name == "AriadnaTripoHull"
		if not mesh.visible: continue
		for index in mesh.mesh.get_surface_count():
			var original := mesh.get_active_material(index) as BaseMaterial3D
			if not original: continue
			var material := ShaderMaterial.new()
			var shader := Shader.new()
			shader.code = BODY_SHADER
			material.shader = shader
			material.set_shader_parameter("skin",original.albedo_texture)
			material.set_shader_parameter("tint",Vector3(.32,.33,.31))
			material.set_shader_parameter("source_direction",Vector3(.2,.3,-1))
			mesh.set_surface_override_material(index,material)
	_wreck.position = Vector3(-42,6,-205)
	_wreck.rotation_degrees = Vector3(28,66,-31)
	_wreck.scale = Vector3.ONE * 1.35

func _build_titles() -> void:
	_screen = CanvasLayer.new()
	_screen.name = "FinalCinematic"
	_screen.layer = 120
	add_child(_screen)
	_fade = ColorRect.new()
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(0,0,0,0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(_fade)
	_title = Label.new()
	_title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.text = "СИГНАЛ ПОТЕРЯН\nECHOES OF THE VOID"
	_title.add_theme_font_override("font",load("res://assetss/ui/fonts/CascadiaMono.ttf"))
	_title.add_theme_font_size_override("font_size",34)
	_title.add_theme_color_override("font_color",Color(.54,.56,.52))
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(_title)
	_title.hide()

func set_phase(next_phase: String, amount := 0.0) -> void:
	if next_phase not in PHASES:
		_deactivate()
		return
	phase = next_phase
	progress = clampf(amount,0,1)
	_view.show()
	for source in [_source_planet,_source_ring]:
		if source:
			if not _source_visibility.has(source): _source_visibility[source] = source.visible
			source.hide()
	_apply_view()

func _apply_view() -> void:
	if not _view or phase.is_empty(): return
	if phase == "foreign_route":
		var crossing := clampf(progress + fmod(space_age / 150.0,.75),0,1)
		if _planet:
			_planet.visible = true
			_planet.position = Vector3(lerpf(42,-30,crossing),1.8,-350)
			_planet.scale = Vector3.ONE * .9
		if _ring:
			_ring.show()
			_ring.position = _planet.position
			_ring.scale = Vector3.ONE * .9
			_ring.rotation_degrees = Vector3(71,12,-18)
		_sun.show()
		_black_hole.hide()
		if _wreck: _wreck.show()
	else:
		_sun.hide()
		if _planet:
			_planet.visible = phase == "last_contact"
			_planet.position = Vector3(-72,5,-400)
			_planet.scale = Vector3.ONE * .42
		if _ring: _ring.hide()
		if _wreck: _wreck.visible = phase == "last_contact"
		_black_hole.visible = phase in ["horizon","finale"]
		var growth: float = progress * .65 if phase == "horizon" else lerpf(.65,1.0,clampf(elapsed / maxf(finale_seconds,.01),0,1))
		_black_hole.position = Vector3(lerpf(8,0,growth),lerpf(3,1.6,growth),lerpf(-980,-300,growth))
		_black_hole.scale = Vector3.ONE * lerpf(.55,2.1,growth)
	if _planet: _planet.rotation.y = space_age * .006
	if _wreck: _wreck.rotation.z = -.54 + sin(space_age*.004)*.04

func begin_finale() -> void:
	if complete: return
	if not active:
		_capture_shutdown_state()
		active = true
		elapsed = 0
		_emitted = false
	set_phase("finale",0)

func _capture_shutdown_state() -> void:
	if not _light_levels.is_empty(): return
	_powered_before = bool(ship.get("powered"))
	for child in ship.find_children("*","Light3D",true,false):
		var light := child as Light3D
		if player.is_ancestor_of(light): continue
		_light_levels[light] = [light.light_energy,light.visible]
	var glows: Dictionary = ship.get("_board_glows")
	for material in glows:
		if material is BaseMaterial3D:
			_emission_levels[material] = [material.emission_energy_multiplier,material.albedo_color]
	var environment: Environment = ship.get("_environment")
	if environment: _ambient_energy = environment.ambient_light_energy
	for bus in ["ShipAmbience","ShipFoley","ShipMusic","ShipRadio","ShipVoice","ShipSuit"]:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0: _bus_levels[bus] = AudioServer.get_bus_volume_db(index)

func _process(delta: float) -> void:
	if phase.is_empty(): return
	if not advance_while_unfocused and is_instance_valid(flow) and flow.get("application_focused") == false: return
	space_age += delta
	_apply_view()
	if not active: return
	elapsed += delta
	var duration := maxf(finale_seconds,.01)
	var quiet_start := duration * (90.0/105.0)
	var shutdown_amount := clampf((elapsed-quiet_start)/maxf(duration-quiet_start,.01),0,1)
	_apply_shutdown(shutdown_amount)
	if elapsed >= duration:
		_screen.show()
		_fade.color.a = 1.0
		_title.show()
		if not _owns_control_lock:
			_owns_control_lock = true
			if is_instance_valid(flow):
				flow.set("cinematic",true)
				if flow.has_method("exit_focus"): flow.call("exit_focus",true)
			player.set("is_interacting",true)
			player.set("velocity",Vector3.ZERO)
	if elapsed >= duration + maxf(title_seconds,.01):
		_title.text = "Black hole asset: Canary Games\n#24 Dizzying space travel – Inktober2019 · CC BY"
		_title.add_theme_font_size_override("font_size",18)
		_title.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_title.offset_bottom = -70
	if elapsed >= duration + maxf(title_seconds,.01) + maxf(credit_seconds,.01):
		active = false
		complete = true
		_emit_finished()

func _apply_shutdown(amount: float) -> void:
	if amount <= 0: return
	_shutdown = true
	var remaining := pow(1.0-amount,2)
	for light in _light_levels:
		if is_instance_valid(light): light.light_energy = float(_light_levels[light][0]) * remaining
	for material in _emission_levels:
		material.emission_energy_multiplier = float(_emission_levels[material][0]) * remaining
		var authored: Color = _emission_levels[material][1]
		material.albedo_color = Color(authored.r*remaining,authored.g*remaining,authored.b*remaining,authored.a)
	var environment: Environment = ship.get("_environment")
	if environment and _ambient_energy >= 0: environment.ambient_light_energy = _ambient_energy * remaining
	for bus in _bus_levels:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0: AudioServer.set_bus_volume_db(index,float(_bus_levels[bus])+linear_to_db(maxf(remaining,.0001)))
	if amount > .6:
		_screen.show()
		_fade.color.a = smoothstep(.60,1.0,amount)
	if amount >= .999 and bool(ship.get("powered")): ship.call("set_powered",false)

func _emit_finished() -> void:
	if _emitted: return
	_emitted = true
	finished.emit()

func get_state() -> Dictionary:
	return {"version":1,"phase":phase,"progress":progress,"elapsed":elapsed,"space_age":space_age,"active":active,"complete":complete}

func restore_state(state: Dictionary) -> void:
	if state.is_empty() or str(state.get("phase","")) not in PHASES:
		_deactivate()
		return
	space_age = maxf(0,float(state.get("space_age",0)))
	elapsed = maxf(0,float(state.get("elapsed",0)))
	complete = bool(state.get("complete",false))
	_emitted = false
	active = bool(state.get("active",false))
	set_phase(str(state.get("phase")),float(state.get("progress",0)))
	if active: _capture_shutdown_state()
	if complete: _emit_finished.call_deferred()

func _restore_shutdown() -> void:
	for light in _light_levels:
		if is_instance_valid(light):
			light.light_energy = _light_levels[light][0]
	for material in _emission_levels:
		material.emission_energy_multiplier = _emission_levels[material][0]
		material.albedo_color = _emission_levels[material][1]
	for bus in _bus_levels:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0: AudioServer.set_bus_volume_db(index,_bus_levels[bus])
	var environment: Environment = ship.get("_environment") if is_instance_valid(ship) else null
	if environment and _ambient_energy >= 0: environment.ambient_light_energy = _ambient_energy
	_light_levels.clear()
	_emission_levels.clear()
	_bus_levels.clear()
	_shutdown = false

func _deactivate() -> void:
	_restore_shutdown()
	if _owns_control_lock:
		if is_instance_valid(flow): flow.set("cinematic",false)
		if is_instance_valid(player): player.set("is_interacting",false)
		_owns_control_lock = false
	phase = ""
	progress = 0
	active = false
	complete = false
	elapsed = 0
	_emitted = false
	if _view: _view.hide()
	if _screen:
		_screen.hide()
		_fade.color.a = 0
		_title.hide()
		_title.text = "СИГНАЛ ПОТЕРЯН\nECHOES OF THE VOID"
		_title.add_theme_font_size_override("font_size",34)
		_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_title.offset_bottom = 0
	for source in _source_visibility:
		if is_instance_valid(source): source.visible = _source_visibility[source]
	_source_visibility.clear()

func _exit_tree() -> void:
	_restore_shutdown()
