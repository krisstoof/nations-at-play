extends RefCounted

const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

const DomainDate = preload("res://scripts/domain/domain_date.gd")

const STATUS_AWAITING_GOVERNMENT := "awaiting_government_decision"
const STATUS_ACTIVE := "active"
const STATUS_HALTED := "halted"
const STATUS_COMPLETED := "completed"
const POLITICAL_UNRESOLVED := "unresolved"
const POLITICAL_SUCCESS := "success"
const POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE := "ceasefire_without_objective"
const MAX_PERSONNEL := 10_000_000
const MAX_COST_PLN := 9_000_000_000_000_000

var _catalog
var _player_country_id := ""
var _active_region_lookup := {}
var _conflict := {}
var _commanders := {}
var _force_profile := {}
var _region_profiles := {}
var _state := {}


func initialize(catalog, player_country_id: String, active_region_ids: Array[String],
		config: Dictionary = {}) -> Error:
	if _catalog != null:
		return ERR_ALREADY_IN_USE
	if catalog == null or catalog.get_country(player_country_id) == null:
		return ERR_INVALID_PARAMETER
	_catalog = catalog
	_player_country_id = player_country_id
	for region_id in active_region_ids:
		if not region_id is String or region_id.is_empty() or _active_region_lookup.has(region_id):
			return ERR_INVALID_PARAMETER
		_active_region_lookup[region_id] = true
	if config.is_empty():
		_state = _empty_state()
		return OK
	var validation := _validate_config(config)
	if not validation.success:
		return ERR_INVALID_PARAMETER
	_conflict = validation.conflict
	_force_profile = validation.force_profile
	_commanders = validation.commanders
	_region_profiles = validation.region_profiles
	_state = _new_state()
	return OK


func is_configured() -> bool:
	return not _conflict.is_empty()


func _validate_config(config: Dictionary) -> Dictionary:
	if not config.has_all(["conflict_id", "title", "opponent_country_id", "theater_region_ids",
			"commanders", "force_profile", "regions", "government_cost_limit_pln"]):
		return {"success": false}
	var conflict_id: Variant = config.get("conflict_id")
	var title: Variant = config.get("title")
	var opponent: Variant = config.get("opponent_country_id")
	var theater: Variant = config.get("theater_region_ids")
	var commanders_value: Variant = config.get("commanders")
	var force_value: Variant = config.get("force_profile")
	var regions_value: Variant = config.get("regions")
	var government_limit: Variant = config.get("government_cost_limit_pln")
	if not conflict_id is String or conflict_id.strip_edges().is_empty() or conflict_id.length() > 128 \
			or not title is String or title.strip_edges().is_empty() or title.length() > 160 \
			or not opponent is String or opponent == _player_country_id \
			or _catalog.get_country(opponent) == null or not theater is Array \
			or theater.is_empty() or not commanders_value is Array or commanders_value.is_empty() \
			or not force_value is Dictionary or not regions_value is Dictionary \
			or not government_limit is int or government_limit < 0 or government_limit > MAX_COST_PLN:
		return {"success": false}
	var theater_lookup := {}
	var normalized_theater: Array[String] = []
	for region_id_value in theater:
		if not region_id_value is String or region_id_value.is_empty() \
				or theater_lookup.has(region_id_value) or not _active_region_lookup.has(region_id_value):
			return {"success": false}
		var definition = _catalog.get_region(region_id_value)
		if definition == null or definition.admin_level != 1 \
				or definition.country_id not in [_player_country_id, opponent]:
			return {"success": false}
		theater_lookup[region_id_value] = true
		normalized_theater.append(region_id_value)
	normalized_theater.sort()
	if regions_value.size() != normalized_theater.size():
		return {"success": false}
	var regions := {}
	for region_id in normalized_theater:
		var row: Variant = regions_value.get(region_id)
		if not _is_valid_region_profile(row):
			return {"success": false}
		regions[region_id] = row.duplicate(true)
	var force_profile := _normalize_force_profile(force_value)
	if force_profile.is_empty():
		return {"success": false}
	var commanders := {}
	for commander_value in commanders_value:
		if not commander_value is Dictionary or not commander_value.has_all(["id", "name", "skill_bps"]):
			return {"success": false}
		var commander_id: Variant = commander_value.get("id")
		var commander_name: Variant = commander_value.get("name")
		var skill: Variant = commander_value.get("skill_bps")
		if not commander_id is String or commander_id.strip_edges().is_empty() \
				or commander_id.length() > 128 or commanders.has(commander_id) \
				or not commander_name is String or commander_name.strip_edges().is_empty() \
				or commander_name.length() > 160 or not skill is int or skill < 0 or skill > 20_000:
			return {"success": false}
		commanders[commander_id] = {"id": commander_id, "name": commander_name, "skill_bps": skill}
	return {"success": true,
		"conflict": {"conflict_id": conflict_id, "title": title,
			"opponent_country_id": opponent, "theater_region_ids": normalized_theater,
			"government_cost_limit_pln": government_limit},
		"commanders": commanders, "force_profile": force_profile, "region_profiles": regions}


func _normalize_force_profile(value: Dictionary) -> Dictionary:
	var keys := ["initial_personnel", "equipment_bps", "readiness_bps", "training_bps",
		"morale_bps", "supply_person_days", "cost_per_person_day_pln",
		"supply_cost_per_person_day_pln"]
	if not value.has_all(keys):
		return {}
	for key in keys:
		if not value.get(key) is int or value[key] < 0:
			return {}
	if value.initial_personnel < 1 or value.initial_personnel > MAX_PERSONNEL \
			or value.equipment_bps > 20_000 or value.readiness_bps > 20_000 \
			or value.training_bps > 20_000 or value.morale_bps > 10_000 \
			or value.supply_person_days > MAX_PERSONNEL * 365 \
			or value.cost_per_person_day_pln > 1_000_000 \
			or value.supply_cost_per_person_day_pln > 1_000_000:
		return {}
	return value.duplicate(true)


