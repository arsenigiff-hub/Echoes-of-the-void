extends Node
## Kerr transfer maps. Scene geometry remains in front of the sky naturally.
const BANK_PATH := "res://data/kerr_luts.json"
const SHADER := preload("res://shaders/kerr_black_hole.gdshader")
var ship: Node3D
var player: Node3D
var active := false
var material: ShaderMaterial
var observer_r := 25.0
var observer_theta_degrees := 80.0
var last_bracket := {}
var _environment: Environment
var _sky: Sky
var _saved_sky: Sky
var _saved_background := Environment.BG_SKY
var _star_rotation := Vector3.ZERO
var _banks := {}
var _radii: Array[float] = []
var _angles: Array[float] = []
var _textures := {}
var _bound_ids: Array[String] = []
var _center := Vector3(0,1.6,-297.65)
var _mass_world := 12.0
var _clock := 0.0
var _spin_axis := Vector3(0,sin(deg_to_rad(80)),cos(deg_to_rad(80)))

func configure(hub: Node3D, operator: Node3D) -> void:
	ship = hub
	player = operator
	_environment = ship.get("_environment")

func _ready() -> void:
	_load_manifest()

func _key(r: float, theta: float) -> String:
	return "%.3f|%.3f" % [r,theta]

func _load_manifest() -> void:
	if not FileAccess.file_exists(BANK_PATH):
		push_error("Kerr lookup manifest is missing")
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(BANK_PATH))
	if not data is Dictionary: return
	for bank: Dictionary in data.get("banks",[]):
		var r := float(bank.observer_r)
		var theta := float(bank.observer_theta_degrees)
		_banks[_key(r,theta)] = bank
		if not _radii.has(r): _radii.append(r)
		if not _angles.has(theta): _angles.append(theta)
	_radii.sort()
	_angles.sort()

func _prepare() -> void:
	if material != null: return
	material = ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("stars",load("res://assetss/space/starfield_pano.png"))
	_sky = Sky.new()
	_sky.radiance_size = Sky.RADIANCE_SIZE_256
	_sky.process_mode = Sky.PROCESS_MODE_REALTIME
	_sky.sky_material = material

func set_active(value: bool) -> void:
	if value == active: return
	if not is_instance_valid(_environment): return
	if value:
		if _banks.is_empty(): return
		_prepare()
		_saved_sky = _environment.sky
		_saved_background = _environment.background_mode
		_star_rotation = _environment.sky_rotation
		_environment.sky_rotation = Vector3.ZERO
		_environment.background_mode = Environment.BG_SKY
		_environment.sky = _sky
		active = true
		_update_view()
	else:
		_absorb_sky_rotation()
		_environment.sky = _saved_sky
		_environment.sky_rotation = _star_rotation
		_environment.background_mode = _saved_background
		_saved_sky = null
		active = false

func sync(center: Vector3, mass_world: float, clock_seconds: float) -> void:
	_center = center
	_mass_world = maxf(mass_world,.001)
	_clock = maxf(clock_seconds,0)
	if active:
		_absorb_sky_rotation()
		_update_view()

func _process(_delta: float) -> void:
	if active:
		_absorb_sky_rotation()
		_update_view()

func _absorb_sky_rotation() -> void:
	# The original shuttle drifts its panorama each frame. Keep that drift in
	# the star sampler while the physical black-hole direction stays in world space.
	if is_instance_valid(_environment):
		_star_rotation += _environment.sky_rotation
		_environment.sky_rotation = Vector3.ZERO

func _bracket(values: Array[float], value: float) -> Vector3:
	if value <= values[0]: return Vector3(values[0],values[0],0)
	for i in values.size()-1:
		if value < values[i+1]:
			return Vector3(values[i],values[i+1],inverse_lerp(values[i],values[i+1],value))
	return Vector3(values[-1],values[-1],0)

func _metric(r: float, theta: float) -> Vector4:
	var a := .9
	var sigma := r*r+a*a*cos(theta)*cos(theta)
	var delta := r*r-2*r+a*a
	var big_a := pow(r*r+a*a,2)-a*a*delta*sin(theta)*sin(theta)
	return Vector4(sqrt(sigma*delta/big_a),2*a*r/big_a,sqrt(big_a/sigma)*sin(theta),sqrt(sigma))

