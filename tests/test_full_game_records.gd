extends SceneTree
var failures: Array[String] = []
func _initialize(): run.call_deferred()
func check(value: bool, message: String):
	if not value: failures.append(message); push_error(message)
func run():
	var profiles=root.get_node("ProfileDB")
	var db: Object=profiles.db
	db.close_db()
	var qa="res://.codex_qa/full_story_20261204/records_"+str(Time.get_ticks_usec())+".sqlite"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.codex_qa/full_story_20261204"))
	db.path=ProjectSettings.globalize_path(qa)
	check(db.open_db(),"QA database cannot open")
	profiles.call("_ensure_schema")
	var registration: Dictionary=profiles.register_profile("FullGameQA","qa-complete-record")
	check(bool(registration.get("ok",false)),"QA profile registration failed")
	# Only the disposable QA database is reduced to the previous record schema.
	check(str(db.path).contains(".codex_qa"),"legacy fixture must use a disposable database")
	db.query("DROP TABLE records")
	db.query("CREATE TABLE records (id INTEGER PRIMARY KEY AUTOINCREMENT, profile_id INTEGER NOT NULL, completed_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, playtime_seconds REAL NOT NULL, signals_found INTEGER NOT NULL, difficulty TEXT NOT NULL)")
	db.query_with_bindings("INSERT INTO records(profile_id,playtime_seconds,signals_found,difficulty) VALUES(?,?,?,?)",[profiles.active_profile_id,30.0,1,"standard"])
	profiles.call("_ensure_schema")
	db.query("SELECT completion_kind FROM records")
	check(db.query_result.size()==1 and str(db.query_result[0].completion_kind)=="legacy_slice","migration loses or misclassifies legacy results")
	check(profiles.leaderboard().is_empty(),"legacy slice appears as a full-game finish")
	check(profiles.add_completion_record(600.0,4),"final completion cannot be stored")
	var board: Array=profiles.leaderboard()
	check(board.size()==1 and is_equal_approx(float(board[0].playtime_seconds),600.0),"leaderboard does not select full-game results")
	profiles.call("_ensure_schema")
	db.query("SELECT COUNT(*) AS count FROM records")
	check(int(db.query_result[0].count)==2,"repeated migration changes record history")
	await verify_story_completion(profiles)
	print("FULL_GAME_RECORDS_OK" if failures.is_empty() else "FULL_GAME_RECORDS_FAIL")
	db.close_db()
	quit(0 if failures.is_empty() else 1)


func frames(count: int) -> void:
	for i in count: await process_frame

func verify_story_completion(profiles: Node) -> void:
	# A final-chapter fixture checks real save/menu integration. Earlier actions
	# are exercised by the full-story and interaction tests.
	profiles.set("resume_requested",false)
	var ship := (load("res://scenes/shuttle_blockout.tscn") as PackedScene).instantiate()
	root.add_child(ship)
	current_scene = ship
	await frames(6)
	var flow := ship.get_node("StoryProgression")
	var late: Node = flow.get("late_story")
	var space := ship.get_node("FinalSpace")
	late.set("return_to_menu",false)
	flow.set("application_focused",true)
	space.set("advance_while_unfocused",true)
	space.set("finale_seconds",.12)
	space.set("title_seconds",.04)
	space.set("credit_seconds",.04)
	var before: Dictionary = flow.call("get_state")
	before["stage"] = 12
	before["playtime"] = 900.0
	before["powered"] = true
	before["reactor_ready"] = true
	before["oxygen"] = {"failed":false,"remaining":240.0,"complete":true}
	before["late_story"] = {"active":true,"stage":9,"completed":false,"final_recorded":false,"signals_found":4,"packet":true,"course":true,"space":{"phase":"finale","active":true,"complete":false,"elapsed":0.0}}
	flow.call("restore_state",before)
	var end_count := [0]
	late.connect("finished",func(): end_count[0] += 1)
	for i in 200:
		flow.set("application_focused",true)
		if late.get("completed"): break
		await process_frame
	check(bool(late.get("completed")) and end_count[0]==1,"real finale did not complete once")
	check(bool(late.get("final_recorded")),"finale did not record its completion")
	var saved: Dictionary = profiles.call("load_progress")
	var payload: Dictionary = saved.get("payload",{})
	check(bool(payload.get("late_story",{}).get("completed",false)),"completed flag not persisted")
	check(int(saved.get("chapter",0))==6,"final save not marked chapter6")
	var board: Array = profiles.call("leaderboard")
	check(board.size()==2,"finale does not add exactly one new result")
	flow.call("restore_state",payload)
	await frames(4)
	check((profiles.call("leaderboard") as Array).size()==2,"completed restore duplicates the record")
	late.call("_return_to_menu")
	await frames(8)
	check(current_scene!=null and current_scene.scene_file_path=="res://scenes/main_menu.tscn","finale did not open real menu")
	if current_scene!=null and current_scene.scene_file_path=="res://scenes/main_menu.tscn":
		var menu := current_scene
		menu.call("_continue_profile")
		await frames(3)
		check(current_scene==menu,"Continue loops completed save into ending")
		var notice: Label = menu.get("notice")
		check(notice.visible and notice.text.contains("ЗАВЕРШЕНО"),"completed save has no menu explanation")
	if current_scene:
		current_scene.queue_free()
		current_scene = null
	await frames(3)