func _is_valid_region_profile(value: Variant) -> bool:
	if not value is Dictionary or not value.has_all(["terrain_id", "attack_modifier_bps",
			"defense_modifier_bps", "defender_personnel", "defender_equipment_bps",
			"defender_readiness_bps", "defender_training_bps", "defender_morale_bps",
			"defense_rating_bps"]):
		return false
	if not value.get("terrain_id") is String or value.terrain_id.strip_edges().is_empty():
		return false
	for key in ["attack_modifier_bps", "defense_modifier_bps", "defender_personnel",
			"defender_equipment_bps", "defender_readiness_bps", "defender_training_bps",
			"defender_morale_bps", "defense_rating_bps"]:
		if not value.get(key) is int or value[key] < 0:
			return false
	return value.attack_modifier_bps <= 20_000 and value.defense_modifier_bps <= 20_000 \
		and value.defender_personnel <= MAX_PERSONNEL and value.defender_equipment_bps <= 20_000 \
		and value.defender_readiness_bps <= 20_000 and value.defender_training_bps <= 20_000 \
		and value.defender_morale_bps <= 10_000 and value.defense_rating_bps <= 20_000


func _new_state() -> Dictionary:
	return {"schema_version": 2, "conflict_id": str(_conflict.conflict_id),
		"next_order_sequence": 1,
		"available_personnel": int(_force_profile.initial_personnel),
		"available_supply_person_days": int(_force_profile.supply_person_days),
		"ceasefire_signed": false, "ceasefire_date": "",
		"political_status": POLITICAL_UNRESOLVED,
		"orders": []}


func _empty_state() -> Dictionary:
	return {"schema_version": 2, "conflict_id": "", "next_order_sequence": 1,
		"available_personnel": 0, "available_supply_person_days": 0,
		"ceasefire_signed": false, "ceasefire_date": "",
		"political_status": POLITICAL_UNRESOLVED, "orders": []}


func get_public_configuration() -> Dictionary:
	if not is_configured():
		return {"configured": false, "conflict_id": "", "commanders": [], "targets": [],
			"ceasefire_signed": false, "ceasefire_date": "",
			"political_status": POLITICAL_UNRESOLVED}
	var commanders: Array[Dictionary] = []
	var commander_ids: Array = _commanders.keys()
	commander_ids.sort()
	for commander_id in commander_ids:
		commanders.append(_commanders[commander_id].duplicate(true))
	var targets: Array[Dictionary] = []
	for region_id in _conflict.theater_region_ids:
		var definition = _catalog.get_region(region_id)
		targets.append({"region_id": region_id,
			"name": GeographicNameResolver.region_name(definition) if definition != null else region_id,
			"terrain_id": str(_region_profiles[region_id].terrain_id)})
	var player = _catalog.get_country(_player_country_id)
	var opponent = _catalog.get_country(_conflict.opponent_country_id)
	return {"configured": true, "conflict_id": _conflict.conflict_id,
		"title": _conflict.title, "player_country_id": _player_country_id,
		"player_country_name": str(player.name) if player != null else _player_country_id,
		"opponent_country_id": _conflict.opponent_country_id,
		"opponent_country_name": str(opponent.name) if opponent != null else _conflict.opponent_country_id,
		"government_cost_limit_pln": int(_conflict.government_cost_limit_pln),
		"ceasefire_signed": bool(_state.get("ceasefire_signed", false)),
		"ceasefire_date": str(_state.get("ceasefire_date", "")),
		"political_status": str(_state.get("political_status", POLITICAL_UNRESOLVED)),
		"available_personnel": int(_state.get("available_personnel", 0)),
		"available_supply_person_days": int(_state.get("available_supply_person_days", 0)),
		"equipment_bps": int(_force_profile.equipment_bps),
		"readiness_bps": int(_force_profile.readiness_bps),
		"training_bps": int(_force_profile.training_bps),
		"morale_bps": int(_force_profile.morale_bps),
		"commanders": commanders, "targets": targets}


func get_orders() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for order: Dictionary in _state.get("orders", []):
		result.append(order.duplicate(true))
	return result


func get_front_orders() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if bool(_state.get("ceasefire_signed", false)):
		return result
	var seen_region_ids := {}
	var orders: Array = _state.get("orders", [])
	for index in range(orders.size() - 1, -1, -1):
		var order: Dictionary = orders[index]
		var region_id := str(order.get("target_region_id", ""))
		if region_id.is_empty() or seen_region_ids.has(region_id):
			continue
		var status: String = str(order.get("status", ""))
		if status == STATUS_COMPLETED:
			seen_region_ids[region_id] = true
		elif status == STATUS_HALTED \
				and str(order.get("halt_reason", "")) == "government_rejected_cost_forecast":
			continue
		elif status in [STATUS_AWAITING_GOVERNMENT, STATUS_ACTIVE, STATUS_HALTED]:
			seen_region_ids[region_id] = true
			result.push_front(order.duplicate(true))
	return result


func get_state() -> Dictionary:
	var result := get_public_configuration()
	result["orders"] = get_orders()
	result["front_orders"] = get_front_orders()
	result["next_order_sequence"] = int(_state.get("next_order_sequence", 1))
	return result


