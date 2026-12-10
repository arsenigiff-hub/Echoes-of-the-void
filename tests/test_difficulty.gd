extends SceneTree
## The selected profile changes real component clocks, not only record metadata.
var failures: Array[String] = []
var results := []
func _initialize():run.call_deferred()
func check(ok: bool, message: String):
	if not ok and not failures.has(message):failures.append(message)
func frames(n:=4):
	for i in n:await process_frame
func run():
	create_timer(45.0).timeout.connect(func():push_error("TEST_DIFFICULTY_TIMEOUT");quit(2))
	var database=root.get_node("ProfileDB")
	database.set("active_profile_id",0)
	var original=str(database.get("difficulty"))
	for level in ["calm","standard","tense"]:
		database.set("difficulty",level)
		var ship=load("res://scenes/shuttle_blockout.tscn").instantiate()
		root.add_child(ship)
		current_scene=ship
		await frames()
		for node in ship.find_children("*","Node",true,false):
			node.set_process(false);node.set_physics_process(false)
		ship.set_process(false)
		ship.set("_reactor_ready",true)
		ship.call("set_powered",true)
		var flow=ship.get_node("StoryProgression")
		flow.set("_restoring",true)
		flow.set("application_focused",true)
		flow.set("cinematic",false)
		var oxygen=flow.get("oxygen_system")
		var drive=ship.get_node("DriveRecovery")
		oxygen.call("fail_system")
		var reserve=float(oxygen.remaining)
		oxygen.call("start_timer")
		oxygen.call("_process",2.0)
		check(is_equal_approx(oxygen.remaining,reserve-2.0),level+" oxygen countdown does not use real seconds")
		oxygen.timer_enabled=false
		var saved:Dictionary=oxygen.call("get_state")
		saved.remaining=37.5
		oxygen.call("restore_state",saved)
		check(is_equal_approx(oxygen.remaining,37.5),level+" loading refills the oxygen budget")
		oxygen.purge_active=true
		oxygen.set("_held",true)
		oxygen.purge_progress=0.0
		oxygen.call("_process",oxygen.purge_seconds-.05)
		check(oxygen.purge_active and not oxygen.purged,level+" purge completes before the hold time")
		oxygen.call("_process",.10)
		check(not oxygen.purge_active and oxygen.purged,level+" purge ignores the configured hold time")
		results.append({"level":level,"reserve":reserve,"purge":oxygen.purge_seconds,"drive":drive.hold_seconds})
		ship.queue_free()
		await frames(6)
	database.set("difficulty",original)
	check(results[0].reserve>results[1].reserve and results[1].reserve>results[2].reserve,"air reserve does not distinguish the three levels")
	check(results[0].purge<results[1].purge and results[1].purge<results[2].purge,"purge time does not distinguish the three levels")
	check(results[0].drive<results[1].drive and results[1].drive<results[2].drive,"drive self-test time does not distinguish the three levels")
	check(results[1].reserve==240.0 and results[1].purge==6.0 and results[1].drive==4.0,"standard difficulty changes the established timings")
	print("DIFFICULTY ",JSON.stringify({"pass":failures.is_empty(),"failures":failures,"levels":results}))
	quit(0 if failures.is_empty() else 1)
