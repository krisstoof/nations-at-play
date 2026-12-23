extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")
const REGIONAL_TARGET_COUNT := 3
const REGIONAL_GAIN_POINTS := 10
const COUNTRY_PRODUCTION_GROWTH_NUMERATOR := 1
const COUNTRY_PRODUCTION_GROWTH_DENOMINATOR := 10
const MONTHLY_NET_TARGET := 6
const PROGRAM_DURATION_MONTHS := 24
const FULL_PROGRESS_BASIS_POINTS := 10000

const TYPE_COUNTRY_PRODUCTION := "COUNTRY_PRODUCTION_GROWTH"
const TYPE_REGIONAL_DEVELOPMENT := "REGIONAL_DEVELOPMENT"
const TYPE_POSITIVE_MONTHLY_NET := "POSITIVE_NET_SIX_MONTHS"

const STATUS_ACTIVE := "ACTIVE"
const STATUS_SUCCEEDED := "SUCCEEDED"
const STATUS_EXPIRED := "EXPIRED"
const STATUS_CANCELLED := "CANCELLED"


static func template_types() -> Array[String]:
	return [TYPE_COUNTRY_PRODUCTION, TYPE_REGIONAL_DEVELOPMENT, TYPE_POSITIVE_MONTHLY_NET]


static func country_production_target(baseline: int) -> int:
	var increase := _country_production_increase(baseline)
	if increase < 1 or baseline > 9223372036854775807 - increase:
		return -1
	return baseline + increase


static func template_name(program_type: String) -> String:
	match program_type:
		TYPE_COUNTRY_PRODUCTION:
			return "Wzrost produkcji krajowej"
		TYPE_REGIONAL_DEVELOPMENT:
			return "Rozwój najsłabszych regionów"
		TYPE_POSITIVE_MONTHLY_NET:
			return "Dodatni wynik przez sześć miesięcy"
	return "Nieznany program"


static func template_description(program_type: String) -> String:
	match program_type:
		TYPE_COUNTRY_PRODUCTION:
			return "Zwiększ modelową dzienną produkcję kraju o 10% względem stanu przy wyborze."
		TYPE_REGIONAL_DEVELOPMENT:
			return "Podnieś poziom infrastruktury w trzech najsłabiej rozwiniętych regionach o 10 punktów, maksymalnie do 100."
		TYPE_POSITIVE_MONTHLY_NET:
			return "Utrzymaj nieujemny wynik netto w sześciu kolejnych zamkniętych miesiącach."
	return ""


static func deadline_for(start_date: String) -> String:
	if not DomainDate.is_valid(start_date):
		return ""
	var parts := start_date.split("-")
	var year := parts[0].to_int()
	var month := parts[1].to_int()
	var day := parts[2].to_int()
	var month_index := year * 12 + month - 1 + PROGRAM_DURATION_MONTHS
	year = floori(month_index / 12.0)
	month = month_index - year * 12 + 1
	if year > 9999:
		return ""
	day = mini(day, DomainDate.days_in_month(year, month))
	return "%04d-%02d-%02d" % [year, month, day]


static func create(program_id: String, program_type: String, start_date: String,
		baseline_value: int, target_value: int, region_targets: Array = []) -> Dictionary:
	var deadline_date := deadline_for(start_date)
	if program_id.is_empty() or program_type not in template_types() \
			or deadline_date.is_empty():
		return {}
	var targets: Array[Dictionary] = []
	for raw_target in region_targets:
		if not raw_target is Dictionary:
			return {}
		var region_id: Variant = raw_target.get("region_id")
		var baseline: Variant = raw_target.get("baseline_value")
		var target: Variant = raw_target.get("target_value")
		if not region_id is String or region_id.is_empty() or not baseline is int \
				or not target is int:
			return {}
		targets.append({"region_id": region_id, "baseline_value": baseline,
			"target_value": target, "current_value": baseline,
			"progress_basis_points": _progress_basis_points(baseline, baseline, target)})
	var result := {
		"program_id": program_id,
		"type": program_type,
		"status": STATUS_ACTIVE,
		"start_date": start_date,
		"deadline_date": deadline_date,
		"end_date": "",
		"baseline_value": baseline_value,
		"target_value": target_value,
		"current_value": baseline_value,
		"progress_basis_points": 0,
		"unit": "PLN/day" if program_type == TYPE_COUNTRY_PRODUCTION \
			else ("basis_points" if program_type == TYPE_REGIONAL_DEVELOPMENT else "months"),
		"consecutive_months": 0,
		"last_counted_month_end_date": "",
		"region_targets": targets,
	}
	if program_type == TYPE_REGIONAL_DEVELOPMENT:
		result.target_value = FULL_PROGRESS_BASIS_POINTS
		result.progress_basis_points = _average_region_progress(targets)
		result.current_value = result.progress_basis_points
	return result