func quote_operation(command: Dictionary, controller_country_id: String) -> Dictionary:
	if not is_configured():
		return _unavailable("conflict_not_configured")
	if bool(_state.get("ceasefire_signed", false)):
		return _unavailable("conflict_ceasefire_signed")
	if command.get("type") != "start_operational_order" \
			or not command.get("target_region_id") is String \
			or not command.get("political_objective_id") is String \
			or command.political_objective_id != "restore_control" \
			or not command.get("commander_id") is String \
			or not command.get("force_people") is int \
			or not command.get("supply_person_days") is int \
			or not command.get("stop_conditions") is Dictionary:
		return _unavailable("invalid_order")
	var region_id: String = command.target_region_id
	if not _region_profiles.has(region_id) or not _active_region_lookup.has(region_id):
		return _unavailable("target_not_in_theater")
	if controller_country_id != str(_conflict.opponent_country_id):
		return _unavailable("target_not_enemy_controlled")
	var commander_id: String = command.commander_id
	if not _commanders.has(commander_id):
		return _unavailable("unknown_commander")
	if _commander_is_reserved(commander_id):
		return _unavailable("commander_already_assigned")
	var force_people: int = command.force_people
	var supply_person_days: int = command.supply_person_days
	if force_people < 1 or force_people > int(_state.available_personnel) \
			or force_people > MAX_PERSONNEL:
		return _unavailable("insufficient_available_forces")
	if supply_person_days < 0 or supply_person_days > int(_state.available_supply_person_days):
		return _unavailable("insufficient_supplies")
	var stop_conditions: Variant = command.stop_conditions
	if not _is_valid_stop_conditions(stop_conditions, force_people):
		return _unavailable("invalid_stop_conditions")
	if _has_active_or_pending_order():
		return _unavailable("another_operation_is_in_progress")
	var commander: Dictionary = _commanders[commander_id]
	var profile: Dictionary = _region_profiles[region_id]
	var first_day_supply := _supply_used_for_day(supply_person_days, force_people)
	var coverage_bps := _supply_coverage_bps(first_day_supply, force_people)
	var combat := _combat_snapshot(force_people, int(_force_profile.morale_bps),
		coverage_bps, profile, int(commander.skill_bps))
	var projection := _project_operation(force_people, supply_person_days,
		int(_force_profile.morale_bps), 0, profile, int(commander.skill_bps), stop_conditions)
	var estimated_days := int(projection.estimated_days)
	var daily_cost := _daily_cost(force_people, first_day_supply)
	var forecast_cost := int(projection.forecast_cost_pln)
	if forecast_cost > MAX_COST_PLN:
		return _unavailable("cost_forecast_overflow")
	var limit: int = int(_conflict.government_cost_limit_pln)
	return {"available": true, "reason": "", "target_region_id": region_id,
		"commander_id": commander_id, "commander_name": commander.name,
		"force_people": force_people, "supply_person_days": supply_person_days,
		"supply_coverage_days": int(floor(float(supply_person_days) / float(force_people))),
		"supply_coverage_bps": coverage_bps,
		"stop_conditions": stop_conditions.duplicate(true),
		"terrain_id": profile.terrain_id, "attack_strength": combat.attack_strength,
		"defense_strength": combat.defense_strength,
		"progress_per_day_bps": combat.progress_per_day_bps,
		"estimated_days": estimated_days, "daily_cost_pln": daily_cost,
		"forecast_cost_pln": forecast_cost, "government_cost_limit_pln": limit,
		"requires_government_decision": forecast_cost > limit}


func _unavailable(reason: String) -> Dictionary:
	return {"available": false, "reason": reason}


func _is_valid_stop_conditions(value: Variant, force_people: int) -> bool:
	if not value is Dictionary or not value.has_all(["max_losses_people", "minimum_morale_bps",
			"halt_on_supply_exhaustion"]):
		return false
	return value.max_losses_people is int and value.max_losses_people >= 1 \
		and value.max_losses_people <= force_people \
		and value.minimum_morale_bps is int and value.minimum_morale_bps >= 0 \
		and value.minimum_morale_bps <= 10_000 \
		and value.halt_on_supply_exhaustion is bool


func _commander_is_reserved(commander_id: String) -> bool:
	for order: Dictionary in _state.get("orders", []):
		if order.get("commander_id", "") == commander_id \
				and order.get("resources_returned", true) == false:
			return true
	return false


func _has_active_or_pending_order() -> bool:
	for order: Dictionary in _state.get("orders", []):
		if order.get("status", "") in [STATUS_ACTIVE, STATUS_AWAITING_GOVERNMENT]:
			return true
	return false


func _apply_factor(value: int, factor_bps: int) -> int:
	return int(floor(float(value) * float(factor_bps) / 10_000.0))


func _supply_used_for_day(supply_person_days: int, force_people: int) -> int:
	return mini(maxi(0, supply_person_days), maxi(0, force_people))


func _supply_coverage_bps(supplied_person_days: int, force_people: int) -> int:
	if force_people <= 0 or supplied_person_days <= 0:
		return 0
	return clampi(int(round(10_000.0 * float(mini(supplied_person_days, force_people)) \
		/ float(force_people))), 0, 10_000)


func _daily_cost(force_people: int, supplied_person_days: int) -> int:
	return force_people * int(_force_profile.cost_per_person_day_pln) \
		+ supplied_person_days * int(_force_profile.supply_cost_per_person_day_pln)


