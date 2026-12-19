extends RefCounted

const CONFIG_VERSION := 3
const DAY_USEC := 1_000_000
const SPEEDS := {1: 1, 2: 3, 3: 7}


static func is_valid_level(level: int) -> bool:
	return SPEEDS.has(level)


static func levels() -> Array[int]:
	return [1, 2, 3]


static func days_per_second(level: int) -> int:
	return int(SPEEDS.get(level, 0))


static func tooltip(level: int, shortcut: String = "") -> String:
	var rate := days_per_second(level)
	var shortcut_text := " · klawisz %s" % shortcut if not shortcut.is_empty() else ""
	return "Prędkość +%d · %d %s/s%s" % [level, rate, "dzień" if rate == 1 else "dni", shortcut_text]
