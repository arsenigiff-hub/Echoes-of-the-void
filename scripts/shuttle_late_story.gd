extends Node
## Chapters 4–6 reuse the ship's physical controls and original first-person hands.
signal changed
signal finished
enum Stage { DRIVE_FAULT, DRIVE_REPAIR, THIRD_SIGNAL, THIRD_COORDINATES,
	THIRD_COURSE_SET, THIRD_SLEEP, LAST_SIGNAL, LAST_COMPARE, HORIZON, FINALE, COMPLETE }
const MORSE := preload("res://scripts/shuttle_signal_audio.gd")
const INSTRUMENTS := preload("res://scripts/shuttle_world_displays.gd")
@export_file("*.json") var data_path := "res://data/late_story.json"
var flow: Node
var ship: Node3D
var player: Player
var active := false
var completed := false
var final_recorded := false
var stage := Stage.DRIVE_FAULT
var return_to_menu := true
var cinematic_speed := 1.0
var horizon_elapsed := 0.0
var archive_viewed := false
var signals_found := 2
var late_elapsed := 0.0
var _data: Dictionary = {}
var _drive: Node
var _space: Node
var _drive_state: Dictionary = {}
var _space_state: Dictionary = {}
var _restoring := false
var _pending_ping := false
var _current_packet := 3
var _clock_tick := 0.0
var _archive_labelled := false

func configure(story: Node, hub: Node3D, operator: Player) -> void:
	flow = story
	ship = hub
	player = operator

func _ready() -> void:
	if FileAccess.file_exists(data_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(data_path))
		if parsed is Dictionary: _data = parsed
	if _data.is_empty(): push_error("Late story data missing or invalid: " + data_path)
	ship.child_entered_tree.connect(_component_entered)
	_bind_components()

func _component_entered(child: Node) -> void:
	if child.name in ["DriveRecovery", "FinalSpace"]: _bind_components.call_deferred()

func _bind_components() -> void:
	if not is_instance_valid(_drive):
		_drive = ship.get_node_or_null("DriveRecovery")
		if _drive:
			_drive.call("configure", flow, ship, player)
			_drive.connect("changed", _drive_changed)
			_drive.connect("repaired", _drive_repaired)
			if not _drive_state.is_empty(): _drive.call("restore_state", _drive_state)
			_drive.call("set_enabled", active and stage == Stage.DRIVE_REPAIR)
	if not is_instance_valid(_space):
		_space = ship.get_node_or_null("FinalSpace")
		if _space:
			_space.call("configure", flow, ship, player)
			_space.connect("finished", _space_finished)
			if not _space_state.is_empty(): _space.call("restore_state", _space_state)
			elif active: _apply_space_phase()

func begin() -> void:
	if active or completed or _data.is_empty(): return
	active = true
	stage = Stage.DRIVE_FAULT
	flow.set("course_set", true)
	flow.set("packet_received", true)
	_bind_components()
	_apply_space_phase()
	render_readout()
	var cue: AudioStreamPlayer3D = flow.get("_navigation_cue")
	if cue and bool(ship.get("powered")): cue.play()
	_commit()

func chapter_index() -> int:
	return 4 if stage < Stage.LAST_SIGNAL else (5 if stage < Stage.HORIZON else 6)

func objective_text() -> String:
	if not active or completed or stage >= Stage.FINALE: return ""
	return str(_data.get("objectives",{}).get(str(stage),""))

func radio_prompt() -> String:
	return str(_data.get("archive_prompt","")) if active and stage >= Stage.HORIZON else ""

func _commit(force := false) -> void:
	if _restoring: return
	changed.emit()
	if force and not bool(flow.get("_restoring")):
		flow.call("_store_checkpoint", flow.call("get_state"))

func handle_interaction(action: String) -> bool:
	if not active: return false
	match action:
		"nav":
			if not bool(ship.get("powered")): return true
			if stage == Stage.DRIVE_FAULT:
				stage = Stage.DRIVE_REPAIR
				_bind_components()
				if _drive: _drive.call("set_enabled", true)
				_commit()
			if stage == Stage.LAST_COMPARE:
				archive_viewed = true
				_commit()
			flow.call("enter_focus", "nav")
			render_readout()
		"radio", "radio_replay":
			if bool(ship.get("powered")) and not completed:
				if str(flow.get("mode")).is_empty(): flow.call("enter_focus", "radio")
				if action == "radio_replay": flow.call("replay")
		"capsule":
			if stage == Stage.THIRD_COURSE_SET and bool(ship.get("powered")) and bool(flow.get("oxygen_system").get("complete")):
				flow.call("exit_focus", true)
				stage = Stage.THIRD_SLEEP
				_commit(true)
				flow.get("sleep_sequence").call("begin", false, true, false)
		"oxygen": render_readout()
		_: return false
	return true

