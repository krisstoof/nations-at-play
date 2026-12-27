extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")

const SCHEMA_VERSION := 1
const SCALE_MIN := 0.0
const SCALE_MAX := 100.0
const BASE_APPROVAL := 50.0
const BASE_TRUST := 50.0
const BASE_STABILITY := 70.0
const TENSION_GAP_THRESHOLD := 10.0
const TENSION_DAYS_PER_STEP := 7
const TENSION_STABILITY_LOSS := 5.0
const FULFILLED_COMMITMENT_GAIN := 5.0
const MAX_HISTORY := 100

const HOUSING_GROUP_ID := "housing_seekers"
const REGIONAL_GROUP_ID := "regional_commuters"
const DECISION_ID := "regional_housing_vs_transport"


static func canonicalize(value: Variant) -> Variant:
	if value is Dictionary:
		var result := {}
		var keys: Array = value.keys()
		keys.sort()
		for key in keys:
			result[key] = canonicalize(value[key])
		return result
	if value is Array:
		var result: Array = []
		for element in value:
			result.append(canonicalize(element))
		return result
	return value


static func create_state(housing_region_id: String, regional_region_id: String,
		current_date: String, housing_population: int, housing_capacity: int,
		regional_infrastructure: int) -> Dictionary:
	if housing_region_id.is_empty() or regional_region_id.is_empty() \
			or housing_region_id == regional_region_id or not DomainDate.is_valid(current_date) \
			or housing_population < 0 or housing_capacity <= 0 \
			or regional_infrastructure < 0 or regional_infrastructure > 100:
		return {}
	var groups := [
		_group(HOUSING_GROUP_ID, "Gospodarstwa szukające mieszkań", housing_region_id,
			_housing_satisfaction(housing_population, housing_capacity),
			"Wolna pojemność mieszkaniowa / pojemność regionu"),
		_group(REGIONAL_GROUP_ID, "Dojazdy i firmy regionalne", regional_region_id,
			float(regional_infrastructure), "Bieżący indeks infrastruktury regionu")
	]
	var initial_approval := (float(groups[0].support) + float(groups[1].support)) / 2.0
	return {
		"schema_version": SCHEMA_VERSION,
		"housing_region_id": housing_region_id,
		"regional_region_id": regional_region_id,
		"last_updated_date": current_date,
		"groups": groups,
		"metrics": {
			"government_approval": _metric(initial_approval,
				"Średnia poparcia obu grup; waga równa, nie jest udziałem głosów."),
			"trust": _metric(BASE_TRUST,
				"Baza 50 pkt + 5 pkt za każde ukończone zobowiązanie, maksymalnie 100."),
			"stability": _metric(BASE_STABILITY,
				"Baza 70 pkt; luka poparcia co najmniej 10 pkt tworzy napięcie."),
		},
		"tension_days": 0,
		"decision_sequence": 0,
		"decision_history": [],
	}


static func group_state(group_id: String, name: String, region_id: String,
		satisfaction: float, source: String) -> Dictionary:
	return _group(group_id, name, region_id, satisfaction, source)


static func satisfaction_for_housing(population: int, capacity: int) -> float:
	if population < 0 or capacity <= 0:
		return 0.0
	return _score(_housing_satisfaction(population, capacity))


static func satisfaction_for_infrastructure(index: int) -> float:
	return float(clampi(index, 0, 100))


