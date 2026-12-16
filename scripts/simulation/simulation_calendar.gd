extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")


static func next_day(date: String) -> String:
	if not DomainDate.is_valid(date) or date == "9999-12-31":
		return ""
	var parts := date.split("-")
	var year := parts[0].to_int()
	var month := parts[1].to_int()
	var day := parts[2].to_int() + 1
	if day > DomainDate.days_in_month(year, month):
		day = 1
		month += 1
		if month > 12:
			month = 1
			year += 1
	return "%04d-%02d-%02d" % [year, month, day]
