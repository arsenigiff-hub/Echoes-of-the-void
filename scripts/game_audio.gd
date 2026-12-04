extends Node
## Stereo beds follow the playable scene. Mechanical contacts retain a physical source.
signal cue_played(cue: String)

const DIRECTORY := "res://assetss/audio/world/"
const TRACKS := {
	"menu":["menu_ambient",-13.0,&"ShipMusic"],
	"orbit":["orbital_ambient",-18.0,&"ShipMusic"],
	"deep":["deep_space",-22.0,&"ShipMusic"],
	"nightmare":["nightmare_ambient",-15.0,&"ShipMusic"],
	"hull":["hull_tension",-20.0,&"ShipAmbience"],
	"suit":["suit_breath",-21.0,&"ShipSuit"],
}
const CUES := {
	"ui_move":["ui_move",-19.0,&"ShipUI"],
	"ui_accept":["ui_accept",-17.0,&"ShipUI"],
	"ui_back":["ui_back",-19.0,&"ShipUI"],
	"connector_in":["connector_in",-18.0,&"ShipSuit"],
	"connector_out":["connector_out",-18.0,&"ShipSuit"],
	"cable_clip":["cable_clip",-21.0,&"ShipSuit"],
	"solar_latch":["solar_latch",-20.0,&"ShipSuit"],
	"solar_cover":["solar_cover",-22.0,&"ShipSuit"],
	"crank_tick":["crank_tick",-23.0,&"ShipSuit"],
	"tether_attach":["tether_attach",-18.0,&"ShipSuit"],
	"tether_detach":["tether_detach",-20.0,&"ShipSuit"],
	"jump":["jump_transition",-19.0,&"ShipMusic"],
	"drive_ignition":["drive_ignition",-18.0,&"ShipFoley"],
	"power_failure":["power_failure",-19.0,&"ShipFoley"],
	"flashlight":["ship_switch",-22.0,&"ShipFoley"],
}
var mode := ""
var scene_owner: WeakRef
var players: Dictionary = {}
var mix: Dictionary = {}
var targets: Dictionary = {}
var _streams: Dictionary = {}
var _effects: Array[Node] = []
var _last_cue: Dictionary = {}
var _reactor: AudioStreamPlayer3D
var _scene_warmup_frames := 2

func _ready() -> void:
	for key: String in TRACKS:
		var info: Array = TRACKS[key]
		var player := AudioStreamPlayer.new()
		player.name = "Stereo_" + key
		player.stream = stream(info[0], true)
		player.bus = info[2]
		player.volume_db = -80
		add_child(player)
		players[key] = player
		mix[key] = 0.0
		targets[key] = 0.0
	_reactor = AudioStreamPlayer3D.new()
	_reactor.name = "ManualReactorDrive"
	_reactor.stream = stream("reactor_spin", true)
	_reactor.bus = &"ShipFoley"
	_reactor.unit_size = 1.4
	_reactor.max_distance = 8.0
	_reactor.volume_db = -19
	_reactor.max_db = -16
	add_child(_reactor)
	get_tree().node_added.connect(_on_node_added)

func stream(file: String, looping := false) -> AudioStreamOggVorbis:
	var key := file + ("|loop" if looping else "|once")
	if not _streams.has(key):
		var original := load(DIRECTORY + file + ".ogg") as AudioStreamOggVorbis
		if not original: return null
		var recording := original.duplicate() as AudioStreamOggVorbis
		recording.loop = looping
		_streams[key] = recording
	return _streams[key]

func enter_scene(kind: String, owner_node: Node) -> void:
	mode = kind
	scene_owner = weakref(owner_node)
	_scene_warmup_frames = 2
	_reactor.stop()
	# No menu tail or atmospheric layer may leak into the personal message.
	if kind == "intro": silence_beds()
	if kind == "menu": _wire_ui_tree(owner_node)
	_update_targets()

func silence_beds() -> void:
	for key: String in players:
		players[key].stop()
		mix[key] = 0.0
		targets[key] = 0.0

func _process(delta: float) -> void:
	_update_targets()
	# Let the new viewport settle before submitting its first continuous playback.
	if _scene_warmup_frames > 0:
		_scene_warmup_frames -= 1
		return
	for key: String in players:
		var player: AudioStreamPlayer = players[key]
		var speed := 1.8 if targets[key] < mix[key] else 0.65
		mix[key] = move_toward(float(mix[key]), float(targets[key]), delta * speed)
		if mix[key] <= 0.001:
			player.stop()
			player.volume_db = -80
		else:
			player.volume_db = float(TRACKS[key][1]) + linear_to_db(float(mix[key]))
			if not player.playing: player.play()

