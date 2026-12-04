extends RefCounted
## Deterministic Morse with ITU element/letter spacing, generated locally.
const RATE := 22050
const UNIT := 0.11

static func morse(values: PackedStringArray) -> AudioStreamWAV:
	var segments: Array[Vector2] = [Vector2(0, 0.5)]
	for axis in values.size():
		for digit in values[axis]:
			var code: String = preload("res://scripts/shuttle_world_displays.gd").DIGITS[digit.to_int()]
			for i in code.length():
				segments.append(Vector2(1, UNIT * (3 if code[i] == "-" else 1)))
				segments.append(Vector2(0, UNIT if i < code.length() - 1 else UNIT * 3))
		segments.append(Vector2(0, UNIT * 4))
	return synthesize(segments, 640.0)

static func synthesize(segments: Array[Vector2], frequency: float, loop := false) -> AudioStreamWAV:
	var samples := 0
	for segment in segments: samples += int(segment.y * RATE)
	var bytes := PackedByteArray()
	bytes.resize(samples * 2)
	var cursor := 0
	for segment in segments:
		var count := int(segment.y * RATE)
		for i in count:
			var t := float(i) / RATE
			var envelope := clampf(minf(t, float(count - i) / RATE) / 0.006, 0, 1)
			var value := sin(TAU * frequency * t) * envelope * segment.x * 0.30
			bytes.encode_s16(cursor * 2, int(value * 32767))
			cursor += 1
	var result := AudioStreamWAV.new()
	result.format = AudioStreamWAV.FORMAT_16_BITS
	result.mix_rate = RATE
	result.data = bytes
	if loop:
		result.loop_mode = AudioStreamWAV.LOOP_FORWARD
		result.loop_end = samples
	return result

static func noise() -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(RATE * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 58240
	var low := 0.0
	for i in RATE:
		low = lerpf(low, rng.randf_range(-1, 1), 0.35)
		bytes.encode_s16(i * 2, int(low * 8000))
	var result := AudioStreamWAV.new()
	result.format = AudioStreamWAV.FORMAT_16_BITS
	result.mix_rate = RATE
	result.data = bytes
	result.loop_mode = AudioStreamWAV.LOOP_FORWARD
	result.loop_end = RATE
	return result