static func update_day(program: Dictionary, current_date: String,
		country_production: Variant = null, regional_infrastructure: Dictionary = {}) -> Dictionary:
	if program.is_empty() or program.get("status") != STATUS_ACTIVE \
			or not DomainDate.is_valid(current_date):
		return program.duplicate(true)
	var result := program.duplicate(true)
	if current_date <= str(result.deadline_date):
		match result.type:
			TYPE_COUNTRY_PRODUCTION:
				if country_production is int and country_production >= 0:
					result.current_value = country_production
					result.progress_basis_points = _progress_basis_points(
						country_production, result.baseline_value, result.target_value)
					if country_production >= result.target_value:
						_finish(result, STATUS_SUCCEEDED, current_date)
			TYPE_REGIONAL_DEVELOPMENT:
				for index in result.region_targets.size():
					var target: Dictionary = result.region_targets[index]
					var region_id: String = target.region_id
					var current: Variant = regional_infrastructure.get(region_id)
					if current is int and current >= 0 and current <= 100:
						target.current_value = current
						target.progress_basis_points = _progress_basis_points(
							current, target.baseline_value, target.target_value)
					result.region_targets[index] = target
				result.progress_basis_points = _average_region_progress(result.region_targets)
				result.current_value = result.progress_basis_points
				if result.progress_basis_points >= FULL_PROGRESS_BASIS_POINTS:
					_finish(result, STATUS_SUCCEEDED, current_date)
	else:
		_finish(result, STATUS_EXPIRED, str(result.deadline_date))
	return result


static func record_month(program: Dictionary, month_end_date: String, net_change_pln: int) -> Dictionary:
	if program.is_empty() or program.get("status") != STATUS_ACTIVE \
			or program.get("type") != TYPE_POSITIVE_MONTHLY_NET \
			or not DomainDate.is_valid(month_end_date) \
			or _month_start(month_end_date) < str(program.get("start_date", "")) \
			or month_end_date > str(program.get("deadline_date", "")):
		return program.duplicate(true)
	var result := program.duplicate(true)
	var last_counted: String = result.last_counted_month_end_date
	if not last_counted.is_empty() and month_end_date <= last_counted:
		return result
	result.consecutive_months = mini(MONTHLY_NET_TARGET,
		result.consecutive_months + 1 if net_change_pln >= 0 else 0)
	result.current_value = result.consecutive_months
	result.progress_basis_points = _progress_basis_points(
		result.current_value, 0, MONTHLY_NET_TARGET)
	result.last_counted_month_end_date = month_end_date
	if result.consecutive_months == MONTHLY_NET_TARGET:
		_finish(result, STATUS_SUCCEEDED, month_end_date)
	return result


static func cancel(program: Dictionary, current_date: String) -> Dictionary:
	if program.is_empty() or program.get("status") != STATUS_ACTIVE \
			or not DomainDate.is_valid(current_date) or current_date > str(program.get("deadline_date", "")):
		return program.duplicate(true)
	var result := program.duplicate(true)
	_finish(result, STATUS_CANCELLED, current_date)
	return result


