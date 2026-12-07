extends SceneTree
## Kerr sky, observer, save/restore and native ending regression.
const OUT := "res://.codex_qa/kerr_black_hole_20261207/game_qa/"
var failures: Array[String] = []
var report := {}
var ship: Node3D
var flow: Node
var player: Player
var camera: Camera3D
var space: Node3D
var kerr: Node
var environment: Environment
var original_sky: Sky
var original_rotation := Vector3.ZERO
var original_background := 0
var ended := 0
var late_ended := 0
var bank_radii: Array[float] = []
var bank_angles: Array[float] = []
var face_size := 256

func _initialize() -> void: run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok and not failures.has(message):
		failures.append(message)
		push_error(message)
func settle(count := 4) -> void:
	for i in count:
		if is_instance_valid(flow): flow.set("application_focused",true)
		await process_frame
func until(predicate: Callable, seconds: float, description: String) -> bool:
	var timer := create_timer(seconds)
	while timer.time_left>0 and not bool(predicate.call()): await settle(1)
	var ok := bool(predicate.call())
	check(ok,"timeout: "+description)
	return ok
func finite(value: Variant) -> bool:
	match typeof(value):
		TYPE_FLOAT: return is_finite(value)
		TYPE_VECTOR2: return is_finite(value.x) and is_finite(value.y)
		TYPE_VECTOR3: return value.is_finite()
		TYPE_VECTOR4: return is_finite(value.x) and is_finite(value.y) and is_finite(value.z) and is_finite(value.w)
		TYPE_BASIS: return value.is_finite()
		TYPE_TRANSFORM3D: return value.is_finite()
		TYPE_COLOR: return is_finite(value.r) and is_finite(value.g) and is_finite(value.b) and is_finite(value.a)
		TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			for item in value:
				if not finite(item): return false
	return true
func audit_material(label: String) -> void:
	var material := kerr.get("material") as ShaderMaterial
	check(material != null and material.shader != null,label+": Kerr sky material missing")
	if material == null or material.shader == null: return
	for uniform: Dictionary in material.shader.get_shader_uniform_list():
		var value: Variant = material.get_shader_parameter(uniform.name)
		check(finite(value),label+": nonfinite uniform "+str(uniform.name))
		if value is Texture2D: check(value.get_width()>0 and value.get_height()>0,label+": empty texture "+str(uniform.name))
		if value is Texture2D and (str(uniform.name).begins_with("escape_") or str(uniform.name).begins_with("disk_")):
			check(value.get_width()==face_size*3 and value.get_height()==face_size*2,label+": incorrect cube-atlas texture size "+str(uniform.name))
	var r := float(kerr.get("observer_r"))
	var theta := float(kerr.get("observer_theta_degrees"))
	check(is_finite(r) and r>0,label+": invalid observer radius")
	check(is_finite(theta) and theta>=0 and theta<=180,label+": invalid observer angle")
	var bracket: Dictionary = kerr.get("last_bracket")
	for key in ["r0","r1","t0","t1","wr","wt"]:
		check(bracket.has(key) and finite(bracket.get(key)),label+": invalid LUT bracket "+key)
	if bracket.has_all(["r0","r1","t0","t1","wr","wt"]):
		check(float(bracket.r0)<=float(bracket.r1) and float(bracket.t0)<=float(bracket.t1),label+": reversed LUT bracket")
		check(float(bracket.wr)>=0 and float(bracket.wr)<=1 and float(bracket.wt)>=0 and float(bracket.wt)<=1,label+": LUT weights out of bounds")
		check(bank_radii.has(float(bracket.r0)) and bank_radii.has(float(bracket.r1)) and bank_angles.has(float(bracket.t0)) and bank_angles.has(float(bracket.t1)),label+": bracket selects a missing bank coordinate")
		var weights: Vector4 = material.get_shader_parameter("weights")
		var wr := float(bracket.wr)
		var wt := float(bracket.wt)
		check(weights.is_equal_approx(Vector4((1-wr)*(1-wt),(1-wr)*wt,wr*(1-wt),wr*wt)),label+": shader weights differ from selected bracket")
	check(is_equal_approx(float(material.get_shader_parameter("observer_radius")),r),label+": shader radius differs from physical observer")
	check(absf(rad_to_deg(float(material.get_shader_parameter("observer_theta")))-theta)<0.0001,label+": shader observer angle mismatch")
	report[label] = {"observer_r":r,"theta":theta,"bracket":bracket.duplicate(true)}
func basis_uniforms() -> Dictionary:
	var result := {}
	var material := kerr.get("material") as ShaderMaterial
	for name in ["observer_r_world","observer_theta_world","observer_phi_world","star_rotation","flow_time"]:
		var value: Variant = material.get_shader_parameter(name)
		if value != null: result[name] = value
	return result
