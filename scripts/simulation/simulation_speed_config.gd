extends RefCounted

const CONFIG_VERSION := 4
const DAY_USEC := 1_000_000
const DEFAULT_LEVEL := 1
const MAX_LEVEL := 4
const SPEED_QUARTERS_PER_SECOND := {1: 1, 2: 2, 3: 4, 4: 12}


static func is_valid_level(level: int) -> bool:
	return SPEED_QUARTERS_PER_SECOND.has(level)


static func levels() -> Array[int]:
	return [1, 2, 3, 4]


static func days_per_second(level: int) -> float:
	return float(SPEED_QUARTERS_PER_SECOND.get(level, 0)) / 4.0


static func rate_text(level: int) -> String:
	match int(SPEED_QUARTERS_PER_SECOND.get(level, 0)):
		1:
			return "0,25 dnia/s"
		2:
			return "0,5 dnia/s"
		4:
			return "1 dzień/s"
		12:
			return "3 dni/s"
		_:
			return "nieznane tempo"


static func tooltip(level: int, shortcut: String = "") -> String:
	var shortcut_text := " · klawisz %s" % shortcut if not shortcut.is_empty() else ""
	return "Poziom %d · %s%s" % [level, rate_text(level), shortcut_text]
