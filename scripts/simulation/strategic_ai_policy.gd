extends RefCounted
class_name StrategicAiPolicy

const DomainDate = preload("res://scripts/domain/domain_date.gd")

const GOAL_SOCIAL_STABILITY := "social_stability"
const GOAL_REGIONAL_DEVELOPMENT := "regional_development"
const GOAL_DIPLOMATIC_SECURITY := "diplomatic_security"
const GOAL_IDS := [GOAL_SOCIAL_STABILITY, GOAL_REGIONAL_DEVELOPMENT,
	GOAL_DIPLOMATIC_SECURITY]
const RISK_TOLERANCE_MIN := 0
const RISK_TOLERANCE_MAX := 100
const SCORE_MIN := 0
const SCORE_MAX := 100
const RNG_MODULUS := 2_147_483_647
const RNG_MULTIPLIER := 48_271
const ACTION_COST_PENALTY_MAX := 20
const MAX_DECISION_HISTORY := 500
const MANDATE_STATUSES := ["PENDING", "WAITING_FOR_RESOURCES", "COMPLETED",
	"ESCALATED", "EXPIRED", "BLOCKED", "CANCELLED"]
const DECISION_OUTCOMES := ["EXECUTED", "WAITED", "ESCALATED", "EXPIRED", "BLOCKED"]


static func default_profile(country_id: String) -> Dictionary:
	if country_id.strip_edges().is_empty():
		return {}
	return {"country_id": country_id,
		"goal_weights": {
			GOAL_SOCIAL_STABILITY: 40,
			GOAL_REGIONAL_DEVELOPMENT: 35,
			GOAL_DIPLOMATIC_SECURITY: 25,
		},
		"risk_tolerance": 50,
		"profile_source": "balanced_scenario_default"}


static func create_state(country_ids: Array, seed: int) -> Dictionary:
	var profiles := {}
	for country_id_value in country_ids:
		if not country_id_value is String or country_id_value.is_empty() \
				or profiles.has(country_id_value):
			return {}
		profiles[country_id_value] = default_profile(country_id_value)
	if profiles.is_empty():
		return {}
	var normalized_seed := normalize_seed(seed)
	return {"schema_version": 1,
		"seed": normalized_seed,
		"rng_state": normalized_seed,
		"profiles": profiles,
		"mandate_sequence": 0,
		"decision_sequence": 0,
		"active_mandate": {},
		"decision_history": []}


static func is_valid_state(value: Variant, country_ids: Array,
		player_country_id: String, active_region_ids: Array[String],
		current_date: String) -> bool:
	if not value is Dictionary or value.size() != 8 \
			or not value.has_all(["schema_version", "seed", "rng_state", "profiles",
			"mandate_sequence", "decision_sequence", "active_mandate", "decision_history"]):
		return false
	if value.schema_version != 1 or not value.seed is int or value.seed < 1 \
			or value.seed >= RNG_MODULUS or not value.rng_state is int \
			or value.rng_state < 1 or value.rng_state >= RNG_MODULUS \
			or not value.profiles is Dictionary or value.profiles.size() != country_ids.size() \
			or not value.mandate_sequence is int or value.mandate_sequence < 0 \
			or not value.decision_sequence is int or value.decision_sequence < 0 \
			or not value.active_mandate is Dictionary or not value.decision_history is Array \
			or value.decision_history.size() > MAX_DECISION_HISTORY:
		return false
	for country_id_value in country_ids:
		if not country_id_value is String or not value.profiles.has(country_id_value):
			return false
		var profile: Variant = value.profiles[country_id_value]
		if not is_valid_profile(profile) or profile.country_id != country_id_value:
			return false
	var mandate: Dictionary = value.active_mandate
	if not mandate.is_empty() and not _is_valid_saved_mandate(mandate,
			player_country_id, current_date):
		return false
	var seen_ids := {}
	var greatest_decision := 0
	for record_value in value.decision_history:
		if not record_value is Dictionary or not _is_valid_decision_record(
				record_value, value.profiles, active_region_ids, current_date):
			return false
		var decision_id: String = record_value.decision_id
		if seen_ids.has(decision_id):
			return false
		seen_ids[decision_id] = true
		greatest_decision = maxi(greatest_decision, _sequence_number(decision_id, "ai-decision-"))
	return greatest_decision <= value.decision_sequence