func _combat_snapshot(force_people: int, morale_bps: int, supply_coverage_bps: int,
		region_profile: Dictionary, commander_skill_bps: int) -> Dictionary:
	var supply_factor := 3_500 + int(round(6_500.0 * float(supply_coverage_bps) / 10_000.0))
	var attack := force_people
	for factor in [int(_force_profile.equipment_bps), int(_force_profile.readiness_bps),
			int(_force_profile.training_bps), morale_bps, commander_skill_bps, supply_factor,
			int(region_profile.attack_modifier_bps)]:
		attack = _apply_factor(attack, factor)
	var defense := int(region_profile.defender_personnel)
	for factor in [int(region_profile.defender_equipment_bps),
			int(region_profile.defender_readiness_bps), int(region_profile.defender_training_bps),
			int(region_profile.defender_morale_bps), int(region_profile.defense_rating_bps),
			int(region_profile.defense_modifier_bps)]:
		defense = _apply_factor(defense, factor)
	var pressure := float(attack) / maxf(float(attack + defense), 1.0)
	var progress := clampi(200 + int(round(pressure * 1_200.0)), 100, 1_600)
	return {"attack_strength": attack, "defense_strength": defense,
		"progress_per_day_bps": progress, "attacker_pressure": pressure,
		"supply_coverage_bps": supply_coverage_bps, "supply_factor_bps": supply_factor}


func _project_operation(force_people: int, supply_person_days: int, morale_bps: int,
		progress_bps: int, region_profile: Dictionary, commander_skill_bps: int,
		stop_conditions: Dictionary, initial_losses_people: int = 0) -> Dictionary:
	var projected_progress := progress_bps
	var projected_morale := morale_bps
	var projected_supply := supply_person_days
	var projected_losses := initial_losses_people
	var forecast_cost := 0
	var estimated_days := 0
	while projected_progress < 10_000 and estimated_days < 1_000:
		if projected_supply <= 0 and bool(stop_conditions.halt_on_supply_exhaustion):
			break
		var supplied := _supply_used_for_day(projected_supply, force_people)
		var coverage_bps := _supply_coverage_bps(supplied, force_people)
		var combat := _combat_snapshot(force_people, projected_morale, coverage_bps,
			region_profile, commander_skill_bps)
		var pressure: float = float(combat.attacker_pressure)
		var attacker_loss_rate_bps := 15 + int(round((1.0 - pressure) * 100.0))
		var attacker_losses := mini(force_people - projected_losses,
			maxi(1, int(ceil(float(force_people * attacker_loss_rate_bps) / 10_000.0))))
		projected_losses += maxi(0, attacker_losses)
		projected_progress = mini(10_000, projected_progress + int(combat.progress_per_day_bps))
		projected_morale = maxi(0, projected_morale - _morale_drop(coverage_bps) \
			- int(round(float(attacker_losses) * 10_000.0 / float(maxi(1, force_people)))))
		projected_supply -= supplied
		forecast_cost += _daily_cost(force_people, supplied)
		estimated_days += 1
		if projected_losses >= int(stop_conditions.max_losses_people) \
				or projected_morale <= int(stop_conditions.minimum_morale_bps):
			break
	return {"estimated_days": estimated_days, "forecast_cost_pln": forecast_cost}


func _morale_drop(supply_coverage_bps: int) -> int:
	return int(round(90.0 - 70.0 * float(supply_coverage_bps) / 10_000.0))


func start_operation(command: Dictionary, current_date: String,
		controller_country_id: String) -> Dictionary:
	if not DomainDate.is_valid(current_date):
		return {"success": false, "reason": "invalid_date"}
	var quote := quote_operation(command, controller_country_id)
	if not quote.available:
		return {"success": false, "reason": quote.reason, "quote": quote}
	var sequence := int(_state.next_order_sequence)
	if sequence > 99_999_999:
		return {"success": false, "reason": "operation_id_limit"}
	var operation_id := "operation-%08d" % sequence
	var awaiting := bool(quote.requires_government_decision)
	var order := {"operation_id": operation_id,
		"conflict_id": str(_conflict.conflict_id),
		"target_region_id": str(quote.target_region_id),
		"political_objective_id": str(command.political_objective_id),
		"commander_id": str(quote.commander_id),
		"force_people": int(quote.force_people),
		"supply_person_days_initial": int(quote.supply_person_days),
		"supply_person_days_remaining": int(quote.supply_person_days),
		"stop_conditions": quote.stop_conditions.duplicate(true),
		"status": STATUS_AWAITING_GOVERNMENT if awaiting else STATUS_ACTIVE,
		"halt_reason": "forecast_exceeds_government_limit" if awaiting else "",
		"created_date": current_date, "last_updated_date": current_date,
		"completed_date": "", "halted_date": "", "progress_basis_points": 0,
		"attacker_losses_people": 0, "defender_losses_people": 0,
		"current_morale_bps": int(_force_profile.morale_bps),
		"forecast_cost_pln": int(quote.forecast_cost_pln),
		"government_cost_limit_pln": int(quote.government_cost_limit_pln),
		"approved_cost_limit_pln": 0 if awaiting else int(quote.government_cost_limit_pln),
		"daily_cost_pln": int(quote.daily_cost_pln),
		"cost_incurred_pln": 0, "objective_complete": false,
		"ceasefire_signed": false, "political_status": POLITICAL_UNRESOLVED,
		"resources_returned": false}
	_state.available_personnel = int(_state.available_personnel) - int(quote.force_people)
	_state.available_supply_person_days = int(_state.available_supply_person_days) \
		- int(quote.supply_person_days)
	_state.next_order_sequence = sequence + 1
	_state.orders.append(order)
	return {"success": true, "order": order.duplicate(true), "quote": quote}


