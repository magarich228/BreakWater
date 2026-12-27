extends RefCounted

const Equipment = preload("res://src/shared/equipment.gd")
const SAMPLE_RATE := 24000

# Short dry reports with separate muzzle, action and reflection layers.
static func compact_report(weapon: int, variation: int, distant: bool = false) -> AudioStreamWAV:
	var profile: Array
	match weapon:
		Equipment.TEC9: profile = [182.0, 0.83, 74.0, 0.82, 0.019, 1730.0]
		Equipment.P90: profile = [232.0, 0.56, 106.0, 1.12, 0.016, 2700.0]
		_: profile = [113.0, 1.29, 59.0, 0.66, 0.024, 1250.0]
	var rng := RandomNumberGenerator.new()
	rng.seed = weapon*5317 + variation*157
	var data := PackedByteArray()
	data.resize(SAMPLE_RATE*2/4)
	var bass := 0.0
	var mid := 0.0
	var presence := 0.0
	var fundamental: float = profile[0] * rng.randf_range(0.94,1.06)
	for sample in data.size()/2:
		var t := float(sample)/SAMPLE_RATE
		var noise := rng.randf_range(-1,1)
		bass = lerpf(bass,noise,0.072)
		mid = lerpf(mid,noise,0.29)
		presence = lerpf(presence,noise,0.69)
		var snap := (presence-mid)*exp(-t*205.0)*float(profile[3])
		var shot_body := (bass*1.65 + sin(TAU*(fundamental*t-680.0*t*t))*0.48)
		shot_body *= exp(-t*float(profile[2]))*float(profile[1])
		shot_body += (mid-bass)*exp(-t*125)*0.70
		var action := tap(t-float(profile[4]),noise,profile[5],0.36)
		action += tap(t-float(profile[4])-0.015,presence-mid,float(profile[5])*0.69,0.25)
		var echo := (mid*0.4+bass*1.1)*impulse_envelope(t-0.037,27.0)
		echo += bass*0.67*impulse_envelope(t-0.065,23.0)
		var report := shot_body + snap*(0.29 if distant else 1.0) + action*(0.18 if distant else 1.0)
		report += echo*(1.13 if distant else 0.62)
		var envelope := smoothstep(0,0.00022,t)*(1-smoothstep(0.175,0.25,t))
		data.encode_s16(sample*2,roundi(tanh(report*1.37)*envelope*31300))
	return make_stream(data,SAMPLE_RATE)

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
				var crack := (sample - filtered) * exp(-time * 61.0) * 1.65
				var body := sin(TAU * (122.0 * time - 305.0 * time * time)) * exp(-time * 46.0)
				var action := tap(time - 0.027, sample - filtered, 1190.0, 0.36)
				value = tanh(filtered * exp(-time * 7.0) * 1.25 + crack + body * 0.62 + action)
			Equipment.DEAGLE:
				var thump := sin(TAU*(107.0*time-220.0*time*time))*exp(-time*34.0)
				value = tanh(sample*1.17 + (sample-filtered)*0.63 + thump*0.49 + tap(time-0.041,sample,1680,0.26))
			Equipment.MG3:
				var belt := sin(TAU * 1690.0 * time) * exp(-time * 81.0)
				value = sample * 0.84 + filtered * 0.19 + belt * 0.17
		data.encode_s16(index * 2, roundi(clampf(value, -0.96, 0.96) * 32767))
	return make_stream(data, source.mix_rate)

static func suppressed_shot(weapon: int, close: bool) -> AudioStreamWAV:
	var vss := weapon == Equipment.VSS
	var usp := weapon == Equipment.USP
	var duration := 0.23 if vss else (0.21 if usp else 0.29)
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
		if not vss:
			var piston := sin(TAU*((258.0 if usp else 178.0)*time-620.0*time*time))
			var puff := (low*1.9 + piston*0.42)*exp(-time*(96.0 if usp else 63.0))
			var tail := low*impulse_envelope(time-0.026,21.0 if usp else 16.0)
			sample = opening*(1.9 if close else 0.66) + puff + pressure*0.64
			sample += action*(0.78 if close else 0.08) + tail*(0.45 if close else 1.1)
			sample += tap(time-(0.051 if usp else 0.038),metal,1280 if usp else 970,0.24 if close else 0.03)
		sample *= smoothstep(0.0, 0.00016, time) * (1.0 - smoothstep(duration - 0.052, duration, time))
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

static func knife_effect(variant: int) -> AudioStreamWAV:
	var impact := variant >= 2
	var heavy := variant % 2 == 1
	var duration := (0.20 if heavy else 0.14) if impact else (0.26 if heavy else 0.19)
	var count := roundi(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8271 + variant * 151
	var low := 0.0
	var mid := 0.0
	for index in count:
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.068)
		mid = lerpf(mid, noise, 0.31)
		var time := float(index) / SAMPLE_RATE
		var progress := time / duration
		var sample := 0.0
		if impact:
			var pitch := 105.0 if heavy else 165.0
			sample = (low * 1.4 + sin(TAU * time * pitch) * 0.24) * exp(-time * 39.0)
			sample += (mid - low) * exp(-time * (112.0 if heavy else 135.0)) * 0.66
		else:
			var envelope := pow(maxf(0.0, sin(PI * progress)), 2.6 if heavy else 1.8)
			sample = envelope * ((noise - mid) * 0.21 + (mid - low) * 0.73)
		data.encode_s16(index * 2, roundi(clampf(sample, -1.0, 1.0) * 27000))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = SAMPLE_RATE
	sound.data = data
	return sound