func _drive_changed() -> void:
	if is_instance_valid(_drive): _drive_state = _drive.call("get_state").duplicate(true)
	if active and stage == Stage.DRIVE_REPAIR: render_readout()
	_commit()

func _drive_repaired() -> void:
	if _restoring or not active or stage != Stage.DRIVE_REPAIR: return
	if not is_instance_valid(_drive) or not bool(_drive.get("completed")): return
	_drive_state = _drive.call("get_state").duplicate(true)
	_drive.call("set_enabled", false)
	stage = Stage.THIRD_SIGNAL
	_set_packet(3, false)
	render_readout()
	_commit()

func can_receive_packet() -> bool:
	return active and stage in [Stage.THIRD_SIGNAL, Stage.LAST_SIGNAL]

func _set_packet(number: int, received: bool) -> void:
	_current_packet = number
	var packet: Dictionary = _data.get("packets", {}).get(str(number), {})
	var digits := PackedStringArray(packet.get("coordinates", []))
	if digits.size() != 3: return
	flow.set("COORDINATES", digits)
	flow.set("packet_received", received)
	flow.set("course_set", stage == Stage.THIRD_COURSE_SET or stage == Stage.THIRD_SLEEP)
	flow.set("entered", digits.duplicate() if bool(flow.get("course_set")) else PackedStringArray(["", "", ""]))
	flow.set("entry_axis", 0)
	flow.set("_receiving", false)
	flow.set("lock_time", 0.0)
	var morse: AudioStreamPlayer3D = flow.get("_morse")
	morse.stop()
	morse.stream = MORSE.morse(digits)
	flow.get("ui").call("show_mode", flow.get("mode"), received, INSTRUMENTS.encode(digits), flow.get("frequency"))
	_pending_ping = not received

func packet_finished() -> bool:
	if not active: return false
	if not can_receive_packet(): return true
	flow.set("packet_received", true)
	signals_found = maxi(signals_found, _current_packet)
	stage = Stage.THIRD_COORDINATES if _current_packet == 3 else Stage.LAST_COMPARE
	var digits: PackedStringArray = flow.get("COORDINATES")
	flow.get("ui").call("show_mode", flow.get("mode"), true, INSTRUMENTS.encode(digits), flow.get("frequency"))
	render_readout()
	_commit()
	return true

func allows_key(key: String) -> bool:
	if not active or not bool(flow.get("packet_received")): return false
	if stage == Stage.THIRD_COORDINATES: return true
	return stage == Stage.LAST_COMPARE and archive_viewed and key == "enter"

func submit_course(values: PackedStringArray) -> bool:
	if not active or not bool(ship.get("powered")) or not bool(flow.get("packet_received")): return false
	if stage == Stage.LAST_COMPARE:
		if not archive_viewed: return false
		flow.call("exit_focus", true)
		stage = Stage.HORIZON
		horizon_elapsed = 0
		late_elapsed = 0
		flow.set("course_set", true)
		(flow.get("_morse") as AudioStreamPlayer3D).stop()
		(flow.get("_noise") as AudioStreamPlayer3D).stop()
		_prepare_mira_archive()
		_apply_space_phase()
		render_readout()
		_commit()
		return true
	if stage != Stage.THIRD_COORDINATES: return false
	if values != flow.get("COORDINATES"):
		ship.call("play_foley", "terminal_error", flow.get("ui").get("keypad"))
		flow.get("ui").get("nav_status").set("text", str(_data.get("wrong_course", "")))
		return false
	stage = Stage.THIRD_COURSE_SET
	flow.set("course_set", true)
	ship.call("play_foley", "terminal_confirm", flow.get("ui").get("keypad"))
	render_readout()
	_commit()
	return true

