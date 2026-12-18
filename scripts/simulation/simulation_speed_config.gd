extends RefCounted

const CONFIG_VERSION := 2
const DAY_USEC := 1_000_000
const SPEEDS := {1: 1, 2: 3, 3: 7, 4: 15, 5: 30}


static func is_valid_level(level: int) -> bool:
	return SPEEDS.has(level)


static func levels() -> Array[int]:
	return [1, 2, 3, 4, 5]


static func days_per_second(level: int) -> int:
	return int(SPEEDS.get(level, 0))


static func tooltip(level: int) -> String:
	var rate := days_per_second(level)
	return "%d× prędkość · %d %s/s" % [level, rate, "dzień" if rate == 1 else "dni"]