func _bank_texture(bank: Dictionary) -> Dictionary:
	var id := str(bank.id)
	if _textures.has(id): return _textures[id]
	var escaped := load(str(bank.escape)) as Image
	var disk := load(str(bank.disk)) as Image
	if escaped == null or disk == null:
		push_error("Kerr lookup images missing: "+id)
		return {}
	var pair := {"escape":ImageTexture.create_from_image(escaped),"disk":ImageTexture.create_from_image(disk)}
	_textures[id] = pair
	return pair

func _update_view() -> void:
	if material == null or not is_instance_valid(player) or _radii.is_empty(): return
	var camera := player.get("camera") as Camera3D
	if camera == null: return
	var offset := (camera.global_position-_center)/_mass_world
	observer_r = maxf(offset.length(),2.0)
	var radial := offset.normalized()
	var theta := acos(clampf(radial.dot(_spin_axis),-.999999,.999999))
	observer_theta_degrees = rad_to_deg(theta)
	var polar := (cos(theta)*radial-_spin_axis).normalized()
	var azimuth := radial.cross(polar).normalized()
	var rb := _bracket(_radii,observer_r)
	var tb := _bracket(_angles,observer_theta_degrees)
	last_bracket = {"r0":rb.x,"r1":rb.y,"t0":tb.x,"t1":tb.y,"wr":rb.z,"wt":tb.z}
	var descriptors := [Vector2(rb.x,tb.x),Vector2(rb.x,tb.y),Vector2(rb.y,tb.x),Vector2(rb.y,tb.y)]
	var names := ["00","01","10","11"]
	for i in 4:
		var bank: Dictionary = _banks.get(_key(descriptors[i].x,descriptors[i].y),{})
		if bank.is_empty(): continue
		var id := str(bank.id)
		if _bound_ids.size() <= i: _bound_ids.append("")
		if _bound_ids[i] != id:
			var pair := _bank_texture(bank)
			if pair.is_empty(): continue
			material.set_shader_parameter("escape_"+names[i],pair.escape)
			material.set_shader_parameter("disk_"+names[i],pair.disk)
			material.set_shader_parameter("ref_metric_"+names[i],_metric(descriptors[i].x,deg_to_rad(descriptors[i].y)))
			material.set_shader_parameter("ref_theta_"+names[i],deg_to_rad(descriptors[i].y))
			_bound_ids[i] = id
	material.set_shader_parameter("weights",Vector4((1-rb.z)*(1-tb.z),(1-rb.z)*tb.z,rb.z*(1-tb.z),rb.z*tb.z))
	material.set_shader_parameter("observer_metric",_metric(observer_r,theta))
	material.set_shader_parameter("observer_theta",theta)
	material.set_shader_parameter("observer_radius",observer_r)
	material.set_shader_parameter("observer_r_world",radial)
	material.set_shader_parameter("observer_theta_world",polar)
	material.set_shader_parameter("observer_phi_world",azimuth)
	var equatorial_x := (Vector3.BACK-_spin_axis*cos(deg_to_rad(80))).normalized()
	var equatorial_y := _spin_axis.cross(equatorial_x).normalized()
	material.set_shader_parameter("observer_azimuth",atan2(radial.dot(equatorial_y),radial.dot(equatorial_x)))
	material.set_shader_parameter("star_rotation",Basis.from_euler(_star_rotation).inverse())
	material.set_shader_parameter("flow_time",_clock)

func get_state() -> Dictionary:
	if active: _absorb_sky_rotation()
	return {"version":1,"star_rotation":[_star_rotation.x,_star_rotation.y,_star_rotation.z]}

func restore_state(state: Dictionary) -> void:
	var rotation: Array = state.get("star_rotation",[])
	if rotation.size() == 3: _star_rotation = Vector3(float(rotation[0]),float(rotation[1]),float(rotation[2]))
	if active: _update_view()

func _exit_tree() -> void:
	set_active(false)
	_textures.clear()
	material = null
	_sky = null