func approve_cost_overrun(operation_id: String, approved_limit_pln: int, current_date: String) -> Dictionary:
	var order := _find_order(operation_id)
	if order.is_empty() or order.status != STATUS_AWAITING_GOVERNMENT:
		return {"success": false, "reason": "operation_not_awaiting_government"}
	if not DomainDate.is_valid(current_date) or current_date < order.created_date \
			or approved_limit_pln < int(order.forecast_cost_pln) or approved_limit_pln > MAX_COST_PLN:
		return {"success": false, "reason": "approved_limit_below_forecast"}
	order.approved_cost_limit_pln = approved_limit_pln
	order.government_cost_limit_pln = approved_limit_pln
	order.status = STATUS_ACTIVE
	order.halt_reason = ""
	order.government_approval_date = current_date
	return {"success": true, "order": order.duplicate(true)}


func reject_cost_overrun(operation_id: String, current_date: String) -> Dictionary:
	var order := _find_order(operation_id)
	if order.is_empty() or order.status != STATUS_AWAITING_GOVERNMENT:
		return {"success": false, "reason": "operation_not_awaiting_government"}
	if not DomainDate.is_valid(current_date) or current_date < order.created_date:
		return {"success": false, "reason": "invalid_date"}
	_halt_order(order, "government_rejected_cost_forecast", current_date)
	return {"success": true, "order": order.duplicate(true)}


func stop_operation(operation_id: String, current_date: String) -> Dictionary:
	var order := _find_order(operation_id)
	if order.is_empty() or order.status != STATUS_ACTIVE:
		return {"success": false, "reason": "operation_not_active"}
	if not DomainDate.is_valid(current_date) or current_date < order.created_date:
		return {"success": false, "reason": "invalid_date"}
	_halt_order(order, "player_ordered_stop", current_date)
	return {"success": true, "order": order.duplicate(true)}


func sign_ceasefire(operation_id: String = "", current_date: String = "",
		controller_by_region: Dictionary = {}) -> Dictionary:
	if not is_configured():
		return {"success": false, "reason": "conflict_not_configured"}
	if not DomainDate.is_valid(current_date):
		return {"success": false, "reason": "invalid_date"}
	if bool(_state.get("ceasefire_signed", false)):
		var existing_order := _find_order(operation_id) if not operation_id.is_empty() else {}
		if not operation_id.is_empty() and existing_order.is_empty():
			return {"success": false, "reason": "operation_not_found"}
		return {"success": true, "already_signed": true,
			"order": existing_order.duplicate(true),
			"political_success": _state.get("political_status", "") == POLITICAL_SUCCESS,
			"conflict_ceasefire_signed": true}
	var selected_order := _find_order(operation_id) if not operation_id.is_empty() else _latest_political_order()
	if not operation_id.is_empty() and selected_order.is_empty():
		return {"success": false, "reason": "operation_not_found"}
	if not selected_order.is_empty() and current_date < str(selected_order.created_date):
		return {"success": false, "reason": "invalid_date"}
	_state.ceasefire_signed = true
	_state.ceasefire_date = current_date
	var objective_complete := not selected_order.is_empty() \
		and bool(selected_order.get("objective_complete", false)) \
		and str(controller_by_region.get(str(selected_order.get("target_region_id", "")), "")) \
			== _player_country_id
	_state.political_status = POLITICAL_SUCCESS if objective_complete \
		else POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE
	if not selected_order.is_empty():
		selected_order.ceasefire_signed = true
		selected_order.political_status = str(_state.political_status)
		selected_order.last_updated_date = current_date
	for order: Dictionary in _state.get("orders", []):
		if order.status in [STATUS_ACTIVE, STATUS_AWAITING_GOVERNMENT]:
			_halt_order(order, "ceasefire_signed_before_objective", current_date)
			order.last_updated_date = current_date
	return {"success": true,
		"order": selected_order.duplicate(true) if not selected_order.is_empty() else {},
		"political_success": _state.political_status == POLITICAL_SUCCESS,
		"conflict_ceasefire_signed": true}


func _latest_political_order() -> Dictionary:
	var orders: Array = _state.get("orders", [])
	for index in range(orders.size() - 1, -1, -1):
		var order: Dictionary = orders[index]
		if bool(order.get("objective_complete", false)):
			return order
	for index in range(orders.size() - 1, -1, -1):
		var order: Dictionary = orders[index]
		if order.get("status", "") in [STATUS_ACTIVE, STATUS_AWAITING_GOVERNMENT, STATUS_HALTED]:
			return order
	return {}


func _find_order(operation_id: String) -> Dictionary:
	for order: Dictionary in _state.get("orders", []):
		if order.get("operation_id", "") == operation_id:
			return order
	return {}


func _halt_order(order: Dictionary, reason: String, current_date: String) -> void:
	order.status = STATUS_HALTED
	order.halt_reason = reason
	order.halted_date = current_date
	_return_resources(order)


func _return_resources(order: Dictionary) -> void:
	if bool(order.get("resources_returned", false)):
		return
	var survivors := maxi(0, int(order.force_people) - int(order.attacker_losses_people))
	_state.available_personnel = int(_state.available_personnel) + survivors
	_state.available_supply_person_days = int(_state.available_supply_person_days) \
		+ int(order.supply_person_days_remaining)
	order.supply_person_days_remaining = 0
	order.resources_returned = true


