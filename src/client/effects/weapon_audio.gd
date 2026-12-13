extends RefCounted

const Equipment = preload("res://src/shared/equipment.gd")
const SAMPLE_RATE := 24000

static func shot(source: AudioStreamWAV, weapon: int) -> AudioStreamWAV:
	if source.format != AudioStreamWAV.FORMAT_16_BITS:
		return source
	var input := source.data
	var stride := 4 if source.stereo else 2
	var count := input.size() / stride
	var data := PackedByteArray()
	data.resize(count * 2)
	var filtered := 0.0
	var suppressed := weapon in Equipment.SUPPRESSED
	var cutoff := 0.18 if weapon == Equipment.M4 else 0.51
	for index in range(count):
		var time := float(index) / source.mix_rate
		var sample := input.decode_s16(index * stride) / 32768.0
		filtered = lerpf(filtered, sample, cutoff)
		var value := sample
		match weapon:
			Equipment.M4:
				var action := maxf(0.0, time - 0.017)
				var thump := sin(TAU * 192.0 * time) * exp(-time * 145.0)
				var bolt := sin(TAU * 1740.0 * action) * exp(-action * 115.0) if time >= 0.017 else 0.0
				value = filtered * exp(-time * 23.0) * 1.24 + thump * 0.31 + bolt * 0.21
			Equipment.UMP:
				var crack := (sample - filtered) * exp(-time * 132.0) * 0.78
				var body := sin(TAU * (139.0 * time - 215.0 * time * time)) * exp(-time * 66.0)
				var action := tap(time - 0.027, sample - filtered, 1190.0, 0.36)
				value = filtered * exp(-time * 14.0) * 0.84 + crack + body * 0.43 + action
			Equipment.MG3:
				var belt := sin(TAU * 1690.0 * time) * exp(-time * 81.0)
				value = sample * 0.84 + filtered * 0.19 + belt * 0.17
		data.encode_s16(index * 2, roundi(clampf(value, -0.96, 0.96) * 32767))
	var result := make_stream(data, source.mix_rate)
	if suppressed:
		result.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return result

static func vss_shot(close: bool) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 419247
	var frame_count := roundi(SAMPLE_RATE * 0.165)
	var data := PackedByteArray()
	data.resize(frame_count * 2)
	var low := 0.0
	var middle := 0.0
	var high := 0.0
	for index in range(frame_count):
		var time := float(index) / SAMPLE_RATE
		var white := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, 0.072)
		middle = lerpf(middle, white, 0.33)
		high = lerpf(high, white, 0.70)
		var gas := (middle * 0.73 + low * 1.2) * exp(-time * 137.0)
		var pop := (high - low) * exp(-time * 410.0) * 0.62
		var vent := (middle - low) * smoothstep(0.0, 0.002, time) * exp(-time * 88.0) * 0.47
		var metal := high - middle * 0.65
		var action := metal * (impulse_envelope(time - 0.012, 260.0) * 0.44
			+ impulse_envelope(time - 0.021, 395.0) * 0.20 + impulse_envelope(time - 0.037, 380.0) * 0.34)
		var reflection := low * impulse_envelope(time - 0.036, 57.0) * (0.19 if close else 0.33)
		var sample := gas + pop * (1.0 if close else 0.72) + vent + action * (1.0 if close else 0.18) + reflection
		sample *= smoothstep(0.0, 0.00018, time) * (1.0 - smoothstep(0.126, 0.165, time))
		data.encode_s16(index * 2, roundi(tanh(sample) * 32100.0))
	return make_stream(data, SAMPLE_RATE)

static func impulse_envelope(age: float, decay: float) -> float:
	return smoothstep(0.0, 0.00036, age) * exp(-maxf(age, 0.0) * decay)

static func handling(weapon: int, step: int) -> AudioStreamWAV:
	var belt := weapon == Equipment.MG3 or weapon == Equipment.MG
	var pistol := Equipment.slot_for(weapon) == 1
	var bolt := weapon in Equipment.SNIPERS
	var rng := RandomNumberGenerator.new()
	rng.seed = 7341 + weapon * 319 + step * 73
	var profile := 0.79 if belt or weapon == Equipment.LAUNCHER else (1.22 if pistol else 1.0)
	var pitch := (895.0 + posmod(weapon * 137, 410)) * profile
	var length := 5200 if belt else 3900
	var data := PackedByteArray()
	data.resize(length * 2)
	var lp := 0.0
	for index in range(length):
		var time := float(index) / SAMPLE_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.16)
		var rasp := (noise - lp) * smoothstep(0.006, 0.036, time) * (1.0 - smoothstep(0.034, 0.110, time))
		var value := rasp * (0.29 if step == 0 else 0.16) + lp * exp(-time * 51.0) * 0.30
		var main := 0.055 if step == 1 else (0.024 if step == 2 else 0.009)
		var body := 0.62 if step == 1 or step == 3 else 0.42
		value += tap(time - main, noise, pitch, body)
		value += tap(time - main - (0.031 if belt else 0.016), noise, pitch * 1.68, 0.32 if bolt or belt else 0.22)
		if belt:
			value += tap(time - 0.113, noise, pitch * 0.83, 0.38)
		elif weapon == Equipment.LAUNCHER and step == 1:
			value += tap(time - 0.083, noise, pitch * 0.62, 0.52)
		data.encode_s16(index * 2, roundi(clampf(value, -0.96, 0.96) * 29500))
	return make_stream(data, SAMPLE_RATE)

static func tap(age: float, noise: float, pitch: float, strength: float) -> float:
	if age < 0:
		return 0.0
	var envelope := exp(-age * 115.0)
	return (noise * 0.50 + sin(TAU * pitch * age) * 0.28 + sin(TAU * pitch * 2.37 * age) * 0.22) * envelope * strength

static func make_stream(data: PackedByteArray, rate: int) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream
