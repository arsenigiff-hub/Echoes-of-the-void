extends SceneTree
## Reading protects instrument polygons, never the whole focus mode.
var failures: Array[String] = []
var samples := []
var moving_error := 0.0
func _initialize(): run.call_deferred()
func check(ok: bool, message: String):
	if not ok and not failures.has(message):failures.append(message)
func frames(n:=4):
	for i in n:await process_frame
func run():
	create_timer(30.0).timeout.connect(func():push_error("TEST_READABILITY_MASK_TIMEOUT");quit(2))
	Engine.max_fps=120
	root.size=Vector2i(1280,800)
	root.get_node("ProfileDB").set("active_profile_id",0)
	var ship=load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship)
	current_scene=ship
	await frames(6)
	ship.set("_reactor_ready",true)
	ship.call("set_powered",true)
	ship.set_process(false)
	var player: Player=ship.get_node("Player")
	player.set_physics_process(false)
	player.set_process(false)
	var flow=ship.get_node("StoryProgression")
	flow.set_process(false)
	flow.set("_restoring",true)
	flow.stage=2
	flow.packet_received=true
	var masks=ship.get_node("ReadabilityMask")
	var effect: ShaderMaterial=ship.get("_psx_material")
	var original={}
	for field in ["pixel_size","color_levels","dither","grain","brightness","tint","vignette"]:original[field]=effect.get_shader_parameter(field)
	await frames()
	check(masks.targets.size()>=20,"critical reading targets were not registered")
	var labels=[]
	for target in masks.targets:labels.append(target.label)
	for label in ["NavigationCRT","HeldRadioNote","OxygenPressureLeft","OxygenPressureRight","SocketTagPortA2_001Art","DestinationTag_001Art","SolarDiagnosticGlass","BreakerSymbol_-1_0"]:
		check(labels.has(label),"missing reading surface: "+label)
	check(not labels.has("RadioFrequencyKnob"),"readable radio hardware has an unnecessary mask")
	for mode in ["nav","journal","radio","record","card"]:
		flow.call("enter_focus",mode)
		if mode=="journal":
			await create_timer(.30).timeout
			if DisplayServer.get_name()!="headless":await RenderingServer.frame_post_draw
			else:await process_frame
			var paper: MeshInstance3D=flow.ui.panel.get_node("RadioNote")
			var half: Vector2=(paper.mesh as QuadMesh).size*.5
			var ratio:=Vector2(masks.mask_view.size)/root.get_visible_rect().size
			var matched:=false
			for patch in masks.canvas.patches:
				if patch.label!="HeldRadioNote":continue
				matched=true
				for corner in [Vector3(-half.x,-half.y,0),Vector3(half.x,-half.y,0),Vector3(half.x,half.y,0),Vector3(-half.x,half.y,0)]:
					var expected:=player.camera.unproject_position(paper.to_global(corner))*ratio
					var nearest:=INF
					for point in patch.points:nearest=minf(nearest,expected.distance_to(point))
					moving_error=maxf(moving_error,nearest)
					if DisplayServer.get_name()!="headless":check(nearest<.1,"mask lags behind the moving paper")
			check(matched,"moving paper has no reading patch")
			await create_timer(.35).timeout
		else:await create_timer(.65).timeout
		for field in original:check(effect.get_shader_parameter(field)==original[field],mode+" changes the filter for the whole frame: "+field)
		check(effect.get_shader_parameter("readability_enabled")==true,"spatial mask was disabled in "+mode)
		if mode in ["nav","journal"]:check(masks.active_patches>0,"reading mode has no local patches: "+mode)
		check(masks.active_patches<masks.targets.size(),"all registered surfaces are cleared at once")
		samples.append({"mode":mode,"patches":masks.active_patches})
		flow.call("exit_focus",true)
		await frames()
	var wiring: Node3D=ship.get("_breaker_wiring")
	wiring.call("begin",player)
	await create_timer(.7).timeout
	check(root.get_camera_3d()==wiring.get("_camera"),"breaker inspection camera is not current")
	for field in original:check(effect.get_shader_parameter(field)==original[field],"breaker focus changes the whole-frame filter: "+field)
	var symbol_patches:=0
	for patch in masks.canvas.patches:
		if str(patch.label).begins_with("BreakerSymbol_"):symbol_patches+=1
	check(symbol_patches==20,"breaker symbols are not protected using the actual inspection camera")
	samples.append({"mode":"breaker","patches":symbol_patches})
	wiring.call("finish")
	await create_timer(.6).timeout
	var solar: Node3D=ship.get_node("SolarRepair")
	solar.set_process(false)
	var eva: Node3D=ship.get_node("ShuttleEVA")
	eva.set("phase",eva.Phase.OUTSIDE)
	eva.get("_hull_root").show()
	var remote: Node3D=solar.get("remote")
	var target:=remote.to_global(Vector3(0,.35,.28))
	var eye:=target+remote.global_basis.z*.85
	player.camera.global_transform=Transform3D(Basis.looking_at((target-eye).normalized()),eye)
	solar.call("_process",.016)
	await create_timer(.4).timeout
	for field in original:check(effect.get_shader_parameter(field)==original[field],"solar repair changes the whole-frame filter: "+field)
	check(masks.active_patches>=4,"solar socket and destination labels have no local masks")
	samples.append({"mode":"solar","patches":masks.active_patches})
	eva.set("phase",eva.Phase.INTERIOR)
	player.camera.global_transform=Transform3D(Basis.IDENTITY,Vector3(0,30,50))
	await frames()
	check(masks.active_patches==0,"reading patches persist far away from all instruments")
	root.size=Vector2i(960,600)
	root.content_scale_size=Vector2i(960,600)
	await frames()
	check(masks.mask_view.size==Vector2i(480,300),"mask does not follow the viewport size")
	ship.queue_free()
	await frames(6)
	await create_timer(.2).timeout
	check(effect.get_shader_parameter("readability_enabled")==false,"freed scene leaves a reading mask active")
	var report={"pass":failures.is_empty(),"failures":failures,"modes":samples,"registered":labels,"moving_frame_checked":DisplayServer.get_name()!="headless","moving_error_mask_pixels":moving_error}
	DirAccess.make_dir_recursive_absolute("res://.codex_qa/completion_20261207/")
	FileAccess.open("res://.codex_qa/completion_20261207/readability.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("READABILITY_MASK ",JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