static func is_valid(program: Variant, active_region_ids: Array[String], current_date: String,
		last_sequence: int) -> bool:
	if not program is Dictionary or last_sequence < 0 or not DomainDate.is_valid(current_date):
		return false
	if program.is_empty():
		return true
	if program.size() != 14 or not program.has_all(["program_id", "type", "status", "start_date",
			"deadline_date", "end_date", "baseline_value", "target_value", "current_value",
			"progress_basis_points", "unit", "consecutive_months",
			"last_counted_month_end_date", "region_targets"]):
		return false
	for key in ["program_id", "type", "status", "start_date", "deadline_date", "end_date",
			"unit", "last_counted_month_end_date"]:
		if not program.get(key) is String:
			return false
	for key in ["baseline_value", "target_value", "current_value", "progress_basis_points",
			"consecutive_months"]:
		if not program.get(key) is int:
			return false
	var sequence := _program_sequence(program.program_id)
	if sequence < 1 or sequence > last_sequence or program.type not in template_types() \
			or program.status not in [STATUS_ACTIVE, STATUS_SUCCEEDED, STATUS_EXPIRED, STATUS_CANCELLED] \
			or not DomainDate.is_valid(program.start_date) \
			or program.start_date > current_date \
			or program.deadline_date != deadline_for(program.start_date) \
			or not program.region_targets is Array \
			or program.progress_basis_points < 0 \
			or program.progress_basis_points > FULL_PROGRESS_BASIS_POINTS \
			or program.consecutive_months < 0 or program.consecutive_months > MONTHLY_NET_TARGET:
		return false
	var region_targets: Array = program.region_targets
	if program.type == TYPE_COUNTRY_PRODUCTION:
		var required_increase := _country_production_increase(program.baseline_value)
		if program.unit != "PLN/day" or program.baseline_value < 1 \
				or required_increase < 1 or program.baseline_value > 9223372036854775807 - required_increase \
				or program.target_value != program.baseline_value + required_increase \
				or program.current_value < 0 or program.consecutive_months != 0 \
				or not program.last_counted_month_end_date.is_empty() or not region_targets.is_empty() \
				or program.progress_basis_points != _progress_basis_points(
					program.current_value, program.baseline_value, program.target_value):
			return false
	elif program.type == TYPE_REGIONAL_DEVELOPMENT:
		if program.unit != "basis_points" or program.baseline_value != 0 \
				or program.target_value != FULL_PROGRESS_BASIS_POINTS \
				or program.consecutive_months != 0 \
				or not program.last_counted_month_end_date.is_empty() \
				or region_targets.size() != REGIONAL_TARGET_COUNT:
			return false
		var seen_ids := {}
		var expected_progress := 0
		var previous_baseline := -1
		var previous_region_id := ""
		for target in region_targets:
			if not target is Dictionary or target.size() != 5 \
					or not target.has_all(["region_id", "baseline_value", "target_value",
						"current_value", "progress_basis_points"]):
				return false
			var region_id: Variant = target.get("region_id")
			var baseline: Variant = target.get("baseline_value")
			var target_value: Variant = target.get("target_value")
			var current_value: Variant = target.get("current_value")
			var region_progress: Variant = target.get("progress_basis_points")
			if not region_id is String or region_id.is_empty() or seen_ids.has(region_id) \
					or not active_region_ids.has(region_id) or not baseline is int \
					or not target_value is int or not current_value is int \
					or not region_progress is int or baseline < 0 or baseline > 100 \
					or target_value != mini(100, baseline + REGIONAL_GAIN_POINTS) \
					or current_value < 0 or current_value > 100 \
					or region_progress != _progress_basis_points(current_value, baseline, target_value) \
					or (previous_baseline >= 0 and (baseline < previous_baseline \
						or (baseline == previous_baseline and region_id < previous_region_id))):
				return false
			seen_ids[region_id] = true
			previous_baseline = baseline
			previous_region_id = region_id
			expected_progress += region_progress
		expected_progress = roundi(float(expected_progress) / float(region_targets.size()))
		if program.current_value != expected_progress \
				or program.progress_basis_points != expected_progress:
			return false
	else:
		if program.unit != "months" or program.baseline_value != 0 \
				or program.target_value != MONTHLY_NET_TARGET \
				or program.current_value != program.consecutive_months or not region_targets.is_empty() \
				or program.progress_basis_points != _progress_basis_points(
					program.current_value, 0, MONTHLY_NET_TARGET):
			return false
		if not program.last_counted_month_end_date.is_empty() \
				and (not DomainDate.is_valid(program.last_counted_month_end_date) \
					or _month_start(program.last_counted_month_end_date) < program.start_date \
					or program.last_counted_month_end_date > program.deadline_date \
					or program.last_counted_month_end_date > current_date \
					or not _is_month_end(program.last_counted_month_end_date)):
			return false
		if program.last_counted_month_end_date.is_empty() and program.current_value != 0:
			return false
	if program.status == STATUS_ACTIVE:
		return program.end_date.is_empty() and current_date <= program.deadline_date
	if not DomainDate.is_valid(program.end_date) or program.end_date < program.start_date \
			or program.end_date > current_date:
		return false
	if program.status == STATUS_SUCCEEDED:
		return program.end_date <= program.deadline_date \
			and program.progress_basis_points == FULL_PROGRESS_BASIS_POINTS \
			and program.current_value >= program.target_value
	if program.status == STATUS_EXPIRED:
		return current_date > program.deadline_date and program.end_date == program.deadline_date \
			and program.progress_basis_points < FULL_PROGRESS_BASIS_POINTS
	return program.end_date <= program.deadline_date