static func update(state: Dictionary, current_date: String, housing_population: int,
		housing_capacity: int, regional_infrastructure: int,
		alternative_status: String, count_simulation_day: bool = true) -> Dictionary:
	if state.is_empty() or not DomainDate.is_valid(current_date):
		return {}
	var result := state.duplicate(true)
	var groups: Array = result.get("groups", [])
	if groups.size() != 2 or not groups[0] is Dictionary or not groups[1] is Dictionary:
		return {}
	var housing_group: Dictionary = groups[0].duplicate(true)
	var regional_group: Dictionary = groups[1].duplicate(true)
	housing_group.satisfaction = satisfaction_for_housing(housing_population, housing_capacity)
	regional_group.satisfaction = satisfaction_for_infrastructure(regional_infrastructure)
	var active_decision: Dictionary = _latest_decision(result)
	var decision_active: bool = not active_decision.is_empty() \
		and active_decision.get("status") in ["IN_PROGRESS", "COMPLETED"]
	var selected_option: String = str(active_decision.get("selected_option", "A"))
	var housing_bonus := 6.0 if decision_active and selected_option == "A" else 0.0
	var regional_bonus := 6.0 if decision_active and selected_option == "B" else 0.0
	if not active_decision.is_empty():
		if alternative_status in ["IN_PROGRESS", "COMPLETED"]:
			if selected_option == "A":
				regional_bonus = 6.0
			else:
				housing_bonus = 6.0
		elif alternative_status == "DELAYED_BUDGET":
			if selected_option == "A":
				regional_bonus = -6.0
			else:
				housing_bonus = -6.0
	housing_group.support = _score(BASE_APPROVAL
		+ (float(housing_group.satisfaction) - 50.0) * 0.1 + housing_bonus)
	regional_group.support = _score(BASE_APPROVAL
		+ (float(regional_group.satisfaction) - 50.0) * 0.1 + regional_bonus)
	housing_group.support_reason = _support_reason("housing", selected_option,
		decision_active, alternative_status)
	regional_group.support_reason = _support_reason("regional", selected_option,
		decision_active, alternative_status)
	housing_group.support_source = "Warunki mieszkaniowe i skutek decyzji; wagi testowe."
	regional_group.support_source = "Infrastruktura regionu i dostępność alternatywy; wagi testowe."
	result.groups = [housing_group, regional_group]
	var support_gap := absf(float(housing_group.support) - float(regional_group.support))
	if count_simulation_day:
		if support_gap >= TENSION_GAP_THRESHOLD:
			result.tension_days = int(result.get("tension_days", 0)) + 1
		else:
			result.tension_days = maxi(0, int(result.get("tension_days", 0)) - 1)
	var approval := (float(housing_group.support) + float(regional_group.support)) / 2.0
	var completed_commitments := _completed_commitments(result)
	var trust := minf(SCALE_MAX, BASE_TRUST + completed_commitments * FULFILLED_COMMITMENT_GAIN)
	var stability_loss := floori(int(result.tension_days) / TENSION_DAYS_PER_STEP) \
		* TENSION_STABILITY_LOSS
	result.metrics = {
		"government_approval": _metric(approval,
			"Średnia poparcia obu grup; waga równa, nie jest udziałem głosów."),
		"trust": _metric(trust,
			"Baza 50 pkt + 5 pkt za każde ukończone zobowiązanie, maksymalnie 100."),
		"stability": _metric(BASE_STABILITY - stability_loss,
			"Baza 70 pkt; luka poparcia ≥10 pkt, −5 pkt po 7 kolejnych dniach napięcia."),
	}
	result.last_updated_date = current_date
	return result


static func append_decision(state: Dictionary, record: Dictionary) -> Dictionary:
	if state.is_empty() or record.is_empty():
		return {}
	var result := state.duplicate(true)
	var history: Array = result.get("decision_history", []).duplicate(true)
	history.append(record.duplicate(true))
	while history.size() > MAX_HISTORY:
		history.pop_front()
	result.decision_history = history
	result.decision_sequence = int(result.get("decision_sequence", 0)) + 1
	return result


static func replace_decision(state: Dictionary, decision_id: String,
		updated: Dictionary) -> Dictionary:
	if state.is_empty() or decision_id.is_empty() or updated.is_empty():
		return state.duplicate(true)
	var result := state.duplicate(true)
	var history: Array = result.get("decision_history", []).duplicate(true)
	for index in history.size():
		var current: Variant = history[index]
		if current is Dictionary and current.get("decision_id") == decision_id:
			history[index] = updated.duplicate(true)
			result.decision_history = history
			return result
	return result


static func is_valid(state: Variant, active_region_ids: Array[String],
		current_date: String) -> bool:
	if not state is Dictionary or state.size() != 9 \
			or not state.has_all(["schema_version", "housing_region_id", "regional_region_id",
			"last_updated_date", "groups", "metrics", "tension_days", "decision_sequence",
			"decision_history"]):
		return false
	if state.get("schema_version") != SCHEMA_VERSION \
			or not state.get("housing_region_id") is String \
			or not state.get("regional_region_id") is String \
			or not active_region_ids.has(state.housing_region_id) \
			or not active_region_ids.has(state.regional_region_id) \
			or state.housing_region_id == state.regional_region_id \
			or not DomainDate.is_valid(state.get("last_updated_date", "")) \
			or state.last_updated_date > current_date \
			or not state.get("tension_days") is int or state.tension_days < 0 \
			or not state.get("decision_sequence") is int or state.decision_sequence < 0 \
			or not state.get("groups") is Array or state.groups.size() != 2 \
			or not state.get("metrics") is Dictionary \
			or not state.get("decision_history") is Array \
			or state.decision_history.size() > MAX_HISTORY:
		return false
	var expected_ids := [HOUSING_GROUP_ID, REGIONAL_GROUP_ID]
	for index in 2:
		var group: Variant = state.groups[index]
		if not group is Dictionary or not group.has_all(["group_id", "name", "region_id",
				"satisfaction", "support", "source", "support_source", "support_reason"]):
			return false
		var expected_region_id: String = state.housing_region_id \
			if index == 0 else state.regional_region_id
		if group.group_id != expected_ids[index] or not group.get("name") is String \
				or not group.get("region_id") is String \
				or group.region_id != expected_region_id:
			return false
		for key in ["satisfaction", "support"]:
			if not (group.get(key) is float or group.get(key) is int) \
					or float(group[key]) < SCALE_MIN or float(group[key]) > SCALE_MAX:
				return false
		for key in ["source", "support_source", "support_reason"]:
			if not group.get(key) is String:
				return false
	for key in ["government_approval", "trust", "stability"]:
		var metric: Variant = state.metrics.get(key)
		if not metric is Dictionary or not metric.has_all(["score", "unit", "minimum", "maximum", "source"]) \
				or not (metric.score is float or metric.score is int) \
				or metric.score < SCALE_MIN or metric.score > SCALE_MAX \
				or metric.unit != "points" or metric.minimum != SCALE_MIN \
				or metric.maximum != SCALE_MAX or not metric.source is String:
			return false
	var seen := {}
	for record in state.decision_history:
		if not _is_valid_decision(record, active_region_ids, current_date,
				state.housing_region_id, state.regional_region_id):
			return false
		if seen.has(record.decision_id):
			return false
		seen[record.decision_id] = true
		var sequence: int = str(record.decision_id).trim_prefix("political-decision-").to_int()
		if sequence > state.decision_sequence:
			return false
	return true


