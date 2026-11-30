extends Node
## Only this subtree owns intro sound. Mira never competes with environmental audio.

var voice: AudioStreamPlayer
var hum: AudioStreamPlayer
var engine: AudioStreamPlayer
var click: AudioStreamPlayer
var ignition: AudioStreamPlayer
var disconnect: AudioStreamPlayer
var warning: AudioStreamPlayer
var strain: AudioStreamPlayer
var notification: AudioStreamPlayer
var voice_started := false

func _ready() -> void:
	voice = _player("MiraVoice", null, -3)
	hum = _player("CabinHum", preload("res://assetss/audio/shuttle/hum_cockpit.mp3"), -30)
	hum.stream = hum.stream.duplicate()
	(hum.stream as AudioStreamMP3).loop = true
	engine = _player("EngineRumble", preload("res://assetss/audio/intro/engine_rumble_loop.wav"), -16)
	var loop := engine.stream.duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = int(loop.get_length() * loop.mix_rate)
	engine.stream = loop
	click = _player("SwitchClick", preload("res://assetss/audio/shuttle/switch.ogg"), -18)
	ignition = _player("EngineIgnition", preload("res://assetss/audio/intro/engine_ignition.wav"), -13)
	disconnect = _player("ServiceDisconnect", preload("res://assetss/audio/intro/clunk.wav"), -22)
	warning = _player("PowerFailureWarning", preload("res://assetss/audio/intro/alarm_warning.ogg"), -23)
	strain = _player("HullStrain", preload("res://assetss/audio/intro/hull_groan.wav"), -19)
	notification = _player("MessageReceived", preload("res://assetss/audio/intro/message_received.wav"), -8)

func _player(label: String, stream: AudioStream, volume: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = label
	player.stream = stream
	player.volume_db = volume
	add_child(player)
	return player

func _gain(player: AudioStreamPlayer, gain: float, db: float) -> void:
	if gain <= 0.001:
		player.stop()
		player.volume_db = -80
	else:
		player.volume_db = db + linear_to_db(gain)
		if not player.playing: player.play()

func update_time(time: float, departure: float, message_end: float, previous: float, preview: bool, message_start: float, alert_time: float, button_time: float) -> void:
	var local := time - departure
	if time >= message_start - 0.6 and time < message_end + 2.0:
		for player in [hum, engine, click, ignition, disconnect, warning, strain, notification]: player.stop()
	else:
		var hum_gain := (1.0 - smoothstep(button_time, message_start - 0.6, time)) if time < message_start else smoothstep(departure - 1.0, departure + 1.0, time)
		if local >= 64.0: hum_gain = 0.0
		_gain(hum, hum_gain, -30)
		_gain(engine, smoothstep(13.0, 23.0, local) * (1.0 - smoothstep(57.0, 63.0, local)), -16)
	if time >= message_start and time < message_end and not voice_started:
		voice_started = true
		if voice.stream and not preview: voice.play(maxf(0, time - message_start))
	if time >= message_end: voice.stop()
	if preview: return
	if previous < alert_time and time >= alert_time: notification.play()
	if previous < button_time and time >= button_time: click.play()
	for i in 3:
		var cue := departure + float(i) * 4.0 + 1.5
		if previous < cue and time >= cue: click.play()
	if previous < departure + 13.0 and time >= departure + 13.0: ignition.play()
	if previous < departure + 19.0 and time >= departure + 19.0: disconnect.play()
	if previous < departure + 64.0 and time >= departure + 64.0:
		warning.play()
		strain.play()

func stop_all() -> void:
	for player: AudioStreamPlayer in get_children(): player.stop()

func environment_is_silent() -> bool:
	for player in [hum, engine, click, ignition, disconnect, warning, strain, notification]:
		if player.playing: return false
	return true