static func remaining_days(program: Dictionary, current_date: String) -> int:
	if program.is_empty() or program.get("status") != STATUS_ACTIVE \
			or not DomainDate.is_valid(current_date):
		return 0
	return maxi(0, DomainDate.ordinal_day(program.deadline_date) - DomainDate.ordinal_day(current_date))


static func _finish(program: Dictionary, status: String, end_date: String) -> void:
	program.status = status
	program.end_date = end_date


static func _average_region_progress(region_targets: Array) -> int:
	if region_targets.is_empty():
		return 0
	var total := 0
	var all_targets_achieved := true
	for target in region_targets:
		total += int(target.get("progress_basis_points", 0))
		if int(target.get("current_value", 0)) < int(target.get("target_value", 0)):
			all_targets_achieved = false
	if all_targets_achieved:
		return FULL_PROGRESS_BASIS_POINTS
	return mini(roundi(float(total) / float(region_targets.size())),
		FULL_PROGRESS_BASIS_POINTS - 1)


static func _progress_basis_points(current: int, baseline: int, target: int) -> int:
	if current >= target:
		return FULL_PROGRESS_BASIS_POINTS
	if target <= baseline:
		return 0
	if current <= baseline:
		return 0
	var ratio := clampf(float(current - baseline) / float(target - baseline), 0.0, 1.0)
	return clampi(roundi(ratio * FULL_PROGRESS_BASIS_POINTS), 0,
		FULL_PROGRESS_BASIS_POINTS - 1)


static func _country_production_increase(baseline: int) -> int:
	if baseline <= 0:
		return 0
	var quotient: int = baseline * COUNTRY_PRODUCTION_GROWTH_NUMERATOR \
		/ COUNTRY_PRODUCTION_GROWTH_DENOMINATOR
	if baseline % COUNTRY_PRODUCTION_GROWTH_DENOMINATOR != 0:
		quotient += 1
	return maxi(1, quotient)


static func _program_sequence(program_id: Variant) -> int:
	if not program_id is String or not program_id.begins_with("development-program-"):
		return -1
	var suffix: String = program_id.trim_prefix("development-program-")
	if suffix.length() != 8 or not suffix.is_valid_int():
		return -1
	var sequence := suffix.to_int()
	return sequence if sequence >= 1 and suffix == str(sequence).pad_zeros(8) else -1


static func _is_month_end(date: String) -> bool:
	var parts := date.split("-")
	return parts.size() == 3 and parts[2].to_int() == DomainDate.days_in_month(
		parts[0].to_int(), parts[1].to_int())


static func _month_start(date: String) -> String:
	return date.substr(0, 7) + "-01" if DomainDate.is_valid(date) else ""