func woke_up() -> bool:
	if not active: return false
	if stage == Stage.THIRD_SLEEP:
		stage = Stage.LAST_SIGNAL
		_set_packet(4, false)
		_apply_space_phase()
		render_readout()
		_commit(true)
	return true

func apply_transition_view() -> bool:
	if not active: return false
	if stage == Stage.THIRD_SLEEP and _space: _space.call("set_phase", "last_contact", 0.0)
	return true

func render_readout() -> void:
	if not active or _data.is_empty(): return
	var buffer: RefCounted = flow.get("nav_buffer")
	if buffer != null and bool(buffer.call("is_open")):
		buffer.call("render")
		return
	var ui: Node3D = flow.get("ui")
	if stage == Stage.THIRD_COORDINATES:
		ui.call("set_nav_values", flow.get("entered"), flow.get("entry_axis"), false)
		ui.get("nav_status").set("text", str(_data.get("entry_title", "")))
		return
	var keys := ["drive_fault","drive_repair","third_signal","third_entry","course_set","course_set","last_signal","last_compare","horizon","horizon","completed"]
	var readout: Dictionary = _data.get("readouts", {}).get(keys[stage], {})
	var lines := PackedStringArray(readout.get("lines", []))
	var clocks := _clocks()
	for i in lines.size(): lines[i] = lines[i].format({"course":" / ".join(flow.get("COORDINATES")),"board_clock":clocks.board,"earth_clock":clocks.earth})
	ui.call("set_story_readout", str(readout.get("title", "")), lines)
	if buffer != null: buffer.call("decorate")
	if stage >= Stage.HORIZON and not _archive_labelled:
		_archive_labelled = true
		var button: Node3D = ui.get("replay_button")
		for body in button.find_children("*","PhysicsBody3D",true,false):
			if body.get_script(): body.set("prompt",str(_data.get("archive_button","")))

func _prepare_mira_archive() -> void:
	var path := str(_data.get("mira_archive_path",""))
	if not ResourceLoader.exists(path): return
	var morse: AudioStreamPlayer3D = flow.get("_morse")
	morse.stop()
	morse.stream = load(path)

func _clocks() -> Dictionary:
	var data: Dictionary = _data.get("clocks",{})
	var seconds := int(data.get("base_board_seconds",23520)) + int(late_elapsed * float(data.get("board_rate",0.15)))
	var board := "T+%02d:%02d:%02d" % [seconds / 3600,(seconds / 60) % 60,seconds % 60]
	var progress := clampf(horizon_elapsed / maxf(float(_data.get("horizon_seconds",60)),0.01),0,1) * 0.35
	if stage >= Stage.FINALE:
		progress = 0.35 + (0.65 * clampf(float(_space.get("elapsed")) / maxf(float(_space.get("finale_seconds")),0.01),0,1) if _space else 0.0)
	var years := 1 if progress < 0.30 else (5 if progress < 0.70 else 37)
	return {"board":board,"earth":"+%d %s" % [years,"ГОД" if years == 1 else "ЛЕТ"]}

func _apply_space_phase() -> void:
	if not is_instance_valid(_space): return
	if stage < Stage.LAST_SIGNAL: _space.call("set_phase", "foreign_route", 0.0)
	elif stage < Stage.HORIZON: _space.call("set_phase", "last_contact", 0.0)
	elif stage == Stage.HORIZON:
		_space.call("set_phase", "horizon", clampf(horizon_elapsed / maxf(float(_data.get("horizon_seconds",60)),0.01),0,1))
	elif stage == Stage.FINALE: _space.call("begin_finale")

func _process(delta: float) -> void:
	if not active or completed or _restoring or not bool(flow.get("application_focused")): return
	if _pending_ping and can_receive_packet() and bool(ship.get("powered")) and not player.eva_mode:
		_pending_ping = false
		(flow.get("_radio_ping") as AudioStreamPlayer3D).play()
	if stage in [Stage.HORIZON,Stage.FINALE]:
		late_elapsed += delta * maxf(cinematic_speed,0.01)
		_clock_tick += delta
		if _clock_tick >= 1.0:
			_clock_tick = 0
			render_readout()
	if stage == Stage.HORIZON:
		horizon_elapsed += delta * maxf(cinematic_speed,0.01)
		_apply_space_phase()
		if horizon_elapsed >= float(_data.get("horizon_seconds",60)) and is_instance_valid(_space):
			stage = Stage.FINALE
			_commit(true)
			_space.call("begin_finale")

