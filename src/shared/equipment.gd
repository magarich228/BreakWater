extends RefCounted

const GLOCK := 1
const LAUNCHER := 2
const FRAG := 3
const NOVA := 4
const XM1014 := 5
const M4 := 6
const AWP := 7
const SSG := 8
const DEAGLE := 9
const DUAL := 10
const REVOLVER := 11
const HAMMER_TICKS := 12
const FAN_TICKS := 24
const SMOKE := 12
const MOLOTOV := 13
const MG := 14
const VSS := 15
const UMP := 16
const MG3 := 17
const FLASH := 18
const AMMO_PACK := 19
const MED_PACK := 20
const DRILL := 21
const USP := 22
const M4A4 := 23
const TEC9 := 24
const P90 := 25
const MAC10 := 26
const KNIFE := 27
const KNIFE_SLOT := 4
const SMGS := [UMP, P90, MAC10]
const MAX_GRENADES := 2
const REPAIR_RANGE := 2.85
const NAMES := ["АК-47", "Glock-18", "РПГ-7", "Осколочная граната", "Nova", "XM1014",
	"M4A1-S", "AWP", "SSG 08", "Desert Eagle", "Dual Berettas", "R8 Revolver", "Дымовая", "Молотов", "Станковый пулемёт",
	"ВСС", "UMP-45", "MG3", "Светошумовая", "Ящик с боеприпасами", "Медкомплект", "Ремонтная дрель", "USP-S", "M4A4", "Tec-9", "P90", "MAC-10", "Полевой нож"]
const SLOTS := [[0, NOVA, XM1014, M4, M4A4, AWP, SSG, VSS, UMP, P90, MAC10, MG3], [GLOCK, USP, TEC9, DEAGLE, DUAL, REVOLVER],
	[FRAG, SMOKE, MOLOTOV, FLASH, AMMO_PACK, MED_PACK], [AMMO_PACK, MED_PACK, DRILL, LAUNCHER]]
const SLOT_NAMES := ["Основное", "Второе", "Метательный слот", "Спецснаряжение"]
const DEFAULT := [0, GLOCK, FRAG, AMMO_PACK]
const ALL := 15
const SHOT_EVENT := 16
const CAPACITY := [30, 20, 1, 0, 8, 7, 20, 5, 10, 7, 30, 8, 0, 0, 65, 10, 25, 50, 0, 0, 0, 0, 12, 30, 18, 50, 30, 0]
const RESERVE := [150, 60, 1, 0, 32, 32, 80, 20, 40, 35, 90, 32, 0, 0, 195, 60, 125, 150, 0, 0, 0, 0, 36, 90, 90, 100, 100, 0]
const COOLDOWN := [6, 9, 42, 0, 53, 21, 6, 87, 75, 14, 7, 30, 0, 0, 5, 8, 6, 4, 0, 0, 0, 0, 10, 6, 7, 4, 5, 0]
const GLOCK_BURST_SIZE := 3
const GLOCK_BURST_STEP := 3
const GLOCK_BURST_RECOVERY := 18
const VSS_AUTO_INTERVAL := 6
const FIRE_MODE_INPUT_OFFSET := 16384
const RELOAD := [105, 105, 188, 0, 33, 30, 115, 176, 154, 105, 130, 152, 0, 0, 184, 116, 100, 242, 0, 0, 0, 0, 113, 143, 151, 196, 156, 0]
const DAMAGE := [33, 25, 0, 0, 23, 14, 29, 108, 72, 52, 21, 70, 0, 0, 27, 52, 29, 28, 0, 0, 0, 0, 32, 30, 31, 23, 25, 0]
const SPEED := [146.0, 111.0, 51.0, 0.0, 114.0, 119.0, 154.0, 205.0, 180.0, 131.0, 111.0, 138.0, 0.0, 0.0, 150.0,
	110.0, 124.0, 163.0, 0.0, 0.0, 0.0, 0.0, 122.0, 158.0, 120.0, 146.0, 112.0, 0]