func preview_day(current_date: String, controller_by_region: Dictionary) -> Dictionary:
	if not is_configured():
		return {"success": true, "state": _state.duplicate(true), "control_updates": {}, "changed": false}
	if not DomainDate.is_valid(current_date):
		return {"success": false, "reason": "invalid_date"}
	var next_state: Dictionary = _state.duplicate(true)
	var control_updates := {}
	var any_changed := false
	for order in next_state.orders:
		if order.status != STATUS_ACTIVE:
			continue
		var target_id: String = order.target_region_id
		var current_controller: String = str(controller_by_region.get(target_id, ""))
		if current_controller == _player_country_id:
			order.progress_basis_points = 10_000
			_complete_order_in_state(next_state, order, current_date)
			any_changed = true
			continue
		if current_controller != str(_conflict.opponent_country_id):
			order.status = STATUS_HALTED
			order.halt_reason = "target_control_changed_by_other_actor"
			order.halted_date = current_date
			_return_resources_from_state(next_state, order)
			any_changed = true
			continue
		var profile: Dictionary = _region_profiles[target_id]
		var commander: Dictionary = _commanders[str(order.commander_id)]
		var supply_left := int(order.supply_person_days_remaining)
		var force_people := int(order.force_people)
		if supply_left <= 0 and bool(order.stop_conditions.halt_on_supply_exhaustion):
			order.status = STATUS_HALTED
			order.halt_reason = "supply_exhausted"
			order.halted_date = current_date
			order.last_updated_date = current_date
			_return_resources_from_state(next_state, order)
			any_changed = true
			continue
		var supplied_person_days := _supply_used_for_day(supply_left, force_people)
		var coverage_bps := _supply_coverage_bps(supplied_person_days, force_people)
		var combat := _combat_snapshot(force_people, int(order.current_morale_bps),
			coverage_bps, profile, int(commander.skill_bps))
		var progress_rate := int(combat.progress_per_day_bps)
		var projection := _project_operation(force_people, supply_left,
			int(order.current_morale_bps), int(order.progress_basis_points), profile,
			int(commander.skill_bps), order.stop_conditions,
			int(order.attacker_losses_people))
		var projected_cost := int(order.cost_incurred_pln) + int(projection.forecast_cost_pln)
		order.forecast_cost_pln = projected_cost
		if projected_cost > int(order.approved_cost_limit_pln):
			order.status = STATUS_AWAITING_GOVERNMENT
			order.halt_reason = "forecast_exceeds_government_limit"
			order.last_updated_date = current_date
			any_changed = true
			continue
		order.cost_incurred_pln = int(order.cost_incurred_pln) \
			+ _daily_cost(force_people, supplied_person_days)
		order.last_updated_date = current_date
		var pressure: float = float(combat.attacker_pressure)
		var attacker_loss_rate_bps := 15 + int(round((1.0 - pressure) * 100.0))
		var defender_loss_rate_bps := 20 + int(round(pressure * 70.0))
		var attacker_losses := mini(force_people - int(order.attacker_losses_people),
			maxi(1, int(ceil(float(force_people * attacker_loss_rate_bps) / 10_000.0))))
		var defender_people := int(profile.defender_personnel)
		var defender_losses := maxi(1, int(ceil(float(defender_people * defender_loss_rate_bps) / 10_000.0))) \
			if defender_people > 0 else 0
		order.attacker_losses_people = int(order.attacker_losses_people) + maxi(0, attacker_losses)
		order.defender_losses_people = int(order.defender_losses_people) + defender_losses
		order.current_morale_bps = maxi(0, int(order.current_morale_bps) - _morale_drop(coverage_bps) \
			- int(round(float(attacker_losses) * 10_000.0 / float(maxi(1, force_people)))))
		order.progress_basis_points = mini(10_000,
			int(order.progress_basis_points) + progress_rate)
		order.supply_person_days_remaining = maxi(0, supply_left - supplied_person_days)
		if int(order.attacker_losses_people) >= int(order.stop_conditions.max_losses_people):
			order.halt_reason = "maximum_losses_reached"
			order.status = STATUS_HALTED
			order.halted_date = current_date
			_return_resources_from_state(next_state, order)
		elif int(order.current_morale_bps) <= int(order.stop_conditions.minimum_morale_bps):
			order.halt_reason = "minimum_morale_reached"
			order.status = STATUS_HALTED
			order.halted_date = current_date
			_return_resources_from_state(next_state, order)
		elif int(order.progress_basis_points) >= 10_000:
			order.progress_basis_points = 10_000
			_complete_order_in_state(next_state, order, current_date)
			control_updates[target_id] = _player_country_id
		elif int(order.supply_person_days_remaining) <= 0 \
				and bool(order.stop_conditions.halt_on_supply_exhaustion):
			order.halt_reason = "supply_exhausted"
			order.status = STATUS_HALTED
			order.halted_date = current_date
			_return_resources_from_state(next_state, order)
		any_changed = true
	return {"success": true, "state": next_state,
		"control_updates": control_updates, "changed": any_changed}


func _return_resources_from_state(state: Dictionary, order: Dictionary) -> void:
	if bool(order.get("resources_returned", false)):
		return
	state.available_personnel = int(state.available_personnel) \
		+ maxi(0, int(order.force_people) - int(order.attacker_losses_people))
	state.available_supply_person_days = int(state.available_supply_person_days) \
		+ int(order.supply_person_days_remaining)
	order.supply_person_days_remaining = 0
	order.resources_returned = true


func _complete_order_in_state(state: Dictionary, order: Dictionary, current_date: String) -> void:
	order.status = STATUS_COMPLETED
	order.halt_reason = "objective_achieved"
	order.completed_date = current_date
	order.objective_complete = true
	if bool(order.ceasefire_signed):
		order.political_status = POLITICAL_SUCCESS
	_return_resources_from_state(state, order)


func apply_preview(preview: Dictionary) -> void:
	if preview.get("success", false) and preview.get("state") is Dictionary:
		_state = preview.state.duplicate(true)


func export_save_state() -> Dictionary:
	return _state.duplicate(true)


