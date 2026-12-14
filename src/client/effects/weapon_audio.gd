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
	for index in range(count):
		var time := float(index) / source.mix_rate
		var sample := input.decode_s16(index * stride) / 32768.0
		filtered = lerpf(filtered, sample, 0.51)
		var value := sample
		match weapon:
			Equipment.UMP:
				var crack := (sample - filtered) * exp(-time * 132.0) * 0.78
				var body := sin(TAU * (139.0 * time - 215.0 * time * time)) * exp(-time * 66.0)
				var action := tap(time - 0.027, sample - filtered, 1190.0, 0.36)
				value = filtered * exp(-time * 14.0) * 0.84 + crack + body * 0.43 + action
			Equipment.MG3:
				var belt := sin(TAU * 1690.0 * time) * exp(-time * 81.0)
				value = sample * 0.84 + filtered * 0.19 + belt * 0.17
		data.encode_s16(index * 2, roundi(clampf(value, -0.96, 0.96) * 32767))
	return make_stream(data, source.mix_rate)

static func suppressed_shot(weapon: int, close: bool) -> AudioStreamWAV:
	var vss := weapon == Equipment.VSS
	var usp := weapon == Equipment.USP
	var duration := 0.23 if vss else 0.16
	var rng := RandomNumberGenerator.new()
	rng.seed = 419247 + weapon * 233
	var frame_count := roundi(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(frame_count * 2)
	var low := 0.0
	var middle := 0.0
	var high := 0.0
	for index in range(frame_count):
		var time := float(index) / SAMPLE_RATE
		var white := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, 0.063 if vss else 0.12)
		middle = lerpf(middle, white, 0.24 if vss else 0.41)
		high = lerpf(high, white, 0.65)
		var opening := (middle - low) * exp(-time * (290.0 if vss else (455.0 if usp else 365.0)))
		opening += (high - middle) * exp(-time * 800.0) * (0.26 if vss else (0.46 if usp else 0.70))
		var pressure := (middle * 0.39 + low * (1.7 if vss else 0.97)) * exp(-time * (91.0 if vss else 161.0))
		var tone := sin(TAU * ((154.0 if vss else (286.0 if usp else 235.0)) * time - 280.0 * time * time))
		pressure += tone * exp(-time * (109.0 if vss else 196.0)) * (0.45 if vss else 0.25)
		var metal := high - middle * 0.82
		var action := tap(time - (0.017 if vss else 0.008), metal, 1430.0 if vss else (2580.0 if usp else 2240.0), 0.54)
		action += tap(time - (0.035 if vss else (0.019 if usp else 0.023)), metal, 1095.0 if vss else 1710.0, 0.34)
		var reflection := low * impulse_envelope(time - (0.047 if vss else 0.033), 43.0) * (0.31 if close else 0.83)
		var sample := pressure + opening * (0.96 if close else 0.48) + action * (1.0 if close else 0.14) + reflection
		sample *= smoothstep(0.0, 0.00016, time) * (1.0 - smoothstep(duration - 0.052, duration, time))
		data.encode_s16(index * 2, roundi(tanh(sample) * 32100.0))
	return make_stream(data, SAMPLE_RATE)

static func service_shot(weapon: int, close: bool, variant: int = 0) -> AudioStreamWAV:
	var glock := weapon == Equipment.GLOCK
	var duration := 0.24 if glock else 0.36
	var base_pitch := (209.0 if glock else 124.0) + variant * 12.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 24519 + weapon * 197 + variant * 81
	var count := roundi(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	var bass := 0.0
	var body := 0.0
	for index in range(count):
		var time := float(index) / SAMPLE_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		bass = lerpf(bass, noise, 0.061)
		body = lerpf(body, noise, 0.40)
		var snap := (noise - body) * exp(-time * (465.0 if glock else 360.0))
		var impact := (body + bass * 1.19) * exp(-time * (108.0 if glock else 72.0))
		impact += sin(TAU * (base_pitch * time - 370.0 * time * time)) * exp(-time * (135.0 if glock else 76.0)) * 0.63
		var slide := tap(time - (0.010 if glock else 0.019), noise - body, 2370.0 if glock else 1420.0, 0.42)
		slide += tap(time - (0.024 if glock else 0.043), noise - body, 1610.0 if glock else 1010.0, 0.34)
		var echoes := (bass * 1.8 + body * 0.19) * impulse_envelope(time - 0.047, 41.0)
		echoes += bass * impulse_envelope(time - 0.078, 29.0) * 0.78
		var sample := impact + snap * (1.25 if close else 0.68) + slide * (1.0 if close else 0.13)
		sample += echoes * (0.45 if close else 1.15)
		sample *= smoothstep(0.0, 0.00015, time) * (1.0 - smoothstep(duration - 0.042, duration, time))
		data.encode_s16(index * 2, roundi(tanh(sample) * 32400.0))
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
		elif weapon == Equipment.REVOLVER:
			value += tap(time - 0.045, noise, pitch * 0.72, 0.42)
			if step == 1:
				value += tap(time - 0.099, noise, pitch * 1.44, 0.32)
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