const RECOIL := [0.026, 0.024, 0.052, 0.0, 0.057, 0.048, 0.017, 0.084, 0.061,
	0.067, 0.024, 0.082, 0.0, 0.0, 0.021, 0.028, 0.024, 0.037, 0.0, 0.0, 0.0, 0.0, 0.018, 0.020, 0.029, 0.020, 0.027, 0]
const ACCURACY := [0.011, 0.016, 0.011, 0.0, 0.011, 0.028, 0.008, 0.003,
	0.004, 0.010, 0.025, 0.009, 0.0, 0.0, 0.015, 0.0065, 0.016, 0.017, 0.0, 0.0, 0.0, 0.0, 0.0085, 0.010, 0.015, 0.0155, 0.0195, 0]
const AUTOMATIC := [0, M4, M4A4, XM1014, MG, UMP, MG3, P90, MAC10]
const SHOTGUNS := [NOVA, XM1014]
const SNIPERS := [AWP, SSG]
const SCOPED := [AWP, SSG, VSS]
const MANUAL_ACTIONS := [NOVA, AWP, SSG]
const HAND_GRENADES := [FRAG, SMOKE, MOLOTOV, FLASH]
const PACKS := [AMMO_PACK, MED_PACK]
const THROWN := [FRAG, SMOKE, MOLOTOV, FLASH, AMMO_PACK, MED_PACK]
const TOOLS := [FRAG, SMOKE, MOLOTOV, FLASH, AMMO_PACK, MED_PACK, DRILL, KNIFE]
const SUPPRESSED := [M4, VSS, USP]

static func automatic(weapon: int, vss_auto: bool) -> bool:
	return weapon in AUTOMATIC or (weapon == VSS and vss_auto)

static func fire_interval(weapon: int, vss_auto: bool, shots_fired: int) -> int:
	# Distribute fractional ticks without accumulating timing error.
	if weapon == DUAL:
		return 8 if shots_fired % 5 == 4 else 7
	if weapon == DEAGLE:
		return 14 - shots_fired % 2
	if weapon == TEC9 or weapon == P90:
		return COOLDOWN[weapon] + int(shots_fired % 5 == 4)
	if weapon == MAC10:
		return 5 - shots_fired % 2
	if weapon == M4A4 or weapon == UMP:
		# Average 5.4 ticks per shot (90 ms) without changing the project's 60 Hz simulation.
		return [6, 5, 5, 6, 5][posmod(shots_fired, 5)]
	return VSS_AUTO_INTERVAL if weapon == VSS and vss_auto else COOLDOWN[weapon]

static func burst_delay(remaining: int) -> int:
	return GLOCK_BURST_STEP if remaining > 0 else GLOCK_BURST_RECOVERY

static func encode_pitch(pitch: float, alternate_fire: bool) -> int:
	var quantized := roundi(clampf(pitch, -1.45, 1.45) * 32767 / PI)
	# Real pitch uses less than half the signed range. Reserve the unused extremes.
	return quantized + (-FIRE_MODE_INPUT_OFFSET if quantized < 0 else FIRE_MODE_INPUT_OFFSET) if alternate_fire else quantized

static func decode_pitch(encoded: int) -> float:
	var quantized := encoded
	if absi(encoded) >= FIRE_MODE_INPUT_OFFSET:
		quantized -= signi(encoded) * FIRE_MODE_INPUT_OFFSET
	return clampf(quantized * PI / 32767.0, -1.45, 1.45)
const PELLET_COUNT := 8

static func slot_for(weapon: int) -> int:
	if weapon == KNIFE:
		return KNIFE_SLOT
	for index in range(SLOTS.size()):
		if weapon in SLOTS[index]:
			return index
	return 0

static func selection(loadout: Array, slot: int) -> int:
	if slot == KNIFE_SLOT:
		return KNIFE
	return int(loadout[slot]) if slot < loadout.size() else int(DEFAULT[slot])

static func first_weapon(loadout: Array, mask: int) -> int:
	return selection(loadout, 0 if mask & 1 else 1)