static func is_valid_profile(profile: Variant) -> bool:
	if not profile is Dictionary or not profile.has_all(["country_id", "goal_weights",
			"risk_tolerance", "profile_source"]):
		return false
	if not profile.country_id is String or profile.country_id.strip_edges().is_empty() \
			or not profile.goal_weights is Dictionary \
			or not profile.risk_tolerance is int \
			or profile.risk_tolerance < RISK_TOLERANCE_MIN \
			or profile.risk_tolerance > RISK_TOLERANCE_MAX \
			or not profile.profile_source is String or profile.profile_source.is_empty():
		return false
	var weight_total := 0
	for goal_id in profile.goal_weights:
		var weight: Variant = profile.goal_weights[goal_id]
		if not goal_id is String or not GOAL_IDS.has(goal_id) \
				or not weight is int or weight < 0 or weight > 100:
			return false
		weight_total += weight
	return weight_total > 0


static func select_highest_scored(scored_actions: Array, seed: int) -> Dictionary:
	var best_score := -9223372036854775807
	var best_actions: Array[Dictionary] = []
	var seen_ids := {}
	for action_value in scored_actions:
		if not action_value is Dictionary or not action_value.get("action_id") is String \
				or action_value.action_id.is_empty() or not action_value.get("score") is int \
				or seen_ids.has(action_value.action_id):
			return {"success": false, "reason": "invalid_scored_action"}
		seen_ids[action_value.action_id] = true
		var score: int = action_value.score
		if score > best_score:
			best_score = score
			best_actions.clear()
			best_actions.append(action_value.duplicate(true))
		elif score == best_score:
			best_actions.append(action_value.duplicate(true))
	if best_actions.is_empty():
		return {"success": false, "reason": "no_scored_actions"}
	var next_state := normalize_seed(seed)
	var selected_index := 0
	if best_actions.size() > 1:
		next_state = _next_random_state(next_state)
		selected_index = next_state % best_actions.size()
	return {"success": true,
		"selected_action": best_actions[selected_index].duplicate(true),
		"best_actions": best_actions,
		"tie_count": best_actions.size(),
		"rng_state": next_state}


static func plan(profile: Dictionary, actions: Array, resources_pln: int,
		mandate: Dictionary = {}, current_date: String = "", rng_state: int = 1) -> Dictionary:
	if not is_valid_profile(profile) or resources_pln < 0 \
			or (not current_date.is_empty() and not DomainDate.is_valid(current_date)):
		return {"success": false, "reason": "invalid_plan_input"}
	if not mandate.is_empty() and not is_valid_mandate(mandate, profile, current_date):
		return {"success": false, "reason": "invalid_mandate"}
	var scored_actions: Array[Dictionary] = []
	var rejected_actions: Array[Dictionary] = []
	var seen_ids := {}
	var has_wait := false
	for action_value in actions:
		if not action_value is Dictionary or not action_value.get("action_id") is String \
				or action_value.action_id.is_empty() or seen_ids.has(action_value.action_id):
			return {"success": false, "reason": "invalid_action"}
		seen_ids[action_value.action_id] = true
		if action_value.action_id == "wait":
			has_wait = true
		var action: Dictionary = action_value.duplicate(true)
		var reason := "" if action.action_id == "wait" else _rejection_reason(
			action, resources_pln, mandate, current_date)
		if not reason.is_empty():
			rejected_actions.append({"action_id": action.action_id,
				"reason": reason, "cost_pln": int(action.get("cost_pln", 0)),
				"region_id": str(action.get("region_id", "")),
				"executor_id": str(action.get("executor_id", ""))})
			continue
		var score_result := _score_action(action, profile, resources_pln, mandate)
		if not score_result.success:
			return {"success": false, "reason": score_result.reason}
		action["score"] = score_result.score
		action["score_breakdown"] = score_result.breakdown
		scored_actions.append(action)
	if not has_wait:
		var wait_action := {"action_id": "wait", "cost_pln": 0,
			"goal_impacts": {}, "risk_score": 0, "permitted": true}
		for goal_id in profile.goal_weights:
			wait_action.goal_impacts[goal_id] = 50
		var wait_score := _score_action(wait_action, profile, resources_pln, mandate)
		wait_action["score"] = wait_score.score
		wait_action["score_breakdown"] = wait_score.breakdown
		scored_actions.append(wait_action)
	var selection := select_highest_scored(scored_actions, rng_state)
	if not selection.success:
		return selection
	var selected: Dictionary = selection.selected_action
	var alternative: Dictionary = {}
	for action: Dictionary in scored_actions:
		if action.action_id != selected.action_id and (alternative.is_empty()
				or int(action.score) > int(alternative.score)):
			alternative = action
	return {"success": true,
		"country_id": str(profile.country_id),
		"goal_id": _primary_goal(profile, mandate),
		"selected_action": selected,
		"rejected_alternative": alternative,
		"scored_actions": scored_actions,
		"rejected_actions": rejected_actions,
		"tie_count": selection.tie_count,
		"rng_state": selection.rng_state}


