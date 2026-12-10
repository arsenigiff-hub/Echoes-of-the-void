extends SceneTree
const OUT := "res://.codex_qa/completion_20261207/nav_buffer_test/"
var failures: Array[String] = []
var flow: Node3D
var ship: Node3D
var base := {}
var hand_keys := 0
func _initialize():run.call_deferred()
func check(ok:bool,message:String):
	if not ok: failures.append(message);push_error(message)
func settle(seconds:float):
	var until:=Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec()<until: await process_frame
func press(key:String):
	var code:int=KEY_BACKSPACE if key=="back" else KEY_ENTER if key=="enter" else KEY_0+key.to_int()
	var event:=InputEventKey.new();event.keycode=code;event.physical_keycode=code;event.pressed=true
	root.push_input(event,true)
	var released:=InputEventKey.new();released.keycode=code;released.physical_keycode=code
	root.push_input(released,true)
	var until:=Time.get_ticks_msec()+2000
	var hand_seen:=false
	while Time.get_ticks_msec()<until and bool(flow.get("_key_busy")):
		hand_seen=hand_seen or (bool(flow.get("_hand").visible) and flow.get("_hand_anchor")==flow.get("ui").keys[key])
		await process_frame
	if hand_seen: hand_keys+=1
	check(not bool(flow.get("_key_busy")),"native keypress did not complete: "+key)
	await settle(.07)
func fixture(stage:int,late_stage:=-1):
	var state=base.duplicate(true)
	state["stage"]=stage;state["packet"]=true;state["course"]=false;state["entered"]=["","",""];state["axis"]=0
	state["delayed_course"]={"navigation_checked":true,"antenna":{"cover":0.,"connector":1.,"direction":1.,"lock_progress":1.,"locked":true,"completed":true}}
	if late_stage>=0:
		state["late_story"]={"active":true,"stage":late_stage,"completed":false,"signals_found":4 if late_stage>=7 else 2,"packet":true,"course":false,"archive_viewed":true,"entered":["","",""],"axis":0,"drive":{"completed":true},"space":{"version":1,"phase":"last_contact","progress":0.,"active":false}}
	else:state.erase("late_story")
	flow.restore_state(state)
	flow.set("application_focused",true)
	flow.enter_focus("nav")
	await settle(.65)
func screenshot(name:String):
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT+name+".png")
func run():
	create_timer(90.0).timeout.connect(func():push_error("TEST_NAV_BUFFER_TIMEOUT");quit(2))
	DirAccess.make_dir_recursive_absolute(OUT)
	root.get_node("ProfileDB").set("active_profile_id",0)
	ship=load("res://scenes/shuttle_blockout.tscn").instantiate()
	root.add_child(ship);current_scene=ship
	for i in 5:await process_frame
	flow=ship.get_node("StoryProgression")
	base=flow.get_state()
	base["powered"]=true;base["reactor_ready"]=true
	base["solar"]={"complete":true,"deployment":1.,"panel_locked":true}
	base["oxygen"]={"failed":false,"complete":true,"remaining":240.,"isolated":false,"door_closed":true,"purged":true}
	for stage in [2,9,12]:
		await fixture(stage,3 if stage==12 else -1)
		for key in ["0","1","2","back","3"]:await press(key)
		check(flow.get("entered")==PackedStringArray(["0","1","3"]),"archive intercepts coordinate digits at stage "+str(stage))
		check(not flow.nav_buffer.is_open(),"buffer entered during real course input")
		flow.exit_focus(true)
	await fixture(6)
	await press("0")
	check(flow.nav_buffer.is_open(),"buffer did not open on native zero")
	check("НЕТ ДАННЫХ" in flow.ui.nav_values.text,"future record exposed before unlock")
	await press("3")
	check(flow.nav_buffer.get_state().read.is_empty(),"locked record marked as read")
	flow.exit_focus(true)
	await fixture(12,7)
	var late:Node=flow.get("late_story")
	var phase_before:int=late.stage
	var signals_before:int=late.signals_found
	await press("0")
	check(flow.nav_buffer.is_open(),"late diagnostic buffer did not open")
	check("*" in flow.ui.nav_values.text,"unread records have no mark")
	await screenshot("01_buffer_list")
	await press("1")
	await press("back")
	check(not "1  ПРЕДПОЛЁТНЫЙ ПРОТОКОЛ *" in flow.ui.nav_values.text,"read record stays unread")
	await press("3")
	late.render_readout()
	check(flow.ui.nav_status.text=="ЗАДЕРЖАННЫЕ ПАКЕТЫ","late readout overwrites optional record")
	await screenshot("02_delay_record")
	await press("enter")
	check(late.stage==phase_before and late.signals_found==signals_before,"optional record changes story or signal count")
	var saved:Dictionary=flow.get_state()
	check(saved.nav_buffer.read.size()==2,"read flags not serialized")
	flow.exit_focus(true)
	check(not flow.nav_buffer.is_open() and flow.ui.nav_status.text!="ЗАДЕРЖАННЫЕ ПАКЕТЫ","exit focus leaves archive CRT mode")
	flow.restore_state(saved)
	check(not flow.nav_buffer.is_open() and flow.nav_buffer.get_state().read.size()==2,"restore loses flags or leaves archive mode")
	var old=saved.duplicate(true);old.erase("nav_buffer")
	flow.restore_state(old)
	check(flow.nav_buffer.get_state().read.is_empty() and not flow.nav_buffer.is_open(),"old checkpoint incompatible")
	check(hand_keys>=20,"archive skipped original hand-keypress pipeline")
	var result={"pass":failures.is_empty(),"failures":failures,"hand_keypresses":hand_keys,"entry_stages_checked":[2,9,"late3"],"read_flags":saved.nav_buffer,"stage_before":phase_before,"stage_after":late.stage,"signals_before":signals_before,"signals_after":late.signals_found}
	FileAccess.open(OUT+"result.json",FileAccess.WRITE).store_string(JSON.stringify(result,"\t"))
	print("NAV_BUFFER ",JSON.stringify(result))
	ship.queue_free()
	for i in 5:await process_frame
	quit(0 if failures.is_empty() else 1)