func audit_basis(label: String) -> void:
	var material := kerr.get("material") as ShaderMaterial
	var axes: Array[Vector3] = []
	for name in ["observer_r_world","observer_theta_world","observer_phi_world"]:
		var value: Variant = material.get_shader_parameter(name)
		if value is Vector3: axes.append(value)
	check(axes.size()==3,label+": declared observer basis uniforms missing")
	if axes.size()!=3: return
	for axis in axes: check(absf(axis.length()-1.0)<0.0001,label+": observer basis is not normalized")
	check(absf(axes[0].dot(axes[1]))<0.0001 and absf(axes[1].dot(axes[2]))<0.0001 and absf(axes[2].dot(axes[0]))<0.0001,label+": observer basis is not orthogonal")
	check(axes[0].cross(axes[1]).dot(axes[2])>0.999,label+": observer basis handedness changed")
	var radial: Vector3 = (camera.global_position-space.get("_black_hole").global_position).normalized()
	check(axes[0].is_equal_approx(radial),label+": observer radial basis does not match actual camera/anchor positions")
	var state: Dictionary = kerr.call("get_state")
	var rotation: Array = state.get("star_rotation",[])
	check(rotation.size()==3,label+": star rotation missing from saved Kerr state")
	if rotation.size()==3:
		var expected := Basis.from_euler(Vector3(float(rotation[0]),float(rotation[1]),float(rotation[2]))).inverse()
		var actual: Basis = material.get_shader_parameter("star_rotation")
		check(actual.is_equal_approx(expected),label+": original panorama rotation is not compensated by inverse Basis")
func restored_sky(label: String, rotation: Vector3) -> void:
	check(environment.sky==original_sky,label+": original Sky resource was not restored")
	check(environment.sky_rotation.is_equal_approx(rotation),label+": original sky rotation was not restored")
	check(environment.background_mode==original_background,label+": original background mode was not restored")
	if is_instance_valid(kerr): check(not bool(kerr.get("active")),label+": Kerr remains active")
