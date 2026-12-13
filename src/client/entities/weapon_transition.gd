extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const EQUIP_POINT := 0.41

var shown := -1
var requested := -1
var phase := 1.0
var duration := 0.34

func reset(weapon: int = -1) -> void:
	shown = weapon
	requested = weapon
	phase = 1.0

func update(weapon: int, total_ticks: int, remaining_ticks: int, delta: float) -> void:
	if shown < 0:
		reset(weapon)
		return
	if requested != weapon:
		requested = weapon
		duration = maxf(0.20, total_ticks * Arena.TICK)
		if shown == weapon:
			phase = clampf(1.0 - lowered() * 0.59, EQUIP_POINT, 1.0)
		elif phase >= EQUIP_POINT:
			var carried := lowered()
			phase = maxf(EQUIP_POINT * 0.85 * carried, minf(0.22, 1.0 - remaining_ticks * Arena.TICK / duration))
	if phase < 1.0:
		phase = minf(1.0, phase + delta / duration)
		if phase >= EQUIP_POINT:
			shown = requested

func lowered() -> float:
	return smoothstep(0.0, EQUIP_POINT, phase) * (1.0 - smoothstep(EQUIP_POINT, 0.94, phase))

func hand_release() -> float:
	return smoothstep(0.04, 0.29, phase) * (1.0 - smoothstep(0.55, 0.88, phase))
