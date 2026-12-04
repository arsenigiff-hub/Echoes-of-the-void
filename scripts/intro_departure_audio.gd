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
var ground: AudioStreamPlayer
var clouds: AudioStreamPlayer
var orbit: AudioStreamPlayer
var failure: AudioStreamPlayer
var environment_players: Array[AudioStreamPlayer] = []
var voice_started := false

func _ready() -> void:
	voice = _player("MiraVoice", null, -3)
	var audio: Node = get_node("/root/GameAudio")
	hum = _player("CabinHum", audio.stream("ship_hum_cockpit",true), -30)
	engine = _player("EngineRumble", audio.stream("intro_engine_rumble_loop",true), -16)
	click = _player("SwitchClick", audio.stream("ship_switch"), -18)
	ignition = _player("EngineIgnition", audio.stream("drive_ignition"), -13)
	disconnect = _player("ServiceDisconnect", audio.stream("intro_clunk"), -22)
	warning = _player("PowerFailureWarning", audio.stream("intro_alarm_warning"), -23)
	strain = _player("HullStrain", audio.stream("intro_hull_groan"), -19)
	notification = _player("MessageReceived", audio.stream("intro_message_received"), -8)
	ground = _player("EarthWind", audio.stream("earth_wind",true), -24)
	clouds = _player("CloudBuffet", audio.stream("cloud_buffet",true), -22)
	orbit = _player("OrbitalSilence", audio.stream("orbital_ambient",true), -29)
	orbit.bus = &"ShipMusic"
	failure = _player("ElectricalFailure",audio.stream("power_failure"),-21)
	environment_players.assign([hum,engine,click,ignition,disconnect,warning,strain,notification,ground,clouds,orbit,failure])

func _player(label: String, stream: AudioStream, volume: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = label
	player.stream = stream
	player.volume_db = volume
	player.bus = &"ShipFoley" if label == "SwitchClick" else &"ShipAmbience" if label in ["CabinHum","EngineRumble","EarthWind","CloudBuffet"] else &"Master"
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
		for player in environment_players: player.stop()
	else:
		var hum_gain := (1.0 - smoothstep(button_time, message_start - 0.6, time)) if time < message_start else smoothstep(departure - 1.0, departure + 1.0, time)
		if local >= 64.0: hum_gain = 0.0
		_gain(hum, hum_gain, -30)
		_gain(engine, smoothstep(13.0, 23.0, local) * (1.0 - smoothstep(57.0, 63.0, local)), -16)
		_gain(ground, (1.0-smoothstep(18.0,28.0,local)) * hum_gain, -24)
		_gain(clouds, smoothstep(22.0,30.0,local) * (1.0-smoothstep(46.0,52.0,local)), -22)
		_gain(orbit, smoothstep(48.0,54.0,local) * (1.0-smoothstep(61.0,64.0,local)), -29)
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
		failure.play()

func stop_all() -> void:
	for player: AudioStreamPlayer in get_children(): player.stop()

func environment_is_silent() -> bool:
	for player in environment_players:
		if player.playing: return false
	return true