static func equip_ticks(weapon: int) -> int:
	if weapon == KNIFE:
		return 23
	if weapon in TOOLS:
		return 17
	match weapon:
		M4, M4A4: return 68
		AWP: return 76
		REVOLVER: return 70
		MG3, LAUNCHER: return 75
		TEC9, MAC10: return 53
		P90: return 63
		MG: return 0
	return 60

static func valid_loadout(loadout: Array) -> bool:
	if loadout.size() != DEFAULT.size():
		return false
	for index in range(DEFAULT.size()):
		if typeof(loadout[index]) != TYPE_INT or loadout[index] not in SLOTS[index]:
			return false
	return true

static func gravity(weapon: int) -> float:
	if weapon == VSS:
		return 4.1
	return 8.6 if weapon == LAUNCHER else (3.2 if slot_for(weapon) == 1 else 2.4)

static func projectile_velocity(weapon: int, velocity: Vector3, age: float, dt: float) -> Vector3:
	if weapon == LAUNCHER:
		var thrust := maxf(0.0, minf(age + dt, 0.38) - maxf(age, 0.055))
		velocity += velocity.normalized() * 91.0 * thrust
	return velocity + Vector3.DOWN * gravity(weapon) * dt

static func movement_scale(weapon: int) -> float:
	if weapon == KNIFE:
		return 1.16
	if weapon == AWP:
		return 0.79
	if weapon == MG3:
		return 0.74
	if weapon == LAUNCHER:
		return 0.76
	if weapon == MAC10:
		return 1.035
	if weapon == P90:
		return 0.96
	return 1.0

static func recover_kick(kick: Vector2, weapon: int) -> Vector2:
	var decay := clampf(float(RECOIL[weapon]) * 1.15 / maxf(12, COOLDOWN[weapon] * 0.78), 0.00145, 0.004)
	if weapon in [DEAGLE, REVOLVER]:
		decay = 0.00225 if weapon == DEAGLE else 0.00155
	return kick.move_toward(Vector2.ZERO, decay)

static func recover_pressure(pressure: float, weapon: int) -> float:
	if weapon in [DEAGLE,REVOLVER]:
		return maxf(0.0,pressure - 0.31/(46.0 if weapon==DEAGLE else 59.0))
	return maxf(0.0, pressure - 1.0 / maxf(45.0, COOLDOWN[weapon] * 2.8))

static func shot_pressure(pressure: float) -> float:
	return minf(1.0, pressure + 0.31)

# One shared burst curve for prediction and authority. The first shot always starts at step 1.
static func add_kick(kick: Vector2, weapon: int, sequence: int, aimed: bool, stance: int, pressure: float) -> Vector2:
	var strength: float = RECOIL[weapon] * (0.77 if aimed else 1.0) * (0.82 if stance > 0 else 1.0)
	strength *= 1.23 if slot_for(weapon) == 1 else 1.16
	var sweep := sin((sequence - 1) * 0.56) * smoothstep(0.0, 0.52, pressure)
	var scale := clampf(float(RECOIL[weapon]) / 0.026, 0.65, 1.35)
	var side := sweep * strength * 0.61 * scale
	var rise := strength * (0.91 + 0.36 * pressure) * (1.0 - smoothstep(0.08, 0.21, kick.y) * 0.60)
	return Vector2(clampf(kick.x + side, -0.092, 0.092), minf(kick.y + rise, 0.25))

static func spread(weapon: int, aimed: bool, stance: int, speed: float, airborne: bool, kick: Vector2, pressure := 0.0, fan := false) -> float:
	var pistol := slot_for(weapon) == 1
	var result: float = ACCURACY[weapon] * (1.38 if pistol else 1.16)
	if aimed:
		result *= 0.61 if pistol else 0.49
	result *= 0.73 if stance > 0 else 1.0
	var movement := smoothstep(0.45, 6.25, speed)
	var movement_penalty := 0.034 if pistol else 0.033
	match weapon:
		TEC9: movement_penalty = 0.017
		P90: movement_penalty = 0.026
		MAC10: movement_penalty = 0.031
	result += movement * movement_penalty + kick.length() * (0.15 if pistol else 0.105)
	if weapon == TEC9:
		result += pressure * 0.026
	elif weapon == MAC10:
		result += pressure * 0.018
	if weapon in [DEAGLE,REVOLVER]:
		result += minf(0.082,pressure*0.145+kick.length()*0.22)
		if weapon==REVOLVER and fan:
			result += 0.067
	if airborne:
		result += 0.053
	if weapon in SNIPERS and not aimed:
		result += 0.045
	return result

