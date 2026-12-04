extends Node3D
## Close mechanical recordings. Each sound belongs to a physical contact, never a UI overlay.
signal cue_played(cue: String, variant: int)

const DIRECTORY := "res://assetss/audio/foley/"
const MAX_VOICES := 12
const CUES := {
	"key": {"files":["key_01", "key_02", "key_03"], "db":-12.0, "spread":0.025},
	"radio_dial": {"files":["detent_01", "detent_02"], "db":-24.0, "spread":0.035},
	"radio_button": {"files":["radio_button"], "db":-18.0},
	"paper_raise": {"files":["paper_raise"], "db":-13.0},
	"paper_lower": {"files":["paper_lower"], "db":-14.0},
	"valve_turn": {"files":["valve_turn"], "db":-14.0},
	"filter_door": {"files":["filter_door"], "db":-14.0},
	"filter_latch": {"files":["filter_latch"], "db":-17.0},
	"purge_press": {"files":["purge_press"], "db":-16.0},
	"pressure_release": {"files":["pressure_release"], "db":-21.0},
	"filter_restart": {"files":["filter_restart"], "db":-19.0},
	"capsule_close": {"files":["capsule_close"], "db":-14.0},
	"capsule_open": {"files":["capsule_open"], "db":-14.0},
	"airlock_slide": {"files":["airlock_slide"], "db":-16.0},
	"terminal_error": {"files":["terminal_error"], "db":-14.0},
	"terminal_confirm": {"files":["terminal_confirm"], "db":-17.0},
}
var _streams: Dictionary = {}
var _last_variant: Dictionary = {}
var _voices: Array[AudioStreamPlayer3D] = []
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()

func stream(file: String, looping := false) -> AudioStreamOggVorbis:
	var key := file + ("|loop" if looping else "|once")
	if not _streams.has(key):
		var recording := load(DIRECTORY + file + ".ogg") as AudioStreamOggVorbis
		if not recording: return null
		# Never turn an imported/shared one-shot into a loop for another emitter.
		recording = recording.duplicate() as AudioStreamOggVorbis
		recording.loop = looping
		_streams[key] = recording
	return _streams[key]

func play(cue: String, source: Node3D) -> AudioStreamPlayer3D:
	if not CUES.has(cue) or not is_instance_valid(source): return null
	var settings: Dictionary = CUES[cue]
	var files: Array = settings.files
	var variant := _rng.randi_range(0, files.size() - 1)
	if files.size() > 1 and variant == _last_variant.get(cue, -1):
		variant = (variant + 1 + _rng.randi_range(0, files.size() - 2)) % files.size()
	_last_variant[cue] = variant
	var recording := stream(files[variant])
	if not recording: return null
	if _voices.size() >= MAX_VOICES: stop_voice(_voices[0])
	var voice := AudioStreamPlayer3D.new()
	voice.name = "Foley_" + cue
	voice.stream = recording
	voice.bus = &"ShipFoley"
	voice.volume_db = settings.db
	voice.max_db = settings.db + 3.0
	voice.unit_size = 1.25
	voice.max_distance = 8.0
	var spread := float(settings.get("spread", 0.0))
	voice.pitch_scale = _rng.randf_range(1.0 - spread, 1.0 + spread)
	add_child(voice)
	voice.global_position = source.global_position
	_voices.append(voice)
	voice.finished.connect(_release.bind(voice))
	voice.play()
	cue_played.emit(cue, variant)
	return voice

func _release(voice: AudioStreamPlayer3D) -> void:
	_voices.erase(voice)
	voice.queue_free()

func stop_voice(voice: AudioStreamPlayer3D) -> void:
	if not is_instance_valid(voice) or voice.is_queued_for_deletion(): return
	voice.stop()
	_release(voice)