static func is_valid_mandate(mandate: Dictionary, profile: Dictionary,
		current_date: String) -> bool:
	if not mandate.has_all(["goal_id", "region_id", "executor_id", "limit_pln",
			"deadline_date"]):
		return false
	if not mandate.goal_id is String or not profile.goal_weights.has(mandate.goal_id) \
			or not mandate.region_id is String or mandate.region_id.is_empty() \
			or not mandate.executor_id is String or mandate.executor_id.is_empty() \
			or not mandate.limit_pln is int or mandate.limit_pln < 0 \
			or not mandate.deadline_date is String or not DomainDate.is_valid(mandate.deadline_date):
		return false
	return current_date.is_empty() or DomainDate.is_valid(current_date)


static func _is_valid_saved_mandate(mandate: Dictionary, country_id: String,
		current_date: String) -> bool:
	if mandate.size() != 11 or not mandate.has_all(["mandate_id", "country_id", "goal_id",
			"region_id", "executor_id", "limit_pln", "deadline_date", "created_date",
			"status", "last_wait_reason", "decision_id"]):
		return false
	if not mandate.mandate_id is String or _sequence_number(mandate.mandate_id, "ai-mandate-") < 1 \
			or not mandate.country_id is String or mandate.country_id != country_id \
			or not mandate.goal_id is String or not GOAL_IDS.has(mandate.goal_id) \
			or not mandate.region_id is String or mandate.region_id.is_empty() \
			or not mandate.executor_id is String or mandate.executor_id.is_empty() \
			or not mandate.limit_pln is int or mandate.limit_pln < 0 \
			or not mandate.deadline_date is String or not DomainDate.is_valid(mandate.deadline_date) \
			or not mandate.created_date is String or not DomainDate.is_valid(mandate.created_date) \
			or mandate.created_date > current_date or mandate.created_date > mandate.deadline_date \
			or not mandate.status is String or not MANDATE_STATUSES.has(mandate.status) \
			or not mandate.last_wait_reason is String or not mandate.decision_id is String:
		return false
	return mandate.decision_id.is_empty() or _sequence_number(mandate.decision_id,
		"ai-decision-") > 0


static func _is_valid_decision_record(record: Dictionary, profiles: Dictionary,
		active_region_ids: Array[String], current_date: String) -> bool:
	if record.size() not in [14, 15, 16] or not record.has_all(["decision_id", "date", "country_id",
			"goal_id", "action_id", "region_id", "rationale", "rejected_alternative",
			"cost_pln", "outcome", "mandate_id", "selected_score", "rng_state_before",
			"rng_state_after"]):
		return false
	if not record.decision_id is String or _sequence_number(record.decision_id,
			"ai-decision-") < 1 or not record.date is String \
			or not DomainDate.is_valid(record.date) or record.date > current_date \
			or not record.country_id is String or not profiles.has(record.country_id) \
			or not record.goal_id is String or not GOAL_IDS.has(record.goal_id) \
			or not record.action_id is String or record.action_id not in ["policy_housing",
				"policy_transport", "diplomacy_accept", "diplomacy_reject",
				"diplomacy_counter", "wait"] or not record.region_id is String \
			or (not record.region_id.is_empty() and not active_region_ids.has(record.region_id)) \
			or not record.rationale is String or record.rationale.is_empty() \
			or not record.rejected_alternative is Dictionary \
			or not record.cost_pln is int or record.cost_pln < 0 \
			or not record.outcome is String or not DECISION_OUTCOMES.has(record.outcome) \
			or not record.mandate_id is String or not record.selected_score is int \
			or not record.rng_state_before is int or record.rng_state_before < 1 \
			or record.rng_state_before >= RNG_MODULUS \
			or not record.rng_state_after is int or record.rng_state_after < 1 \
			or record.rng_state_after >= RNG_MODULUS \
			or (record.has("source_id") and (not record.source_id is String \
				or record.source_id.is_empty())) \
			or (record.has("wait_signature") and (not record.wait_signature is String \
				or record.wait_signature.is_empty() or record.outcome != "WAITED" \
				or not record.has("source_id"))):
		return false
	return true