static func spread_offset(radius: float, seed_value: int) -> Vector2:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var a := Vector2.from_angle(rng.randf_range(0.0, TAU)) * sqrt(rng.randf())
	var b := Vector2.from_angle(rng.randf_range(0.0, TAU)) * sqrt(rng.randf())
	return (a * 0.78 + b * 0.22) * radius

static func pellet_velocity(weapon: int, central: Vector3, shooter: int, command: int, index: int, shot_id: int) -> Vector3:
	if weapon not in SHOTGUNS:
		return central
	var sequence := command if shooter > 0 and command > 0 else shot_id
	var seed_value := hash(Vector3i(shooter, sequence, index))
	var forward := central.normalized()
	var reference := Vector3.RIGHT if absf(forward.y) > 0.95 else Vector3.UP
	var right := forward.cross(reference).normalized()
	var up := right.cross(forward).normalized()
	var radius := 0.053 if weapon == NOVA else 0.112
	var offset := spread_offset(radius, seed_value)
	return (forward + right * offset.x + up * offset.y).normalized() * central.length()

static func pellet_falloff(weapon: int, distance: float) -> float:
	if weapon == NOVA:
		return lerpf(1.0, 0.55, smoothstep(13.0, 45.0, distance))
	return lerpf(1.0, 0.43, smoothstep(9.0, 32.0, distance))

static func damage_falloff(weapon: int, distance: float) -> float:
	if weapon in SNIPERS:
		return 1.0
	match weapon:
		TEC9: return lerpf(1.0, 0.44, smoothstep(13.0, 58.0, distance))
		P90: return lerpf(1.0, 0.65, smoothstep(19.0, 78.0, distance))
		MAC10: return lerpf(1.0, 0.40, smoothstep(11.0, 58.0, distance))
		UMP: return lerpf(1.0, 0.52, smoothstep(15.0, 69.0, distance))
		VSS: return lerpf(1.0, 0.59, smoothstep(28.0, 93.0, distance))
		MG3: return lerpf(1.0, 0.68, smoothstep(42.0, 130.0, distance))
		GLOCK: return lerpf(1.0, 0.52, smoothstep(12.0, 62.0, distance))
		USP: return lerpf(1.0, 0.62, smoothstep(25.0, 87.0, distance))
	return lerpf(1.0, 0.65, smoothstep(22.0 if slot_for(weapon) == 1 else 40.0, 112.0, distance))

static func tip(weapon: int) -> Vector3:
	match weapon:
		LAUNCHER: return Vector3(0, -0.02, -0.90)
		NOVA, XM1014: return Vector3(0, 0.025, -0.74)
		AWP, SSG: return Vector3(0, 0.04, -0.91)
		M4: return Vector3(0, 0.024, -0.83)
		M4A4: return Vector3(0, 0.024, -0.75)
		GLOCK: return Vector3(0, 0.020, -0.196)
		USP: return Vector3(0, 0.022, -0.376)
		REVOLVER: return Vector3(0, 0.034, -0.28)
		VSS: return Vector3(0, 0.026, -0.72)
		UMP: return Vector3(0, 0.028, -0.46)
		TEC9: return Vector3(0, 0.014, -0.235)
		P90: return Vector3(0, 0.023, -0.435)
		MAC10: return Vector3(0, 0.013, -0.202)
		MG3: return Vector3(0, 0.022, -0.83)
		0: return Vector3(0, 0.017, -0.643)
		_: return Vector3(0, 0.01, -0.22)