static func _is_valid_decision(record: Variant, active_region_ids: Array[String],
		current_date: String, housing_region_id: String,
		regional_region_id: String) -> bool:
	if not record is Dictionary or not record.has_all(["decision_id", "choice_id", "selected_option", "date",
			"author", "region_id", "investment_order_id", "investment_type_id",
			"investment_scale", "cost_pln", "expected_completion_date",
			"status", "source", "alternative_region_id", "alternative_type_id",
			"alternative_scale", "alternative_cost_pln", "alternative_status",
			"alternative_delay_days", "actual_refund_pln", "result_date"]):
		return false
	for key in ["decision_id", "choice_id", "selected_option", "date", "author", "region_id",
			"investment_order_id", "investment_type_id", "investment_scale",
			"expected_completion_date", "status", "source",
			"alternative_region_id", "alternative_type_id", "alternative_scale",
			"alternative_status", "result_date"]:
		if not record.get(key) is String:
			return false
	if not record.decision_id.begins_with("political-decision-") \
			or record.decision_id.trim_prefix("political-decision-").to_int() < 1 \
			or record.choice_id != DECISION_ID \
			or record.selected_option not in ["A", "B"] \
			or record.region_id != (housing_region_id if record.selected_option == "A" else regional_region_id) \
			or record.alternative_region_id != (regional_region_id if record.selected_option == "A" else housing_region_id) \
			or record.investment_type_id != ("HOUSING" if record.selected_option == "A" else "TRANSPORT") \
			or record.investment_scale != ("MEDIUM" if record.selected_option == "A" else "LARGE") \
			or record.alternative_type_id != ("TRANSPORT" if record.selected_option == "A" else "HOUSING") \
			or record.alternative_scale != ("LARGE" if record.selected_option == "A" else "MEDIUM") \
			or not DomainDate.is_valid(record.date) or record.date > current_date \
			or not active_region_ids.has(record.region_id) \
			or not active_region_ids.has(record.alternative_region_id) \
			or record.region_id == record.alternative_region_id \
			or not DomainDate.is_valid(record.expected_completion_date) \
			or record.expected_completion_date < record.date \
			or record.status not in ["IN_PROGRESS", "COMPLETED", "CANCELLED"] \
			or record.alternative_status not in ["AVAILABLE", "DELAYED_BUDGET", "IN_PROGRESS", "COMPLETED", "CANCELLED", "UNAVAILABLE"] \
			or (record.status == "IN_PROGRESS" and not record.result_date.is_empty()) \
			or (record.status in ["COMPLETED", "CANCELLED"] and record.result_date.is_empty()) \
			or (not record.result_date.is_empty() and (not DomainDate.is_valid(record.result_date) \
				or record.result_date < record.date or record.result_date > current_date)):
		return false
	for key in ["alternative_order_id", "alternative_start_date",
			"alternative_expected_completion_date", "alternative_result_date",
			"alternative_delay_started_date", "alternative_available_again_date",
			"alternative_unavailable_reason"]:
		if record.has(key) and not record[key] is String:
			return false
	for key in ["alternative_delay_caused_by_decision", "alternative_delay_closed"]:
		if record.has(key) and not record[key] is bool:
			return false
	for key in ["cost_pln", "alternative_cost_pln", "alternative_delay_days", "actual_refund_pln",
			"alternative_actual_refund_pln", "alternative_net_cost_pln"]:
		if not record.get(key, 0) is int or record.get(key, 0) < 0:
			return false
	if record.cost_pln <= 0 or record.alternative_cost_pln <= 0 \
			or record.author.is_empty() or record.investment_order_id.is_empty() \
			or record.actual_refund_pln > record.cost_pln \
			or record.get("alternative_actual_refund_pln", 0) > record.alternative_cost_pln:
		return false
	var alternative_start_date: String = str(record.get("alternative_start_date", ""))
	var alternative_order_id: String = str(record.get("alternative_order_id", ""))
	var alternative_expected_completion_date: String = str(
		record.get("alternative_expected_completion_date", ""))
	var alternative_result_date: String = str(record.get("alternative_result_date", ""))
	var delay_started_date: String = str(record.get("alternative_delay_started_date", ""))
	var available_again_date: String = str(record.get("alternative_available_again_date", ""))
	for date_value in [alternative_start_date, alternative_result_date,
			delay_started_date, available_again_date]:
		if not date_value.is_empty() and (not DomainDate.is_valid(date_value)
				or date_value < record.date or date_value > current_date):
			return false
	if not alternative_expected_completion_date.is_empty() \
			and (not DomainDate.is_valid(alternative_expected_completion_date)
				or alternative_expected_completion_date < record.date
				or (not alternative_start_date.is_empty()
					and alternative_expected_completion_date < alternative_start_date)):
		return false
	if record.alternative_status in ["IN_PROGRESS", "COMPLETED", "CANCELLED"] \
			and (alternative_order_id.is_empty() or alternative_start_date.is_empty()
				or alternative_expected_completion_date.is_empty()):
		return false
	if record.alternative_status in ["COMPLETED", "CANCELLED"] \
			and alternative_result_date.is_empty():
		return false
	if record.alternative_status == "IN_PROGRESS" and not alternative_result_date.is_empty():
		return false
	if not alternative_result_date.is_empty() \
			and record.alternative_status not in ["COMPLETED", "CANCELLED"]:
		return false
	return true


