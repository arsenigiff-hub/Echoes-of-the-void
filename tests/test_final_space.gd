extends SceneTree
const SPACE := preload("res://scripts/final_space.gd")
const OUT := "res://.codex_qa/full_story_20261204/space/fix_out/qa/"
var failures: Array[String] = []
var report := {}
var ended := 0
var flow: Node
func _initialize() -> void:
	create_timer(20).timeout.connect(func(): print("FINAL_SPACE_QA_TIMEOUT"); quit(2))
	run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)
func settle(count := 5) -> void:
	for i in count:
		if flow: flow.set("application_focused",true)
		await process_frame
func capture(file: String) -> Image:
	if DisplayServer.get_name() == "headless": return null
	DirAccess.make_dir_recursive_absolute(OUT)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(OUT+file)
	return image
func run() -> void:
	var ship := load("res://scenes/shuttle_blockout.tscn").instantiate() as Node3D
	root.add_child(ship)
	current_scene = ship
	await settle(8)
	flow = ship.get_node("StoryProgression")
	flow.set("application_focused",true)
	var player := ship.get_node("Player") as Node3D
	player.set("is_interacting",true)
	player.set("camera_position_managed",true)
	player.set("velocity",Vector3.ZERO)
	var camera: Camera3D = player.get("camera")
	camera.global_transform = Transform3D(Basis.IDENTITY,Vector3(0,1.5,2.35))
	ship.call("set_powered",true)
	var hud := ship.get_node_or_null("Hud")
	if hud: hud.hide()
	var space := ship.get_node("FinalSpace") as SPACE
	space.set("advance_while_unfocused",true)
	space.finished.connect(func(): ended += 1)
	await settle(3)
	check(not space.get("_view").visible,"late views visible before activation")
	check(space.get("_view").find_children("*","Light3D",true,false).is_empty(),"late space adds broad lighting")
	var base_planet := ship.get_node("WindowPlanet") as Node3D
	var base_ring := ship.get_node("WindowPlanetRing") as Node3D
	var original_ring_visibility := base_ring.visible
	var base_transform := base_planet.transform
	space.set_phase("foreign_route",.59)
	await settle(5)
	var eclipse := await capture("eclipse.png")
	report["eclipse_projection"] = camera.unproject_position(space.get("_planet").global_position)
	check(base_planet.transform.origin.is_equal_approx(base_transform.origin),"late view moved source planet")
	space.set_phase("horizon",.80)
	await settle(5)
	var horizon := await capture("horizon.png")
	report["hole_projection"] = camera.unproject_position(space.get("_black_hole").global_position)
	check(space.get("_black_hole").find_children("*","MeshInstance3D",true,false).size()>4,"missing real BH geometry")
	if horizon != null and eclipse != null:
		var difference := 0.0
		var samples := 0
		for y in range(int(horizon.get_height()*.28),int(horizon.get_height()*.55),4):
			for x in range(int(horizon.get_width()*.22),int(horizon.get_width()*.78),4):
				var a := eclipse.get_pixel(x,y)
				var b := horizon.get_pixel(x,y)
				difference += absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)
				samples += 1
		report["window_pixel_change"] = difference/maxi(samples,1)
		check(difference/maxi(samples,1)>.006,"late views do not change visible window pixels")
	space.restore_state({})
	check(not space.get("_view").visible and base_planet.visible,"empty state does not deactivate late scene")
	check(base_ring.visible==original_ring_visibility,"empty state does not restore source ring visibility")
	space.finale_seconds = .42
	space.title_seconds = .08
	space.credit_seconds = .06
	space.set_phase("horizon",1.0)
	var boundary: Transform3D = space.get("_black_hole").transform
	space.begin_finale()
	check(space.get("_black_hole").transform.is_equal_approx(boundary),"horizon to finale jumps in position/scale")
	space.restore_state({})
	var bus_levels := {}
	for bus in ["ShipAmbience","ShipFoley","ShipMusic","ShipRadio","ShipSuit"]:
		var index := AudioServer.get_bus_index(bus)
		if index>=0: bus_levels[bus]=AudioServer.get_bus_volume_db(index)
	space.begin_finale()
	await settle(4)
	var saved := space.get_state()
	space.restore_state(saved)
	check(space.active and space.elapsed>0,"active finale does not resume")
	for i in 200:
		if ended>0: break
		await settle(1)
	check(ended==1,"finale does not finish once")
	check(space.complete and not space.active,"final state is not complete")
	check(space.get("_fade").color.a>.99,"final frame is not fully black")
	check(space.get("_title").visible,"final cinematic title is missing")
	report["finished_count"] = ended
	report["state"] = space.get_state()
	space.queue_free()
	await process_frame
	for bus in bus_levels:
		check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))-float(bus_levels[bus]))<.01,"audio bus remains muted after final scene exit: "+bus)
	report["failures"] = failures
	FileAccess.open(OUT+"qa_report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("FINAL_SPACE_QA ",JSON.stringify(report))
	ship.queue_free()
	await process_frame
	await process_frame
	quit(0 if failures.is_empty() else 1)
