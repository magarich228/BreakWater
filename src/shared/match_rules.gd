extends RefCounted

const CONQUEST := 0
const DEATHMATCH := 1
const TEAM_DEATHMATCH := 2
const NAMES := ["Захват флагов", "Deathmatch", "Team Deathmatch"]
const SHORT_NAMES := ["Флаги", "DM", "TDM"]
const DEFAULT_MINUTES := 15
const MAX_MINUTES := 60
# Capacity sent in the otherwise unused 'allowed' field of join requests.
const JOIN_CAPABILITY := 4
const FREE_FOR_ALL_RESULT := 3

static func uses_flags(mode: int) -> bool:
	return mode == CONQUEST

static func compare_kd(kills: int, deaths: int, other_kills: int, other_deaths: int) -> int:
	var ratio_order := kills * maxi(1, other_deaths) - other_kills * maxi(1, deaths)
	if ratio_order:
		return signi(ratio_order)
	if kills != other_kills:
		return signi(kills - other_kills)
	return signi(other_deaths - deaths)

static func standings(actors: Dictionary, teams: bool, by_kd: bool = true) -> Array:
	var ids := actors.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		var first: Dictionary = actors[a]
		var second: Dictionary = actors[b]
		if teams and first.team != second.team:
			return first.team < second.team
		var order := compare_kd(first.kills, first.deaths, second.kills, second.deaths) if by_kd else signi(first.kills - second.kills)
		return order > 0 if order != 0 else first.number < second.number)
	return ids
