extends Node3D
## The cockpit stays at the origin; scenery moves during ascent to keep hands precise.

var environment: Environment
var sky_material: ShaderMaterial
var ground: Node3D
var apron: Node3D
var service_arm: Node3D
var service_origin := Vector3.ZERO
var cloud_material: ShaderMaterial
var earth: MeshInstance3D
var sunlight: DirectionalLight3D
var ground_material: ShaderMaterial
var altitude := 0.0

func _ready() -> void:
	_build_daylight()
	ground = Node3D.new()
	ground.name = "LaunchSite"
	ground.position.y = -6.0
	add_child(ground)
	var valley := preload("res://assetss/intro/valley/valley.glb").instantiate() as Node3D
	valley.name = "MountainValley"
	ground.add_child(valley)
	ground_material = ShaderMaterial.new()
	ground_material.shader = preload("res://shaders/intro_ground.gdshader")
	ground_material.set_shader_parameter("rock_tex", preload("res://assetss/intro/valley/rock_face_03.jpg"))
	ground_material.set_shader_parameter("grass_tex", preload("res://assetss/intro/valley/aerial_grass_rock.jpg"))
	for mesh: MeshInstance3D in valley.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = ground_material
	_build_forest()
	apron = preload("res://assetss/intro/pad/launch_apron.glb").instantiate() as Node3D
	apron.name = "LaunchApron"
	ground.add_child(apron)
	service_arm = apron.find_child("ServiceArmLeft*", true, false) as Node3D
	service_origin = service_arm.position
	_build_clouds()
	_build_earth()

func _build_daylight() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/intro_sky.gdshader")
	sky_material.set_shader_parameter("day_panorama", preload("res://assetss/intro/valley/earth_sky.hdr"))
	sky_material.set_shader_parameter("star_panorama", preload("res://assetss/space/starfield_pano.png"))
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.70, 0.76, 0.80)
	environment.ambient_light_energy = 0.5
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_REINHARDT
	environment.tonemap_white = 3.0
	environment.fog_enabled = true
	environment.fog_density = 0.000075
	environment.fog_light_color = Color(0.57, 0.66, 0.69)
	environment.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	sunlight = DirectionalLight3D.new()
	sunlight.name = "EarthSun"
	sunlight.rotation_degrees = Vector3(-25, 155, 0)
	sunlight.light_color = Color(1.0, 0.91, 0.77)
	sunlight.light_energy = 1.1
	sunlight.shadow_enabled = true
	sunlight.directional_shadow_max_distance = 140
	add_child(sunlight)

func _build_forest() -> void:
	var source := preload("res://assetss/intro/valley/pine.glb").instantiate() as Node3D
	var prototype := source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mesh := prototype.mesh
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		if material:
			material.metallic_specular = 0.0
			material.roughness = 1.0
	var instances: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assetss/intro/valley/forest.json"))
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = instances.size()
	for i in instances.size():
		var data: Array = instances[i]
		var rotation := Basis(Vector3.UP, data[3]).scaled(Vector3.ONE * float(data[4]))
		multi.set_instance_transform(i, Transform3D(rotation, Vector3(data[0], data[1], data[2])))
	var forest := MultiMeshInstance3D.new()
	forest.name = "ValleyForest"
	forest.multimesh = multi
	ground.add_child(forest)
	source.free()

func _build_clouds() -> void:
	var veil := MeshInstance3D.new()
	veil.name = "CloudBank"
	var quad := QuadMesh.new()
	quad.size = Vector2(100, 70)
	veil.mesh = quad
	veil.position = Vector3(0, 0, -14)
	cloud_material = ShaderMaterial.new()
	cloud_material.shader = preload("res://shaders/intro_cloud.gdshader")
	veil.material_override = cloud_material
	veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(veil)

func _build_earth() -> void:
	earth = MeshInstance3D.new()
	earth.name = "EarthFromOrbit"
	var sphere := SphereMesh.new()
	# The distant planet uses kilometres as rendering units. Radius/altitude ratio
	# remains physical, while a near-plane suitable for fingers keeps depth precision.
	sphere.radius = 6371.0
	sphere.height = sphere.radius * 2.0
	sphere.radial_segments = 192
	sphere.rings = 128
	earth.mesh = sphere
	earth.rotation_degrees = Vector3(0, 95, 43)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/intro_earth.gdshader")
	material.set_shader_parameter("earth_map", preload("res://assetss/earth_8081_earthmap10k.jpg"))
	earth.material_override = material
	earth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	earth.visible = false
	add_child(earth)

func set_flight(height: float, released: float) -> void:
	altitude = maxf(height, 0.0)
	ground.position.y = -6.0 - altitude
	service_arm.position = service_origin + Vector3(-6.5 * released, 0, 0)
	var cloud_density := smoothstep(700.0, 1450.0, altitude) * (1.0 - smoothstep(4000.0, 6000.0, altitude))
	cloud_material.set_shader_parameter("density", cloud_density)
	ground.visible = altitude < 2800.0
	earth.visible = altitude >= 2500.0
	earth.position.y = -6371.0 - altitude * 0.001
	var space := smoothstep(5500.0, 55000.0, altitude)
	sky_material.set_shader_parameter("space_mix", space)
	environment.fog_density = lerpf(0.000075, 0.0, smoothstep(1000.0, 7500.0, altitude))
	environment.ambient_light_energy = lerpf(0.5, 0.15, space)