static func _latest_decision(state: Dictionary) -> Dictionary:
	var history: Array = state.get("decision_history", [])
	if history.is_empty() or not history.back() is Dictionary:
		return {}
	return history.back().duplicate(true)


static func _completed_commitments(state: Dictionary) -> int:
	var count := 0
	for record: Dictionary in state.get("decision_history", []):
		if record.get("status") == "COMPLETED":
			count += 1
		if record.get("alternative_status") == "COMPLETED":
			count += 1
	return count


static func _group(group_id: String, name: String, region_id: String,
		satisfaction: float, source: String) -> Dictionary:
	return {"group_id": group_id, "name": name, "region_id": region_id,
		"satisfaction": _score(satisfaction),
		"support": _score(BASE_APPROVAL + (satisfaction - 50.0) * 0.1),
		"source": source, "support_source": "Skala testowa 0–100 pkt.",
		"support_reason": "Brak decyzji administracyjnej w tym dniu."}


static func _metric(score: float, source: String) -> Dictionary:
	return {"score": _score(score), "unit": "points", "minimum": SCALE_MIN,
		"maximum": SCALE_MAX, "source": source}


static func _housing_satisfaction(population: int, capacity: int) -> float:
	if capacity <= 0:
		return 0.0
	var free_capacity := maxi(0, capacity - population)
	return float(free_capacity) * 100.0 / float(capacity)


static func _score(value: float) -> float:
	return roundf(clampf(value, SCALE_MIN, SCALE_MAX) * 10.0) / 10.0


static func _support_reason(group_type: String, selected_option: String,
		decision_active: bool, alternative_status: String) -> String:
	if group_type == "housing" and decision_active and selected_option == "A":
		return "Rząd zatwierdził projekt mieszkaniowy w tym regionie (+6 pkt skali testowej)."
	if group_type == "regional" and decision_active and selected_option == "B":
		return "Rząd zatwierdził projekt transportowy w tym regionie (+6 pkt skali testowej)."
	if group_type == "housing" and selected_option == "B" and alternative_status == "DELAYED_BUDGET":
		return "Potwierdzony wydatek chwilowo blokuje dostępny projekt mieszkaniowy (−6 pkt skali testowej)."
	if group_type == "regional" and selected_option == "A" and alternative_status == "DELAYED_BUDGET":
		return "Potwierdzony wydatek chwilowo blokuje dostępny projekt transportowy (−6 pkt skali testowej)."
	if group_type == "housing" and selected_option == "B" \
			and alternative_status in ["IN_PROGRESS", "COMPLETED"]:
		return "Projekt mieszkaniowy jest finansowany lub ukończony (+6 pkt skali testowej)."
	if group_type == "regional" and selected_option == "A" \
			and alternative_status in ["IN_PROGRESS", "COMPLETED"]:
		return "Projekt transportowy jest finansowany lub ukończony (+6 pkt skali testowej)."
	return "Wynik wynika z warunków regionu; brak dodatkowej reakcji na wybór."