func prepare_restore(snapshot: Variant, current_date: String,
		controller_by_region: Dictionary, control_history: Array = []) -> Dictionary:
	var candidate := _new_state() if is_configured() else _empty_state()
	if snapshot == null:
		return {"success": true, "state": candidate}
	if not snapshot is Dictionary or not snapshot.has_all(["schema_version", "conflict_id",
			"next_order_sequence", "available_personnel", "available_supply_person_days", "orders"]):
		return {"success": false, "reason": "invalid_operational_warfare_state"}
	if not DomainDate.is_valid(current_date) or not snapshot.schema_version is int \
			or snapshot.schema_version not in [1, 2] \
			or not snapshot.conflict_id is String or snapshot.conflict_id != str(_conflict.get("conflict_id", "")) \
			or not snapshot.next_order_sequence is int or snapshot.next_order_sequence < 1 \
			or not snapshot.available_personnel is int or snapshot.available_personnel < 0 \
			or not snapshot.available_supply_person_days is int or snapshot.available_supply_person_days < 0 \
			or not snapshot.orders is Array:
		return {"success": false, "reason": "invalid_operational_warfare_state"}
	var normalized_snapshot: Dictionary = snapshot.duplicate(true)
	if snapshot.schema_version == 1:
		var legacy_ceasefire_order: Dictionary = {}
		var legacy_political_success := false
		for row in snapshot.orders:
			if row is Dictionary and row.get("ceasefire_signed", false) is bool \
					and bool(row.get("ceasefire_signed", false)):
				legacy_ceasefire_order = row
				legacy_political_success = legacy_political_success \
					or (bool(row.get("objective_complete", false)) \
					and str(row.get("political_status", "")) == POLITICAL_SUCCESS)
		if not legacy_ceasefire_order.is_empty():
			normalized_snapshot["ceasefire_signed"] = true
			# Schema 1 stored no conflict-level date; use the last known campaign date.
			normalized_snapshot["ceasefire_date"] = current_date
			normalized_snapshot["political_status"] = POLITICAL_SUCCESS if legacy_political_success \
				else POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE
		else:
			normalized_snapshot["ceasefire_signed"] = false
			normalized_snapshot["ceasefire_date"] = ""
			normalized_snapshot["political_status"] = POLITICAL_UNRESOLVED
	elif not snapshot.has_all(["ceasefire_signed", "ceasefire_date", "political_status"]):
		return {"success": false, "reason": "invalid_operational_warfare_state"}
	if not normalized_snapshot.ceasefire_signed is bool \
			or not normalized_snapshot.ceasefire_date is String \
			or not normalized_snapshot.political_status is String:
		return {"success": false, "reason": "invalid_operational_warfare_state"}
	if bool(normalized_snapshot.ceasefire_signed):
		if not DomainDate.is_valid(normalized_snapshot.ceasefire_date) \
				or normalized_snapshot.ceasefire_date > current_date \
				or normalized_snapshot.political_status not in [POLITICAL_SUCCESS,
					POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE]:
			return {"success": false, "reason": "invalid_conflict_ceasefire_state"}
	elif not normalized_snapshot.ceasefire_date.is_empty() \
			or normalized_snapshot.political_status != POLITICAL_UNRESOLVED:
		return {"success": false, "reason": "invalid_conflict_ceasefire_state"}
	if not is_configured():
		if normalized_snapshot.available_personnel != 0 \
				or normalized_snapshot.available_supply_person_days != 0 \
				or not normalized_snapshot.orders.is_empty() or normalized_snapshot.conflict_id != "" \
				or normalized_snapshot.ceasefire_signed:
			return {"success": false, "reason": "unexpected_operational_warfare_state"}
		return {"success": true, "state": normalized_snapshot}
	if normalized_snapshot.available_personnel > int(_force_profile.initial_personnel) \
			or normalized_snapshot.available_supply_person_days > int(_force_profile.supply_person_days):
		return {"success": false, "reason": "invalid_operational_resources"}
	var seen_ids := {}
	var reserved_force := 0
	var reserved_supply := 0
	var largest_sequence := 0
	var reserved_commanders := {}
	var active_count := 0
	var orders: Array[Dictionary] = []
	for row in normalized_snapshot.orders:
		if not _is_valid_saved_order(row, current_date):
			return {"success": false, "reason": "invalid_operational_order"}
		var order: Dictionary = row.duplicate(true)
		if seen_ids.has(order.operation_id) or order.conflict_id != _conflict.conflict_id \
				or not _region_profiles.has(order.target_region_id) \
				or not _commanders.has(order.commander_id):
			return {"success": false, "reason": "invalid_operational_order_reference"}
		var sequence := _operation_sequence(order.operation_id)
		if sequence < 1:
			return {"success": false, "reason": "invalid_operational_order_id"}
		largest_sequence = maxi(largest_sequence, sequence)
		seen_ids[order.operation_id] = true
		if not bool(order.resources_returned):
			reserved_force += int(order.force_people)
			reserved_supply += int(order.supply_person_days_remaining)
			if reserved_commanders.has(order.commander_id):
				return {"success": false, "reason": "duplicate_reserved_commander"}
			reserved_commanders[order.commander_id] = true
		if order.status in [STATUS_ACTIVE, STATUS_AWAITING_GOVERNMENT]:
			active_count += 1
		if bool(order.objective_complete) \
				and not _has_historical_capture(order, control_history):
			return {"success": false, "reason": "objective_capture_missing_from_history"}
		if order.political_status == POLITICAL_SUCCESS \
				and (not bool(order.ceasefire_signed) or not bool(order.objective_complete)):
			return {"success": false, "reason": "political_success_without_both_conditions"}
		orders.append(order)
	if active_count > 1 or largest_sequence >= normalized_snapshot.next_order_sequence \
			or normalized_snapshot.available_personnel + reserved_force > int(_force_profile.initial_personnel) \
			or normalized_snapshot.available_supply_person_days + reserved_supply > int(_force_profile.supply_person_days) \
			or (normalized_snapshot.ceasefire_signed and active_count > 0):
		return {"success": false, "reason": "invalid_operational_resource_balance"}
	if normalized_snapshot.political_status == POLITICAL_SUCCESS:
		var found_successful_order := false
		for order: Dictionary in orders:
			found_successful_order = found_successful_order or order.political_status == POLITICAL_SUCCESS
		if not found_successful_order:
			return {"success": false, "reason": "political_success_without_order"}
	elif normalized_snapshot.political_status == POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE:
		for order: Dictionary in orders:
			if order.political_status == POLITICAL_SUCCESS:
				return {"success": false, "reason": "conflict_political_outcome_mismatch"}
	if not normalized_snapshot.ceasefire_signed:
		for order: Dictionary in orders:
			if bool(order.ceasefire_signed):
				return {"success": false, "reason": "order_ceasefire_without_conflict_truce"}
	normalized_snapshot.schema_version = 2
	candidate = normalized_snapshot
	candidate.orders = orders
	return {"success": true, "state": candidate}