func _space_finished() -> void:
	if not active or stage != Stage.FINALE: return
	stage = Stage.COMPLETE
	completed = true
	flow.call("exit_focus", true)
	_record_final_completion()
	render_readout()
	_commit(true)
	finished.emit()
	if return_to_menu: _return_to_menu.call_deferred()

func _record_final_completion() -> void:
	if final_recorded: return
	var db := get_node_or_null("/root/ProfileDB")
	if db and int(db.get("active_profile_id")) > 0:
		final_recorded = bool(db.call("add_completion_record", float(flow.get("playtime")), signals_found))

func _return_to_menu() -> void:
	if not completed: return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(str(_data.get("menu_scene", "res://scenes/main_menu.tscn")))

func get_state() -> Dictionary:
	if is_instance_valid(_drive): _drive_state = _drive.call("get_state").duplicate(true)
	if is_instance_valid(_space): _space_state = _space.call("get_state").duplicate(true)
	return {"version":1,"active":active,"stage":stage,"completed":completed,"final_recorded":final_recorded,"signals_found":signals_found,"horizon_elapsed":horizon_elapsed,"late_elapsed":late_elapsed,"archive_viewed":archive_viewed,"packet":bool(flow.get("packet_received")),"course":bool(flow.get("course_set")),"entered":Array(flow.get("entered")),"axis":int(flow.get("entry_axis")),"drive":_drive_state.duplicate(true),"space":_space_state.duplicate(true)}

func restore_state(state: Dictionary) -> void:
	_restoring = true
	active = bool(state.get("active", false))
	stage = clampi(int(state.get("stage", 0)), Stage.DRIVE_FAULT, Stage.COMPLETE)
	if stage == Stage.THIRD_SLEEP: stage = Stage.THIRD_COURSE_SET
	completed = bool(state.get("completed", false)) and stage == Stage.COMPLETE
	final_recorded = bool(state.get("final_recorded", false))
	signals_found = clampi(int(state.get("signals_found",2)),2,4)
	horizon_elapsed = maxf(0,float(state.get("horizon_elapsed",0)))
	late_elapsed = maxf(0,float(state.get("late_elapsed",0)))
	_archive_labelled = false
	archive_viewed = bool(state.get("archive_viewed",false))
	_drive_state = state.get("drive",{}).duplicate(true)
	_space_state = state.get("space",{}).duplicate(true)
	_bind_components()
	if _drive:
		_drive.call("restore_state",_drive_state)
		_drive.call("set_enabled",active and stage == Stage.DRIVE_REPAIR)
	if _space: _space.call("restore_state",_space_state)
	if active:
		if stage >= Stage.THIRD_SIGNAL:
			_set_packet(4 if stage >= Stage.LAST_SIGNAL else 3, bool(state.get("packet",false)))
			flow.set("course_set",bool(state.get("course",false)) or stage == Stage.THIRD_COURSE_SET or stage >= Stage.HORIZON)
			var entered := PackedStringArray(state.get("entered",["","",""]))
			flow.set("entered",entered if entered.size() == 3 else PackedStringArray(["","",""]))
			flow.set("entry_axis",clampi(int(state.get("axis",0)),0,2))
			if stage >= Stage.HORIZON: _prepare_mira_archive()
		if not _space_state.is_empty() and stage == Stage.FINALE: pass # The space controller resumes its own final timeline.
		else: _apply_space_phase()
		render_readout()
	_restoring = false
	if not active: begin()
	elif stage == Stage.DRIVE_REPAIR and _drive and bool(_drive.get("completed")): _drive_repaired()
	elif completed:
		_record_final_completion()
		_commit(true)
		if return_to_menu: _return_to_menu.call_deferred()

func deactivate() -> void:
	active = false
	completed = false
	final_recorded = false
	stage = Stage.DRIVE_FAULT
	signals_found = 2
	horizon_elapsed = 0
	late_elapsed = 0
	archive_viewed = false
	_pending_ping = false
	_drive_state = {}
	_space_state = {}
	if _drive: _drive.call("set_enabled",false)
	if _space: _space.call("restore_state",{})
