extends "res://scripts/shuttle_blockout.gd"
## Reuses the playable shuttle's shell, furniture and window without its gameplay systems.

func _ready() -> void:
	compartment_ranges["Cockpit"] = Vector2(0, 4)
	_build_compartment_shell("Cockpit", 0, 4)
	_build_ribs_and_runs("Cockpit", 0, 4)
	_build_end_walls(4)
	_build_cockpit()
	_build_pilot_props()
	_apply_textures()
	var original := get_node("CockpitEquipment")
	original.free()
	var articulated := preload("res://assetss/intro/cockpit/cockpit_animated.glb").instantiate()
	articulated.name = "CockpitEquipment"
	add_child(articulated)
	var glass := get_node("NoseWall_Glass")
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.68, 0.75, 0.78, 0.025)
	material.roughness = 0.8
	material.metallic_specular = 0.0
	for visual: MeshInstance3D in glass.find_children("*", "MeshInstance3D", true, false):
		visual.material_override = material
	for visual: MeshInstance3D in articulated.find_children("*", "MeshInstance3D", true, false):
		for surface in visual.mesh.get_surface_count():
			var authored := visual.get_active_material(surface) as BaseMaterial3D
			if authored:
				authored.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	set_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)

func _process(_delta: float) -> void:
	pass

func _unhandled_input(_event: InputEvent) -> void:
	pass