func _has_historical_capture(order: Dictionary, control_history: Array) -> bool:
	if control_history.is_empty():
		return false
	for event in control_history:
		if not event is Dictionary or event.get("region_id", "") != order.target_region_id \
				or not event.get("date", "") is String \
				or str(event.date) < str(order.created_date) \
				or str(event.date) > str(order.completed_date):
			continue
		var previous_control: Variant = event.get("previous_control")
		var new_control: Variant = event.get("new_control")
		if previous_control is Dictionary and new_control is Dictionary \
				and str(previous_control.get("controller_country_id", "")) \
					!= _player_country_id \
				and str(new_control.get("controller_country_id", "")) == _player_country_id:
			return true
	return false


func _operation_sequence(operation_id: Variant) -> int:
	if not operation_id is String or not operation_id.begins_with("operation-"):
		return -1
	var sequence: int = operation_id.trim_prefix("operation-").to_int()
	return sequence if sequence >= 1 and "operation-%08d" % sequence == operation_id else -1


func _is_valid_saved_order(value: Variant, current_date: String) -> bool:
	if not value is Dictionary or not value.has_all(["operation_id", "conflict_id",
			"target_region_id", "political_objective_id", "commander_id", "force_people",
			"supply_person_days_initial", "supply_person_days_remaining", "stop_conditions",
			"status", "halt_reason", "created_date", "last_updated_date", "completed_date",
			"halted_date", "progress_basis_points", "attacker_losses_people",
			"defender_losses_people", "current_morale_bps", "forecast_cost_pln",
			"government_cost_limit_pln", "approved_cost_limit_pln", "daily_cost_pln",
			"cost_incurred_pln", "objective_complete", "ceasefire_signed", "political_status",
			"resources_returned"]):
		return false
	for key in ["operation_id", "conflict_id", "target_region_id", "political_objective_id",
			"commander_id", "status", "halt_reason", "created_date", "last_updated_date",
			"completed_date", "halted_date", "political_status"]:
		if not value.get(key) is String:
			return false
	for key in ["force_people", "supply_person_days_initial", "supply_person_days_remaining",
			"progress_basis_points", "attacker_losses_people", "defender_losses_people",
			"current_morale_bps", "forecast_cost_pln", "government_cost_limit_pln",
			"approved_cost_limit_pln", "daily_cost_pln", "cost_incurred_pln"]:
		if not value.get(key) is int or value[key] < 0 or value[key] > MAX_COST_PLN:
			return false
	if value.force_people < 1 or value.force_people > MAX_PERSONNEL \
			or value.supply_person_days_remaining > value.supply_person_days_initial \
			or value.attacker_losses_people > value.force_people \
			or value.progress_basis_points > 10_000 or value.current_morale_bps > 10_000 \
			or value.government_cost_limit_pln > MAX_COST_PLN \
			or value.approved_cost_limit_pln > MAX_COST_PLN \
			or value.daily_cost_pln > MAX_COST_PLN or value.cost_incurred_pln > MAX_COST_PLN \
			or not value.get("objective_complete") is bool or not value.get("ceasefire_signed") is bool \
			or not value.get("resources_returned") is bool \
			or value.status not in [STATUS_AWAITING_GOVERNMENT, STATUS_ACTIVE, STATUS_HALTED, STATUS_COMPLETED] \
			or value.political_status not in [POLITICAL_UNRESOLVED, POLITICAL_SUCCESS,
				POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE] \
			or value.political_objective_id != "restore_control" \
			or not DomainDate.is_valid(value.created_date) or value.created_date > current_date \
			or not DomainDate.is_valid(value.last_updated_date) or value.last_updated_date > current_date:
		return false
	if not value.completed_date.is_empty() and (not DomainDate.is_valid(value.completed_date)
			or value.completed_date > current_date):
		return false
	if not value.halted_date.is_empty() and (not DomainDate.is_valid(value.halted_date)
			or value.halted_date > current_date):
		return false
	if not _is_valid_stop_conditions(value.stop_conditions, value.force_people):
		return false
	if value.status == STATUS_COMPLETED and (not value.objective_complete \
			or value.completed_date.is_empty() or not value.resources_returned):
		return false
	if value.objective_complete and value.progress_basis_points != 10_000:
		return false
	if value.political_status == POLITICAL_SUCCESS and (not value.ceasefire_signed or not value.objective_complete):
		return false
	if not value.resources_returned and value.status in [STATUS_HALTED, STATUS_COMPLETED]:
		return false
	return true