func _update_targets() -> void:
	for key: String in targets: targets[key] = 0.0
	var owner_node: Node = scene_owner.get_ref() if scene_owner else null
	if not is_instance_valid(owner_node) or owner_node.is_queued_for_deletion():
		_reactor.stop()
		return
	if mode == "menu":
		targets.menu = 1.0
		return
	if mode != "ship": return
	var player: Player = owner_node.get_node("Player")
	var eva: Node = owner_node.get_node("ShuttleEVA")
	var flow: Node = owner_node.get_node("StoryProgression")
	var nightmare: Node = eva.get("nightmare")
	var outside := int(eva.get("phase")) == 2
	var in_suit := int(eva.get("phase")) in [1,2,3]
	var panicking := bool(nightmare.get("active"))
	if panicking:
		targets.nightmare = 0.55
	elif outside:
		targets.orbit = 0.80
		targets.deep = 0.30
	elif not bool(flow.get("cinematic")):
		targets.hull = 0.28 if not bool(owner_node.get("powered")) else 0.0
		if player.global_position.z < 4.1 and bool(owner_node.get("powered")): targets.orbit = 0.18
	targets.suit = 1.0 if in_suit and not panicking else 0.0
	var morse: AudioStreamPlayer3D = flow.get("_morse")
	if morse and morse.playing:
		for key in ["orbit","deep","hull","nightmare"]: targets[key] *= 0.12
	var operating: Player = owner_node.get("_reactor_operator")
	if is_instance_valid(operating):
		var reactor: Node3D = owner_node.get_node("TripoReactor")
		_reactor.global_position = reactor.global_position + Vector3.UP * 0.9
		_reactor.pitch_scale = lerpf(0.7,1.08,float(owner_node.get("_reactor_panel").get("level")))
		if not _reactor.playing: _reactor.play()
	else: _reactor.stop()

func play_cue(cue: String, source: Node3D = null) -> Node:
	if not CUES.has(cue): return null
	var now := Time.get_ticks_msec()
	var spacing := 80 if cue == "ui_move" else 150 if cue == "crank_tick" else 0
	if now - int(_last_cue.get(cue, -10000)) < spacing: return null
	_last_cue[cue] = now
	var info: Array = CUES[cue]
	var voice: Node
	if is_instance_valid(source):
		var spatial := AudioStreamPlayer3D.new()
		spatial.unit_size = 1.3
		spatial.max_distance = 8.0
		spatial.max_db = float(info[1]) + 3.0
		voice = spatial
	else: voice = AudioStreamPlayer.new()
	voice.name = "Cue_" + cue
	voice.set("stream", stream(info[0]))
	voice.set("volume_db", info[1])
	voice.set("bus", info[2])
	add_child(voice)
	if voice is Node3D: (voice as Node3D).global_position = source.global_position
	if _effects.size() >= 16:
		var oldest: Node = _effects.pop_front()
		oldest.call("stop")
		oldest.queue_free()
	_effects.append(voice)
	voice.connect("finished", _release_effect.bind(voice))
	voice.call("play")
	cue_played.emit(cue)
	return voice

func _release_effect(voice: Node) -> void:
	_effects.erase(voice)
	voice.queue_free()

func _exit_tree() -> void:
	# Release continuous playbacks before AudioServer shuts down, including a
	# one-frame headless launch or a scene closed while its ambient is fading in.
	for player: AudioStreamPlayer in players.values():
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	if is_instance_valid(_reactor):
		_reactor.stop()
		_reactor.stream = null
	for voice in _effects:
		if is_instance_valid(voice):
			voice.call("stop")
			voice.set("stream",null)
	_effects.clear()
	players.clear()
	_streams.clear()

func _wire_ui_tree(node: Node) -> void:
	if node is BaseButton: _wire_button(node)
	for child in node.get_children(): _wire_ui_tree(child)

func _on_node_added(node: Node) -> void:
	if mode == "menu" and node is BaseButton: _wire_button.call_deferred(node)

func _wire_button(button: BaseButton) -> void:
	if not is_instance_valid(button) or button.has_meta("audio_wired"): return
	button.set_meta("audio_wired",true)
	button.mouse_entered.connect(func():
		if mode == "menu" and not button.disabled: play_cue("ui_move"))
	button.focus_entered.connect(func():
		if mode == "menu" and not button.disabled: play_cue("ui_move"))
	button.pressed.connect(func():
		if mode != "menu": return
		var label := str(button.name).to_lower()
		play_cue("ui_back" if "back" in label or "cancel" in label or "close" in label else "ui_accept"))
