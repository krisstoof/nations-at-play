extends RefCounted
class_name InvestmentEffectPresentation

const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")


static func project_type_name(type_id: String) -> String:
	return {
		"TRANSPORT": "Transport",
		"ECONOMIC_SITE": "Teren inwestycyjny",
		"HOUSING": "Mieszkania",
	}.get(type_id, "Inwestycja")


static func scale_name(scale_id: String) -> String:
	return {
		"SMALL": "Mała",
		"MEDIUM": "Średnia",
		"LARGE": "Duża",
	}.get(scale_id, "Inwestycja")


static func report_effect_delta(report: Dictionary) -> Variant:
	var type_id := str(report.get("investment_type_id", InvestmentConfig.DEFAULT_PROJECT_TYPE_ID))
	match type_id:
		"TRANSPORT":
			return int(report.get("infrastructure_after", 0)) - int(report.get("infrastructure_before", 0))
		"ECONOMIC_SITE":
			return int(report.get("employment_bonus_after_bps", 0)) \
				- int(report.get("employment_bonus_before_bps", 0))
		"HOUSING":
			var before: Variant = report.get("housing_capacity_before_people")
			var after: Variant = report.get("housing_capacity_after_people")
			if before is int and after is int:
				return after - before
			return null
	return null


static func report_effect_text(report: Dictionary) -> String:
	var type_id := str(report.get("investment_type_id", InvestmentConfig.DEFAULT_PROJECT_TYPE_ID))
	var delta: Variant = report_effect_delta(report)
	if delta == null:
		return "Brak danych o efekcie projektu"
	var value := signed_number(int(delta))
	match type_id:
		"TRANSPORT":
			return "%s pkt infrastruktury" % value
		"ECONOMIC_SITE":
			return "%s pb bonusu zatrudnienia" % value
		"HOUSING":
			return "%s miejsc mieszkaniowych" % value
	return "Brak danych o efekcie projektu"


static func map_marker_caption(report: Dictionary) -> String:
	var type_id := str(report.get("investment_type_id", InvestmentConfig.DEFAULT_PROJECT_TYPE_ID))
	var delta: Variant = report_effect_delta(report)
	if delta == null:
		return "Efekt projektu\nBrak danych"
	var value := signed_number(int(delta))
	match type_id:
		"TRANSPORT":
			return "%s pkt\nInfrastruktura" % value
		"ECONOMIC_SITE":
			return "%s pb\nBonus zatrudnienia" % value
		"HOUSING":
			return "%s miejsc\nPojemność mieszkaniowa" % value
	return "Efekt projektu\nBrak danych"


static func signed_number(value: int) -> String:
	if value > 0:
		return "+%s" % value
	if value < 0:
		return "−%s" % absi(value)
	return "0"
