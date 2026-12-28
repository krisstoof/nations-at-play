extends RefCounted


static func is_valid(value: String) -> bool:
	var parts := value.split("-")
	if parts.size() != 3 or parts[0].length() != 4 or parts[1].length() != 2 or parts[2].length() != 2:
		return false
	for part in parts:
		if not part.is_valid_int() or part.begins_with("+"):
			return false
	var year := parts[0].to_int()
	var month := parts[1].to_int()
	var day := parts[2].to_int()
	if year < 1 or month < 1 or month > 12:
		return false
	var leap := is_leap_year(year)
	var days := [31, 29 if leap else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	return day >= 1 and day <= days[month - 1]


static func is_leap_year(year: int) -> bool:
	return year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)


static func days_in_month(year: int, month: int) -> int:
	var days := [31, 29 if is_leap_year(year) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	return days[month - 1]


## Returns the zero-based Gregorian day number for a validated ISO date.
## The difference between two ordinals gives the exact number of elapsed days.
static func ordinal_day(value: String) -> int:
	if not is_valid(value):
		return -1
	var parts := value.split("-")
	var year := parts[0].to_int()
	var month := parts[1].to_int()
	var day := parts[2].to_int()
	var previous_year := year - 1
	var ordinal := 365 * previous_year + floori(previous_year / 4.0) \
		- floori(previous_year / 100.0) + floori(previous_year / 400.0)
	for month_index in range(1, month):
		ordinal += days_in_month(year, month_index)
	return ordinal + day - 1


## Adds a nonnegative number of days without constructing one date per day.
static func add_days(value: String, offset: int) -> String:
	if not is_valid(value) or offset < 0:
		return ""
	if offset == 0:
		return value
	var parts := value.split("-")
	var year := parts[0].to_int()
	var month := parts[1].to_int()
	var day := parts[2].to_int()
	var remaining := offset
	while remaining > 0:
		var days_until_month_end := days_in_month(year, month) - day
		if remaining <= days_until_month_end:
			day += remaining
			remaining = 0
			break
		remaining -= days_until_month_end + 1
		day = 1
		month += 1
		if month > 12:
			month = 1
			year += 1
		if year > 9999:
			return ""
	return "%04d-%02d-%02d" % [year, month, day]
