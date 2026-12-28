class_name Tones
extends RefCounted
## Synthesised loops, so the game ships no third-party audio.

static func engine() -> AudioStreamWAV:
	return _wave(11025, func(t: float) -> float:
		var p := TAU * t * 28.0
		var s := sin(p) * 0.45 + sin(p * 0.5) * 0.35 + sin(p * 2.0 + 0.6) * 0.28 + sin(p * 3.0 + 1.1) * 0.18 + sin(p * 5.5) * 0.1 + sin(p * 9.0 + 0.3) * 0.05
		return s * (0.78 + 0.22 * sin(p * 0.25)) * 0.6)

static func horn() -> AudioStreamWAV:
	return _wave(22050, func(t: float) -> float:
		var a := TAU * t * 311.0
		var b := TAU * t * 392.0
		return tanh((sin(a) + sin(b) + 0.5 * sin(a * 2.0) + 0.45 * sin(b * 3.0) + 0.2 * sin(a * 5.0)) * 0.9) * 0.6)

## Filtered noise, cross-faded so that the loop has no click.
static func noise() -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = 3
	var raw := PackedFloat32Array()
	var low := 0.0
	for i in 24000:
		low += (r.randf_range(-1.0, 1.0) - low) * 0.35
		raw.append(low)
	return _wave(22000, func(t: float) -> float:
		var i := int(t * 22000.0)
		var k := clampf(i / 2000.0, 0.0, 1.0)
		return raw[i] * sqrt(k) + (raw[i + 22000] * sqrt(1.0 - k) if i < 2000 else 0.0))

static func _wave(count: int, f: Callable) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		data.encode_s16(i * 2, int(clampf(f.call(float(i) / count), -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = count
	return w
