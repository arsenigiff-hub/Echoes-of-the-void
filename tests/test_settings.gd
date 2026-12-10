extends SceneTree
const SETTINGS = preload("res://scripts/user_settings.gd")
const OUT = "res://.codex_qa/completion_20261207/settings_test/"
const CONFIG = OUT + "isolated_settings.cfg"
var failures: Array[String] = []
var checks := 0
func _initialize(): run.call_deferred()
func check(value: bool, message: String):
 checks += 1
 if not value:
  failures.append(message)
  push_error(message)
func frames(n=3):
 for i in n: await process_frame
func run():
 create_timer(30.0).timeout.connect(func():push_error("TEST_SETTINGS_TIMEOUT");quit(2))
 DirAccess.make_dir_recursive_absolute(OUT)
 var db=get_root().get_node_or_null("ProfileDB")
 if db: db.set("active_profile_id",0)
 if "--reload" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
  await reload_preview()
  return
 var missing=OUT+"never_created.cfg"
 SETTINGS.load_settings(missing)
 check(SETTINGS.master_volume==1.0 and SETTINGS.mouse_sensitivity==1.0 and SETTINGS.camera_motion_enabled,"Missing file defaults")
 SETTINGS.load_settings(CONFIG)
 SETTINGS.set_master_volume(-10)
 check(SETTINGS.master_volume==0 and AudioServer.is_bus_mute(0),"Zero volume mutes Master immediately")
 SETTINGS.set_master_volume(4)
 check(SETTINGS.master_volume==1 and not AudioServer.is_bus_mute(0),"Volume clamp unmutes Master")
 SETTINGS.set_mouse_sensitivity(20)
 check(SETTINGS.mouse_sensitivity==2.5,"Sensitivity upper clamp")
 SETTINGS.set_mouse_sensitivity(-1)
 check(SETTINGS.mouse_sensitivity==0.25,"Sensitivity lower clamp")
 SETTINGS.set_mouse_sensitivity(NAN)
 check(SETTINGS.mouse_sensitivity==1,"Sensitivity NaN fallback")
 var bad=ConfigFile.new()
 bad.set_value("audio","master_volume","bad")
 bad.set_value("controls","mouse_sensitivity",INF)
 bad.set_value("camera","motion_enabled","off")
 bad.save(CONFIG)
 SETTINGS.load_settings(CONFIG)
 check(SETTINGS.master_volume==1 and SETTINGS.mouse_sensitivity==1 and SETTINGS.camera_motion_enabled,"Malformed keys fallback")
 var player=load("res://scenes/player.tscn").instantiate()
 root.add_child(player)
 player.set_physics_process(false)
 player.set_process(false)
 SETTINGS.set_mouse_sensitivity(1.75)
 var motion=InputEventMouseMotion.new()
 motion.relative=Vector2(10,4)
 var yaw=player.head.rotation.y
 var pitch=player.camera.rotation.x
 player._unhandled_input(motion)
 if DisplayServer.get_name() != "headless":
  check(is_equal_approx(player.head.rotation.y-yaw,-10*player.mouse_sensetivity*1.75),"Free look yaw scales")
  check(is_equal_approx(player.camera.rotation.x-pitch,-4*player.mouse_sensetivity*1.75),"Free look pitch scales")
 yaw=player.head.rotation.y
 player.is_interacting=true
 player._unhandled_input(motion)
 check(is_equal_approx(player.head.rotation.y,yaw),"Interaction blocks free look")
 player.is_interacting=false
 SETTINGS.set_camera_motion(false)
 player.camera.position=Vector3.ONE
 player._process(.1)
 check(player.camera.position==Vector3.ZERO,"Camera motion off resets idle bob")
 player.camera_position_managed=true
 player.camera.position=Vector3.ONE
 player._process(.1)
 check(player.camera.position==Vector3.ONE,"Managed cinematic pose preserved")
 player.queue_free()
 SETTINGS.set_master_volume(.37)
 SETTINGS.set_mouse_sensitivity(1.75)
 SETTINGS.set_camera_motion(false)
 check(SETTINGS.save_settings()==OK,"Persist isolated settings")
 check(is_equal_approx(AudioServer.get_bus_volume_linear(0),.37),"Master gain applied")
 finish("persisted")
func reload_preview():
 SETTINGS.load_settings(CONFIG)
 check(is_equal_approx(SETTINGS.master_volume,.37) and is_equal_approx(SETTINGS.mouse_sensitivity,1.75) and not SETTINGS.camera_motion_enabled,"Fresh process reloads all settings")
 var player=load("res://scenes/player.tscn").instantiate()
 root.add_child(player)
 player.set_physics_process(false)
 player.set_process(false)
 Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
 await frames(2)
 var motion=InputEventMouseMotion.new()
 motion.relative=Vector2(10,4)
 var yaw=player.head.rotation.y
 var pitch=player.camera.rotation.x
 player._unhandled_input(motion)
 check(is_equal_approx(player.head.rotation.y-yaw,-10*player.mouse_sensetivity*1.75),"GUI free look yaw scales")
 check(is_equal_approx(player.camera.rotation.x-pitch,-4*player.mouse_sensetivity*1.75),"GUI free look pitch scales")
 player.queue_free()
 await frames()
 root.size=Vector2i(1280,800)
 root.content_scale_size=Vector2i(1280,800)
 var menu=load("res://scenes/main_menu.tscn").instantiate()
 root.add_child(menu)
 current_scene=menu
 Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
 menu._open_settings()
 check(menu._volume_slider.value==37 and menu._sensitivity_slider.value==1.75 and not menu._motion_toggle.button_pressed,"Menu reflects persisted values")
 menu._volume_slider.value=0
 check(AudioServer.is_bus_mute(0),"Live menu slider mutes Master")
 menu._volume_slider.value=37
 menu._sensitivity_slider.value=2
 menu._motion_toggle.button_pressed=true
 check(is_equal_approx(SETTINGS.mouse_sensitivity,2) and SETTINGS.camera_motion_enabled,"Menu controls update settings")
 await create_timer(.45).timeout
 var stored=ConfigFile.new()
 stored.load(CONFIG)
 check(is_equal_approx(float(stored.get_value("controls","mouse_sensitivity")),2),"Debounce saved live controls")
 menu._sensitivity_slider.value=1.75
 menu._motion_toggle.button_pressed=false
 var esc=InputEventKey.new()
 esc.keycode=KEY_ESCAPE
 esc.physical_keycode=KEY_ESCAPE
 esc.pressed=true
 menu._unhandled_input(esc)
 check(not menu._settings_open and not menu.settings_overlay.visible,"Esc closes existing overlay")
 SETTINGS.load_settings(CONFIG)
 check(is_equal_approx(SETTINGS.mouse_sensitivity,1.75) and not SETTINGS.camera_motion_enabled,"Closing overlay flushes pending save")
 menu._open_settings()
 await create_timer(.3).timeout
 await frames(4)
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png(OUT+"settings_preview.png")
 menu._on_back_button_pressed()
 check(not menu._settings_open,"Existing Back button closes overlay")
 menu.queue_free()
 await create_timer(.2).timeout
 await frames(6)
 finish("reload_gui")
func finish(scenario: String):
 var f=FileAccess.open(OUT+scenario+"_result.json",FileAccess.WRITE)
 f.store_string(JSON.stringify({"scenario":scenario,"checks":checks,"failures":failures},"\t"))
 print("SETTINGS_QA ",scenario," checks=",checks," failures=",failures)
 quit(0 if failures.is_empty() else 1)
