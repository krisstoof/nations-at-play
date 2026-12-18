extends RefCounted

static func exact(amount: int, signed: bool = false) -> String:
	var digits := str(amount)
	var negative := digits.begins_with("-")
	if negative:
		digits = digits.substr(1)
	var grouped := ""
	while digits.length() > 3:
		grouped = " " + digits.right(3) + grouped
		digits = digits.left(digits.length() - 3)
	var sign := "−" if negative else ("+" if signed and amount > 0 else "")
	return sign + digits + grouped + " zł"

static func short(amount: int, signed: bool = false) -> String:
	var magnitude := absf(float(amount))
	var unit := ""
	var divisor := 1.0
	if magnitude >= 1000000000.0:
		unit = " mld"
		divisor = 1000000000.0
	elif magnitude >= 1000000.0:
		unit = " mln"
		divisor = 1000000.0
	elif magnitude >= 1000.0:
		unit = " tys."
		divisor = 1000.0
	else:
		return exact(amount, signed)
	var number := ("%.2f" % (magnitude / divisor)).replace(".", ",")
	while number.ends_with("0"):
		number = number.left(number.length() - 1)
	if number.ends_with(","):
		number = number.left(number.length() - 1)
	var sign := "−" if amount < 0 else ("+" if signed and amount > 0 else "")
	return sign + number + unit + " zł"
