extends SceneTree
var failures=[]
var evidence={"stages":[],"antenna":[],"hud_gates":{}}
func _initialize():run.call_deferred()
func check(ok:bool,message:String):
 if not ok:failures.append(message)
func run():
 create_timer(45.0).timeout.connect(func():push_error("TEST_GUIDANCE_TIMEOUT");quit(2))
 root.get_node("ProfileDB").set("active_profile_id",0)
 var ship=load("res://scenes/shuttle_blockout.tscn").instantiate()
 root.add_child(ship)
 current_scene=ship
 for i in 4:await process_frame
 for n in ship.find_children("*","Node",true,false):
  n.set_process(false);n.set_physics_process(false)
 ship.set_process(false)
 var flow=ship.get_node("StoryProgression")
 flow.call("_ensure_late_story")
 var player=ship.get_node("Player")
 var antenna=ship.get_node("AntennaRepair")
 var objective:Label=ship.get("_hud_objective")
 var base:Dictionary=flow.call("get_state")
 base["powered"]=true;base["reactor_ready"]=true
 base["solar"]={"complete":true,"deployment":1.0,"panel_locked":true}
 base["oxygen"]={"mechanism":"native_purge_v1","failed":false,"complete":true,"remaining":240.0,"isolated":false,"door_closed":true,"purged":true}
 for stage in [1,2,3,6,7,8,9,10]:
  var snapshot=base.duplicate(true);snapshot["stage"]=stage
  snapshot["packet"]=stage in [2,3,6,7,9,10];snapshot["course"]=stage in [3,6,7,10]
  flow.call("restore_state",snapshot)
  ship.call("_sync_power_hud")
  check(objective.visible and not objective.text.is_empty(),"missing objective stage "+str(stage))
  evidence.stages.append({"stage":stage,"objective":objective.text,"visible":objective.visible})
 player.is_interacting=true;ship.call("_sync_power_hud")
 evidence.hud_gates["focus_hidden"]=not objective.visible
 check(not objective.visible,"objective stays over instrument focus")
 player.is_interacting=false;flow.set("cinematic",true);ship.call("_sync_power_hud")
 evidence.hud_gates["cinematic_hidden"]=not objective.visible
 check(not objective.visible,"objective stays over cinematic")
 flow.set("cinematic",false)
 var late=flow.get("late_story");late.set("active",true);late.set("stage",9);ship.call("_sync_power_hud")
 evidence.hud_gates["finale_hidden"]=not objective.visible
 check(not objective.visible,"objective stays over finale")
 late.set("active",false)
 antenna.set_enabled(true)
 for state in [{"cover":0.,"connector":0.,"direction":0.},{"cover":1.,"connector":0.,"direction":0.},{"cover":1.,"connector":1.,"direction":0.},{"cover":0.,"connector":1.,"direction":0.},{"cover":0.,"connector":1.,"direction":1.}]:
  antenna.restore_state(state)
  antenna.call("_update_control_hints",false)
  var prompts={}
  for action in antenna.controls:
   prompts[action]=antenna.controls[action].get("prompt")
   check(not str(prompts[action]).is_empty(),"empty antenna control hint: "+action)
  evidence.antenna.append({"state":state,"next":antenna.call("next_task"),"prompts":prompts})
 antenna.set("busy",true);antenna.set("_phase","crank");antenna.set("_action","crank");antenna.direction=.5
 antenna.call("_update_control_hints",true)
 var hint:Label=ship.get_node("ShuttleEVA").get("_hint")
 check(hint.visible and "ЛКМ" in hint.text and "E / Esc" in hint.text,"crank active controls missing")
 evidence["crank_hint"]=hint.text
 antenna.direction=1.;antenna.call("_update_control_hints",true)
 check("фиксатор" in hint.text,"aligned crank does not direct to lock")
 evidence["aligned_hint"]=hint.text
 antenna.set("busy",false);antenna.set("_phase","");antenna.set("_action","")
 evidence["failures"]=failures;evidence["pass"]=failures.is_empty()
 FileAccess.open("res://.codex_qa/completion_20261207/guidance.json",FileAccess.WRITE).store_string(JSON.stringify(evidence,"\t"))
 print("GUIDANCE ",JSON.stringify({"pass":failures.is_empty(),"failures":failures,"stages":evidence.stages.size(),"antenna_states":evidence.antenna.size()}))
 ship.queue_free()
 for i in 5:await process_frame
 quit(0 if failures.is_empty() else 1)