func capture(label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	frame.save_png(OUT+label+".png")
	# A capture must contain finite image samples and a nonempty rendered scene.
	var total := 0.0
	for y in range(0,frame.get_height(),16):
		for x in range(0,frame.get_width(),16):
			var pixel := frame.get_pixel(x,y)
			check(finite(pixel),label+": nonfinite output pixel")
			total += pixel.r+pixel.g+pixel.b
	check(total>0.01,label+": unexpectedly empty/fully black frame")
func sky_capture_probe() -> void:
	if DisplayServer.get_name()=="headless": return
	# A tiny test-only world reuses the actual Environment/sky material. It
	# removes cockpit occlusion/postFX from the captured-vs-escaped ray check;
	# it neither supplies nor modifies renderer/shader code.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(128,128)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	viewport.add_child(world_environment)
	var probe := Camera3D.new()
	probe.fov = 20
	probe.far = 20000
	viewport.add_child(probe)
	probe.global_position = camera.global_position
	var center: Vector3 = space.get("_black_hole").global_position
	probe.look_at(center)
	probe.make_current()
	await settle(3)
	await RenderingServer.frame_post_draw
	var inward := viewport.get_texture().get_image()
	var captured_energy := 0.0
	for y in range(62,66):
		for x in range(62,66):
			var color := inward.get_pixel(x,y)
			check(finite(color),"capture probe has nonfinite pixels")
			captured_energy += color.r+color.g+color.b
	captured_energy /= 16.0
	check(captured_energy<0.03,"opaque escape leaks through the central captured ray")
	probe.fov = 90
	probe.look_at(camera.global_position+(camera.global_position-center).normalized())
	await settle(3)
	await RenderingServer.frame_post_draw
	var outward := viewport.get_texture().get_image()
	var escape_energy := 0.0
	for y in range(0,128,2):
		for x in range(0,128,2):
			var color := outward.get_pixel(x,y)
			check(finite(color),"escape probe has nonfinite pixels")
			escape_energy += color.r+color.g+color.b
	escape_energy /= 4096.0
	check(escape_energy>0.00001,"escaped hemisphere loses the original star background")
	report["capture_probe"] = {"captured_center_rgb_sum":captured_energy,"escaped_hemisphere_mean_rgb_sum":escape_energy}
	viewport.queue_free()
	await settle(1)
func outcome() -> void:
	report["failures"] = failures
	report["pass"] = failures.is_empty()
	report["finished_count"] = ended
	report["late_finished_count"] = late_ended
	report["menu"] = current_scene.scene_file_path if is_instance_valid(current_scene) else ""
	report["mode"] = "headless" if DisplayServer.get_name()=="headless" else "gui"
	var file := FileAccess.open(OUT+"qa_report.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	var mode_file := FileAccess.open(OUT+"qa_report_"+str(report["mode"])+".json",FileAccess.WRITE)
	mode_file.store_string(JSON.stringify(report,"\t"))
	print("KERR_SKY_QA ",JSON.stringify({"pass":failures.is_empty(),"failures":failures,"finished_count":ended,"late_finished_count":late_ended}))
	quit(0 if failures.is_empty() else 1)
func run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/kerr_luts.json"))
	face_size = int(manifest.get("face_size",256))
	var coordinates := {}
	for bank: Dictionary in manifest.get("banks",[]):
		var radius := float(bank.observer_r)
		var theta := float(bank.observer_theta_degrees)
		if not bank_radii.has(radius): bank_radii.append(radius)
		if not bank_angles.has(theta): bank_angles.append(theta)
		var coordinate := str(radius)+"|"+str(theta)
		check(not coordinates.has(coordinate),"duplicate bank coordinate "+coordinate)
		coordinates[coordinate]=true
		check(ResourceLoader.exists(str(bank.escape)) and ResourceLoader.exists(str(bank.disk)),"missing native Image resource for "+str(bank.id))
	check(coordinates.size()==35 and coordinates.size()==bank_radii.size()*bank_angles.size(),"Kerr bank is not the complete35cell grid")
	var db := root.get_node_or_null("ProfileDB")
	if db:
		db.set("active_profile_id",0)
		db.set("resume_requested",false)
	ship = load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene = ship
	flow = ship.get_node("StoryProgression")
	player = ship.get_node("Player")
	camera = player.camera
	await settle(6)
	# Freeze the fixture's ambient sky drift and final timeline. Explicit calls
	# below test sky drift/clock independently and deterministically.
	ship.set_process(false)
	player.is_interacting = true
	player.camera_position_managed = true
	player.velocity = Vector3.ZERO
	camera.global_transform = Transform3D(Basis.IDENTITY,Vector3(0,1.5,2.35))
	ship.call("set_powered",true)
	var hud := ship.get_node_or_null("Hud")
	if hud: hud.hide()
	space = ship.get_node("FinalSpace")
	space.set_process(false)
	kerr = space.get("_kerr")
	check(kerr != null,"canonical FinalSpace._kerr missing")
	if kerr == null:
		outcome()
		return
	environment = ship.get("_environment")
	original_sky = environment.sky
	original_rotation = environment.sky_rotation
	original_background = environment.background_mode
	var native_planet: Node3D = ship.get_node("WindowPlanet")
	var native_ring: Node3D = ship.get_node("WindowPlanetRing")
	var planet_transform := native_planet.transform
	var ring_transform := native_ring.transform
	var planet_visible := native_planet.visible
	var ring_visible := native_ring.visible
	check(space.get("_view").find_children("*","Light3D",true,false).is_empty(),"late space adds broad lighting")
	space.call("set_phase","foreign_route",0.59)
	restored_sky("foreign_route",original_rotation)
	space.call("set_phase","horizon",0.08)
	await settle(3)
	check(bool(kerr.get("active")) and environment.sky!=original_sky,"horizon does not activate Kerr sky")
	check(space.get("_black_hole").find_children("*","MeshInstance3D",true,false).is_empty(),"old black-hole mesh remains under anchor")
	audit_material("early_horizon")
	audit_basis("early_horizon")
	await capture("early_horizon")
	await sky_capture_probe()
	space.call("set_phase","last_contact",0.0)
	restored_sky("last_contact",original_rotation)
	space.call("set_phase","horizon",1.0)
	var boundary: Transform3D = space.get("_black_hole").global_transform
	var r_boundary := float(kerr.get("observer_r"))
	space.call("begin_finale")
	check(space.get("_black_hole").global_transform.is_equal_approx(boundary),"horizon1 to finale0 jumps in physical anchor transform")
	check(absf(float(kerr.get("observer_r"))-r_boundary)<0.0001,"horizon1 to finale0 jumps in physical observer radius")
	audit_material("boundary")
	await settle(2)
	await capture("boundary")
	# Aiming rotates the camera, not the physical observer or LUT basis.
	var before_aim := basis_uniforms()
	camera.rotate_y(0.35)
	space.call("_apply_view")
	audit_basis("look_side")
	check(is_equal_approx(float(kerr.get("observer_r")),r_boundary),"camera aim changes physical observer radius")
	for key in ["observer_r_world","observer_theta_world","observer_phi_world"]:
		if before_aim.has(key): check(basis_uniforms().get(key)==before_aim[key],"camera aim rotates world observer basis: "+key)
	camera.rotate_y(-0.35)
	# Real observer translation must change the geometric radius in the correct direction.
	var outward: Vector3 = (camera.global_position-space.get("_black_hole").global_position).normalized()
	var camera_home := camera.global_transform
	camera.global_position += outward*0.25
	space.call("_apply_view")
	check(float(kerr.get("observer_r"))>r_boundary,"observer walk outward does not increase physical radius")
	camera.global_transform = camera_home
	space.call("_apply_view")
	# Finite sample through the late close-up, before the existing blackout.
	space.set("elapsed",float(space.get("finale_seconds"))*0.80)
	space.set("space_age",37.25)
	space.call("_apply_view")
	audit_material("final_close")
	audit_basis("final_close")
	await settle(2)
	await capture("final_close")
	var saved: Dictionary = space.call("get_state").duplicate(true)
	var saved_bracket: Dictionary = kerr.get("last_bracket").duplicate(true)
	var saved_uniforms := basis_uniforms()
	space.call("restore_state",saved)
	check(space.call("get_state")==saved,"final space state is not deterministic on immediate restore")
	check(kerr.get("last_bracket")==saved_bracket,"LUT interpolation changes at identical restored state")
	for key: String in saved_uniforms: check(basis_uniforms().get(key)==saved_uniforms[key],"restored shader clock/basis is nondeterministic: "+key)
	space.call("restore_state",{})
	restored_sky("empty_restore",original_rotation)
	check(native_planet.transform.is_equal_approx(planet_transform) and native_ring.transform.is_equal_approx(ring_transform),"Kerr changed native WindowPlanet/ring transforms")
	check(native_planet.visible==planet_visible and native_ring.visible==ring_visible,"empty restore did not restore native source visibility")
	# Root's ordinary drift must be captured on activation, and exactly restored.
	var drift_rotation := original_rotation+Vector3(0.0,0.12,0.0)
	environment.sky_rotation = drift_rotation
	space.call("set_phase","horizon",0.4)
	audit_basis("drift_activation")
	var extra_drift := Vector3(0,0.025,0)
	environment.sky_rotation += extra_drift
	space.call("_apply_view")
	check(environment.sky_rotation.is_equal_approx(Vector3.ZERO),"active Kerr sky does not absorb ordinary root panorama drift")
	audit_basis("active_drift")
	var accumulated: Array = kerr.call("get_state").get("star_rotation",[])
	if accumulated.size()==3:
		check(Vector3(float(accumulated[0]),float(accumulated[1]),float(accumulated[2])).is_equal_approx(drift_rotation+extra_drift),"active panorama drift is lost from saved state")
	space.call("restore_state",{})
	restored_sky("drift_restore",drift_rotation+extra_drift)
	environment.sky_rotation = original_rotation
	# Existing titles/finished/actual menu/audio contract, using a short QA timeline.
	var bus_levels := {}
	for bus in ["ShipAmbience","ShipFoley","ShipMusic","ShipRadio","ShipVoice","ShipSuit"]:
		var index := AudioServer.get_bus_index(bus)
		if index>=0: bus_levels[bus]=AudioServer.get_bus_volume_db(index)
	space.connect("finished",func(): ended+=1)
	space.set("finale_seconds",0.6)
	space.set("title_seconds",0.25)
	space.set("credit_seconds",0.20)
	var final_seed: Dictionary = flow.call("get_state").duplicate(true)
	final_seed["stage"] = 12
	final_seed["powered"] = true
	final_seed["late_story"] = {"version":1,"active":true,"stage":9,"completed":false,"signals_found":4,"packet":true,"course":true,"archive_viewed":true,"drive":{"completed":true},"space":{"version":1,"phase":"finale","progress":0.0,"elapsed":0.0,"space_age":0.0,"active":true,"complete":false}}
	flow.call("restore_state",final_seed)
	var late: Node = ship.get_node("LateStory")
	late.connect("finished",func(): late_ended+=1)
	space.set_process(true)
	if await until(func(): return is_instance_valid(space) and bool(space.get("_title").visible),3.0,"native final title"):
		check(space.get("_fade").color.a>0.99,"native final title lacks full blackout")
	await until(func(): return is_instance_valid(current_scene) and current_scene.scene_file_path=="res://scenes/main_menu.tscn",5.0,"actual final menu")
	await settle(3)
	check(ended==1 and late_ended==1,"finished signal duplicated/missing in native ending")
	for bus: String in bus_levels: check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))-float(bus_levels[bus]))<0.01,"audio bus not restored: "+bus)
	restored_sky("scene_free",original_rotation)
	outcome()