static func _sequence_number(value: String, prefix: String) -> int:
	if not value.begins_with(prefix):
		return -1
	var number := value.trim_prefix(prefix).to_int()
	return number if number > 0 and value == "%s%08d" % [prefix, number] else -1


static func _rejection_reason(action: Dictionary, resources_pln: int,
		mandate: Dictionary, current_date: String) -> String:
	if not action.get("cost_pln") is int or action.cost_pln < 0 \
			or not action.get("risk_score") is int or action.risk_score < 0 \
			or action.risk_score > SCORE_MAX or not action.get("goal_impacts") is Dictionary:
		return "invalid_action"
	if not action.get("permitted", false) is bool or not action.get("permitted", false):
		return "not_permitted"
	if mandate.is_empty():
		return "insufficient_resources" if action.cost_pln > resources_pln else ""
	if not current_date.is_empty() and current_date > str(mandate.deadline_date):
		return "mandate_expired"
	if str(action.get("region_id", "")) != str(mandate.region_id):
		return "outside_mandate"
	if str(action.get("executor_id", "")) != str(mandate.executor_id):
		return "executor_not_authorized"
	if action.cost_pln > int(mandate.limit_pln):
		return "mandate_limit_exceeded"
	if action.cost_pln > resources_pln:
		return "insufficient_resources"
	return ""


static func _score_action(action: Dictionary, profile: Dictionary,
		resources_pln: int, mandate: Dictionary) -> Dictionary:
	var impacts: Variant = action.get("goal_impacts", {})
	if not impacts is Dictionary:
		return {"success": false, "reason": "invalid_goal_impacts"}
	var goal_weights: Dictionary = profile.goal_weights
	var selected_goal := _primary_goal(profile, mandate)
	var weight_total := 0
	var weighted_impact := 0
	for goal_id in goal_weights:
		if not mandate.is_empty() and str(goal_id) != selected_goal:
			continue
		var weight: int = int(goal_weights[goal_id])
		if weight == 0:
			continue
		var impact: Variant = impacts.get(goal_id, 0)
		if not (impact is int or impact is float) or float(impact) < SCORE_MIN \
				or float(impact) > SCORE_MAX:
			return {"success": false, "reason": "invalid_goal_impact"}
		weight_total += weight
		weighted_impact += roundi(float(impact) * weight)
	if weight_total <= 0:
		return {"success": false, "reason": "goal_weight_unavailable"}
	var benefit_score := roundi(float(weighted_impact) / float(weight_total))
	var cost: int = int(action.get("cost_pln", 0))
	var cost_penalty := 0
	if cost > 0 and resources_pln > 0:
		cost_penalty = mini(ACTION_COST_PENALTY_MAX,
			ceili(float(cost) / float(resources_pln) * ACTION_COST_PENALTY_MAX))
	var risk: int = int(action.get("risk_score", 0))
	var risk_penalty := roundi(float(risk) \
		* float(RISK_TOLERANCE_MAX - int(profile.risk_tolerance)) / RISK_TOLERANCE_MAX)
	return {"success": true, "score": benefit_score - cost_penalty - risk_penalty,
		"breakdown": {"benefit_score": benefit_score,
			"cost_penalty": cost_penalty, "risk_penalty": risk_penalty,
			"goal_id": selected_goal}}


static func _primary_goal(profile: Dictionary, mandate: Dictionary) -> String:
	if not mandate.is_empty():
		return str(mandate.get("goal_id", ""))
	var selected_goal := ""
	var selected_weight := -1
	for goal_id in profile.get("goal_weights", {}):
		var weight: int = int(profile.goal_weights[goal_id])
		if weight > selected_weight or (weight == selected_weight and str(goal_id) < selected_goal):
			selected_goal = str(goal_id)
			selected_weight = weight
	return selected_goal


static func normalize_seed(seed: int) -> int:
	var normalized := posmod(seed, RNG_MODULUS)
	return 1 if normalized == 0 else normalized


static func _next_random_state(state: int) -> int:
	return int((int(state) * RNG_MULTIPLIER) % RNG_MODULUS)
