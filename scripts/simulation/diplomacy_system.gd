extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")

const AGREEMENT_DEFENSE_PACT := "DEFENSE_PACT"
const OFFER_PENDING := "PENDING"
const OFFER_COUNTERED := "COUNTERED"
const OFFER_ACCEPTED := "ACCEPTED"
const OFFER_REJECTED := "REJECTED"
const AGREEMENT_ACTIVE := "ACTIVE"
const AGREEMENT_EXPIRED := "EXPIRED"

const MAX_COST_PLN := 10_000_000_000
const MIN_DURATION_DAYS := 30
const MAX_DURATION_DAYS := 3650
const MAX_EXIT_NOTICE_DAYS := 365
const AI_COUNTER_COST_PLN := 100_000_000
const AI_COUNTER_DURATION_DAYS := 365

var _country_ids: Array[String] = []
var _player_country_id := ""
var _current_date := ""
var _relationships: Dictionary = {}
var _offers: Array[Dictionary] = []
var _agreements: Array[Dictionary] = []
var _next_offer_id := 1
var _next_agreement_id := 1


func initialize(catalog, player_country_id: String, current_date: String) -> Error:
	if not _country_ids.is_empty() or catalog == null or not catalog.has_method("get_country_ids") \
			or not DomainDate.is_valid(current_date):
		return ERR_INVALID_PARAMETER
	var ids: Variant = catalog.get_country_ids()
	if not ids is Array or not ids.has(player_country_id) or catalog.get_country(player_country_id) == null:
		return ERR_INVALID_PARAMETER
	_country_ids.assign(ids)
	_country_ids.sort()
	_player_country_id = player_country_id
	_current_date = current_date
	return OK


func export_save_state() -> Dictionary:
	var relationship_keys: Array = _relationships.keys()
	relationship_keys.sort()
	var relationships: Array[Dictionary] = []
	for key in relationship_keys:
		relationships.append(_relationships[key].duplicate(true))
	return {
		"schema_version": 1,
		"current_date": _current_date,
		"next_offer_id": _next_offer_id,
		"next_agreement_id": _next_agreement_id,
		"relationships": relationships,
		"offers": _offers.duplicate(true),
		"agreements": _agreements.duplicate(true),
	}


func restore_save_state(snapshot: Variant, current_date: String) -> Error:
	if not snapshot is Dictionary or not snapshot.has_all(["schema_version", "current_date",
			"next_offer_id", "next_agreement_id", "relationships", "offers", "agreements"]) \
			or snapshot.get("schema_version") != 1 or snapshot.get("current_date") != current_date \
			or not DomainDate.is_valid(current_date) \
			or not snapshot.get("next_offer_id") is int or snapshot.next_offer_id < 1 \
			or not snapshot.get("next_agreement_id") is int or snapshot.next_agreement_id < 1 \
			or not snapshot.get("relationships") is Array \
			or not snapshot.get("offers") is Array or not snapshot.get("agreements") is Array:
		return ERR_INVALID_DATA
	var relationships := {}
	for row in snapshot.relationships:
		if not _is_valid_relationship(row, current_date):
			return ERR_INVALID_DATA
		var key := _pair_key(row.country_a_id, row.country_b_id)
		if relationships.has(key):
			return ERR_INVALID_DATA
		relationships[key] = row.duplicate(true)
	var offers: Array[Dictionary] = []
	var offer_by_id := {}
	var largest_offer_number := 0
	for row in snapshot.offers:
		if not _is_valid_offer(row, current_date):
			return ERR_INVALID_DATA
		var offer_id: String = row.offer_id
		if offer_by_id.has(offer_id):
			return ERR_INVALID_DATA
		offer_by_id[offer_id] = row
		largest_offer_number = maxi(largest_offer_number, _offer_number(offer_id))
		offers.append(row.duplicate(true))
	var agreements: Array[Dictionary] = []
	var agreement_by_id := {}
	var accepted_offer_ids := {}
	var largest_agreement_number := 0
	for row in snapshot.agreements:
		if not _is_valid_agreement(row, current_date):
			return ERR_INVALID_DATA
		if agreement_by_id.has(row.agreement_id) or accepted_offer_ids.has(row.offer_id):
			return ERR_INVALID_DATA
		var source_offer: Variant = offer_by_id.get(row.offer_id)
		if not source_offer is Dictionary or source_offer.get("status") != OFFER_ACCEPTED \
				or source_offer.get("agreement_id") != row.agreement_id \
				or not _accepted_offer_matches_agreement(source_offer, row):
			return ERR_INVALID_DATA
		agreement_by_id[row.agreement_id] = row
		accepted_offer_ids[row.offer_id] = true
		largest_agreement_number = maxi(largest_agreement_number,
			_agreement_number(str(row.agreement_id)))
		agreements.append(row.duplicate(true))
	for offer: Dictionary in offers:
		if offer.status == OFFER_ACCEPTED and not agreement_by_id.has(offer.agreement_id):
			return ERR_INVALID_DATA
		if not offer.related_offer_id.is_empty():
			var related: Variant = offer_by_id.get(offer.related_offer_id)
			if not related is Dictionary or related.get("counter_offer_id") != offer.offer_id:
				return ERR_INVALID_DATA
		if not offer.counter_offer_id.is_empty():
			var counter: Variant = offer_by_id.get(offer.counter_offer_id)
			if not counter is Dictionary or counter.get("related_offer_id") != offer.offer_id:
				return ERR_INVALID_DATA
	if snapshot.next_offer_id <= largest_offer_number \
			or snapshot.next_agreement_id <= largest_agreement_number:
		return ERR_INVALID_DATA
	_relationships = relationships
	_offers = offers
	_agreements = agreements
	_next_offer_id = snapshot.next_offer_id
	_next_agreement_id = snapshot.next_agreement_id
	_current_date = current_date
	return OK


func get_country_ids() -> Array[String]:
	return _country_ids.duplicate()


func get_relationship(country_a_id: String, country_b_id: String) -> Dictionary:
	if not _valid_pair(country_a_id, country_b_id):
		return {}
	var row: Dictionary = _relationships.get(_pair_key(country_a_id, country_b_id),
		_create_relationship(country_a_id, country_b_id, _current_date))
	return row.duplicate(true)


func get_relationship_history(country_a_id: String, country_b_id: String) -> Array[Dictionary]:
	var relationship := get_relationship(country_a_id, country_b_id)
	var result: Array[Dictionary] = []
	for entry in relationship.get("history", []):
		if entry is Dictionary:
			result.append(entry.duplicate(true))
	return result


func get_offers() -> Array[Dictionary]:
	return _offers.duplicate(true)


func get_offer(offer_id: String) -> Dictionary:
	return _find_offer(offer_id)


func get_agreements() -> Array[Dictionary]:
	return _agreements.duplicate(true)


func get_active_agreements() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for agreement: Dictionary in _agreements:
		if agreement.status == AGREEMENT_ACTIVE and agreement.end_date > _current_date:
			result.append(agreement.duplicate(true))
	return result


func get_active_alliance_country_ids() -> Array[String]:
	var countries := {}
	for agreement: Dictionary in get_active_agreements():
		countries[agreement.country_a_id] = true
		countries[agreement.country_b_id] = true
	var ids: Array[String] = []
	ids.assign(countries.keys())
	ids.sort()
	return ids


func get_costs_for_period(period_key: String) -> int:
	if period_key.length() != 7:
		return -1
	var total := 0
	for agreement: Dictionary in _agreements:
		if agreement.payer_country_id == _player_country_id \
				and agreement.start_date.substr(0, 7) == period_key:
			total += agreement.cost_pln
	return total


func create_offer(sender_country_id: String, recipient_country_id: String,
		terms: Dictionary, current_date: String) -> Dictionary:
	if not _valid_pair(sender_country_id, recipient_country_id) \
			or sender_country_id != _player_country_id:
		return _failure("invalid_parties")
	if not DomainDate.is_valid(current_date) or current_date < _current_date:
		return _failure("invalid_date")
	if not _is_valid_terms(terms):
		return _failure("invalid_terms")
	if _has_active_agreement(sender_country_id, recipient_country_id,
			str(terms.get("agreement_type", "")), current_date):
		return _failure("already_in_force")
	var offer := _new_offer(sender_country_id, recipient_country_id, terms,
		current_date, 0, "", "offer_sent")
	_offers.append(offer)
	_ensure_relationship(sender_country_id, recipient_country_id, current_date)
	_current_date = current_date
	return {"success": true, "reason": "", "offer": offer.duplicate(true)}


func get_ai_recommendation(offer_id: String) -> Dictionary:
	var offer := _find_offer(offer_id)
	if offer.is_empty() or offer.status != OFFER_PENDING:
		return _failure("offer_not_pending")
	if offer.recipient_country_id == _player_country_id:
		return _failure("ai_cannot_answer_for_player")
	var relationship := get_relationship(offer.sender_country_id, offer.recipient_country_id)
	var trust: int = relationship.trust
	var security: int = relationship.security
	var terms: Dictionary = offer.terms
	var cost: int = terms.cost_pln
	var duration: int = terms.duration_days
	if trust < 20 or security < 25:
		return {"success": true, "response": OFFER_REJECTED,
			"reason_id": "insufficient_trust_or_security", "counter_terms": {}}
	if cost > 1_000_000_000:
		return {"success": true, "response": OFFER_REJECTED,
			"reason_id": "cost_exceeds_diplomatic_limit", "counter_terms": {}}
	if offer.counter_round == 0 and (cost > AI_COUNTER_COST_PLN \
			or duration > AI_COUNTER_DURATION_DAYS or terms.exit_notice_days > 90):
		var counter_terms := terms.duplicate(true)
		counter_terms.cost_pln = mini(cost, AI_COUNTER_COST_PLN)
		counter_terms.duration_days = mini(duration, AI_COUNTER_DURATION_DAYS)
		counter_terms.exit_notice_days = mini(int(terms.exit_notice_days), 30)
		return {"success": true, "response": "COUNTEROFFER",
			"reason_id": "cost_or_duration_needs_revision", "counter_terms": counter_terms}
	return {"success": true, "response": OFFER_ACCEPTED,
		"reason_id": "mutual_security_benefit", "counter_terms": {}}


static func reason_name(reason_id: String) -> String:
	return {
		"scenario_baseline": "wartość początkowa scenariusza",
		"offer_sent": "wysłano ofertę",
		"cost_or_duration_needs_revision": "AI proponuje niższy koszt, krótszy czas lub krótsze wypowiedzenie",
		"mutual_security_benefit": "oczekiwane wzajemne korzyści bezpieczeństwa",
		"insufficient_trust_or_security": "zaufanie lub współpraca bezpieczeństwa są zbyt niskie",
		"cost_exceeds_diplomatic_limit": "koszt przekracza limit akceptowany przez AI",
		"counteroffer_received": "AI przedstawiła kontrpropozycję",
		"agreement_entered_into_force": "umowa weszła w życie",
		"term_completed": "upłynął czas obowiązywania umowy",
		"offer_rejected": "odrzucenie oferty obniżyło zaufanie",
		"responded_by_player": "decyzja gracza",
		"accepted_by_recipient": "przyjęto warunki partnera",
		"rejected_by_recipient": "odrzucono warunki partnera",
		"terms_proposed_for_revision": "zaproponowano zmianę warunków",
	}.get(reason_id, "brak szczegółów" if reason_id.is_empty() else "inne uzasadnienie")


func respond_to_offer(offer_id: String, actor_country_id: String, response: String,
		current_date: String, available_budget_pln: int, counter_terms: Dictionary = {},
		reason_id: String = "") -> Dictionary:
	var offer := _find_offer(offer_id)
	if offer.is_empty() or offer.status != OFFER_PENDING:
		return _failure("offer_not_pending")
	if actor_country_id != offer.recipient_country_id or not _country_ids.has(actor_country_id):
		return _failure("not_recipient")
	if not DomainDate.is_valid(current_date) or current_date < _current_date:
		return _failure("invalid_date")
	if response not in [OFFER_ACCEPTED, OFFER_REJECTED, "COUNTEROFFER"]:
		return _failure("invalid_response")
	var terms: Dictionary = offer.terms
	if response == OFFER_ACCEPTED:
		var cost: int = terms.cost_pln
		if cost > available_budget_pln:
			return _failure("insufficient_funds")
		if _has_active_agreement(offer.sender_country_id, offer.recipient_country_id,
				str(terms.agreement_type), current_date):
			return _failure("already_in_force")
		var end_date := DomainDate.add_days(current_date, int(terms.duration_days))
		if end_date.is_empty():
			return _failure("invalid_date")
		var agreement_id := "defense-pact-%08d" % _next_agreement_id
		_next_agreement_id += 1
		var agreement := {"agreement_id": agreement_id, "offer_id": offer_id,
			"agreement_type": terms.agreement_type,
			"country_a_id": offer.sender_country_id,
			"country_b_id": offer.recipient_country_id,
			"payer_country_id": _player_country_id,
			"cost_pln": cost, "duration_days": terms.duration_days,
			"exit_notice_days": terms.exit_notice_days,
			"obligations": terms.obligations.duplicate(),
			"start_date": current_date, "end_date": end_date,
			"status": AGREEMENT_ACTIVE,
			"history": [_history_entry(current_date, actor_country_id, AGREEMENT_ACTIVE,
				"agreement_entered_into_force")]}
		_agreements.append(agreement)
		offer.status = OFFER_ACCEPTED
		offer.agreement_id = agreement_id
		offer.response_reason_id = reason_id if not reason_id.is_empty() else "accepted_by_recipient"
		offer.history.append(_history_entry(current_date, actor_country_id, OFFER_ACCEPTED,
			offer.response_reason_id))
		_store_offer(offer)
		_apply_relationship_change(offer.sender_country_id, offer.recipient_country_id,
			current_date, 5, 5, 10, "agreement_entered_into_force", offer_id)
		_current_date = current_date
		return {"success": true, "reason": "", "response": OFFER_ACCEPTED,
			"cost_pln": cost, "offer": offer.duplicate(true), "agreement": agreement.duplicate(true)}
	if response == OFFER_REJECTED:
		offer.status = OFFER_REJECTED
		offer.response_reason_id = reason_id if not reason_id.is_empty() else "rejected_by_recipient"
		offer.history.append(_history_entry(current_date, actor_country_id, OFFER_REJECTED,
			offer.response_reason_id))
		_store_offer(offer)
		_apply_relationship_change(offer.sender_country_id, offer.recipient_country_id,
			current_date, -2, 0, 0, "offer_rejected", offer_id)
		_current_date = current_date
		return {"success": true, "reason": "", "response": OFFER_REJECTED,
			"cost_pln": 0, "offer": offer.duplicate(true), "agreement": {}}
	if not _is_valid_terms(counter_terms) or _has_active_agreement(offer.sender_country_id,
			offer.recipient_country_id, str(counter_terms.get("agreement_type", "")), current_date):
		return _failure("invalid_counter_terms")
	offer.status = OFFER_COUNTERED
	offer.response_reason_id = reason_id if not reason_id.is_empty() else "terms_proposed_for_revision"
	var counter_offer_id := "diplomatic-offer-%08d" % _next_offer_id
	var new_offer := _new_offer(actor_country_id, offer.sender_country_id, counter_terms,
		current_date, mini(offer.counter_round + 1, 2), offer_id, "counteroffer_received")
	new_offer.offer_id = counter_offer_id
	offer.counter_offer_id = counter_offer_id
	offer.history.append(_history_entry(current_date, actor_country_id, "COUNTEROFFER",
		offer.response_reason_id))
	_store_offer(offer)
	_offers.append(new_offer)
	_current_date = current_date
	return {"success": true, "reason": "", "response": "COUNTEROFFER",
		"cost_pln": 0, "offer": offer.duplicate(true),
		"counter_offer": new_offer.duplicate(true), "agreement": {}}


func update_for_date(current_date: String) -> bool:
	if not DomainDate.is_valid(current_date) or current_date < _current_date:
		return false
	var changed := false
	for index in _agreements.size():
		var agreement: Dictionary = _agreements[index]
		if agreement.status != AGREEMENT_ACTIVE or agreement.end_date > current_date:
			continue
		agreement.status = AGREEMENT_EXPIRED
		agreement.history.append(_history_entry(current_date, "", AGREEMENT_EXPIRED,
			"term_completed"))
		_agreements[index] = agreement
		_apply_relationship_change(agreement.country_a_id, agreement.country_b_id,
			current_date, 0, 0, -2, "agreement_expired", agreement.offer_id)
		changed = true
	_current_date = current_date
	return changed


func _new_offer(sender_country_id: String, recipient_country_id: String,
		terms: Dictionary, current_date: String, counter_round: int,
		related_offer_id: String, reason_id: String) -> Dictionary:
	var offer_id := "diplomatic-offer-%08d" % _next_offer_id
	_next_offer_id += 1
	return {"offer_id": offer_id, "sender_country_id": sender_country_id,
		"recipient_country_id": recipient_country_id,
		"agreement_type": terms.agreement_type, "terms": terms.duplicate(true),
		"status": OFFER_PENDING, "created_date": current_date,
		"counter_round": counter_round, "related_offer_id": related_offer_id,
		"counter_offer_id": "", "agreement_id": "", "response_reason_id": "",
		"history": [_history_entry(current_date, sender_country_id, OFFER_PENDING, reason_id)]}


func _history_entry(date: String, actor_country_id: String, status: String,
		reason_id: String) -> Dictionary:
	return {"date": date, "actor_country_id": actor_country_id,
		"status": status, "reason_id": reason_id}


func _is_valid_terms(terms: Variant) -> bool:
	if not terms is Dictionary or not terms.has_all(["agreement_type", "cost_pln",
			"duration_days", "exit_notice_days", "obligations"]):
		return false
	if terms.agreement_type != AGREEMENT_DEFENSE_PACT or not terms.cost_pln is int \
			or terms.cost_pln < 0 or terms.cost_pln > MAX_COST_PLN \
			or not terms.duration_days is int or terms.duration_days < MIN_DURATION_DAYS \
			or terms.duration_days > MAX_DURATION_DAYS \
			or not terms.exit_notice_days is int or terms.exit_notice_days < 0 \
			or terms.exit_notice_days > MAX_EXIT_NOTICE_DAYS \
			or terms.exit_notice_days > terms.duration_days or not terms.obligations is Array:
		return false
	return terms.obligations == obligations_for_type(AGREEMENT_DEFENSE_PACT)


func _is_valid_relationship(row: Variant, current_date: String) -> bool:
	if not row is Dictionary or not row.has_all(["country_a_id", "country_b_id", "trust",
			"economic_cooperation", "security", "history"]) \
			or not _valid_pair(row.country_a_id, row.country_b_id) \
			or row.country_a_id >= row.country_b_id:
		return false
	for metric in ["trust", "economic_cooperation", "security"]:
		if not row.get(metric) is int or row[metric] < 0 or row[metric] > 100:
			return false
	if not row.history is Array or row.history.is_empty():
		return false
	for entry in row.history:
		if not entry is Dictionary or not entry.get("date") is String \
				or not DomainDate.is_valid(entry.date) or entry.date > current_date \
				or not entry.get("reason_id") is String \
				or not entry.get("trust") is int or not entry.get("economic_cooperation") is int \
				or not entry.get("security") is int:
			return false
	return true


func _is_valid_offer(row: Variant, current_date: String) -> bool:
	if not row is Dictionary or not row.has_all(["offer_id", "sender_country_id",
			"recipient_country_id", "agreement_type", "terms", "status", "created_date",
			"counter_round", "related_offer_id", "counter_offer_id", "agreement_id",
			"response_reason_id", "history"]) \
			or not row.get("offer_id") is String or _offer_number(row.offer_id) < 1 \
			or not _valid_pair(row.sender_country_id, row.recipient_country_id) \
			or row.agreement_type != AGREEMENT_DEFENSE_PACT or not _is_valid_terms(row.terms) \
			or row.status not in [OFFER_PENDING, OFFER_COUNTERED, OFFER_ACCEPTED, OFFER_REJECTED] \
			or not row.get("created_date") is String or not DomainDate.is_valid(row.created_date) \
			or row.created_date > current_date or not row.get("counter_round") is int \
			or row.counter_round < 0 or row.counter_round > 2 \
			or not row.get("related_offer_id") is String or not row.get("counter_offer_id") is String \
			or not row.get("agreement_id") is String or not row.get("response_reason_id") is String \
			or not row.get("history") is Array or row.history.is_empty():
		return false
	if row.status == OFFER_ACCEPTED and row.agreement_id.is_empty():
		return false
	if row.status != OFFER_ACCEPTED and not row.agreement_id.is_empty():
		return false
	for entry in row.history:
		if not entry is Dictionary or not entry.get("date") is String \
				or not DomainDate.is_valid(entry.date) or entry.date > current_date \
				or not _country_ids.has(str(entry.get("actor_country_id", ""))) \
				or not entry.get("status") is String or not entry.get("reason_id") is String:
			return false
	return true


func _is_valid_agreement(row: Variant, current_date: String) -> bool:
	if not row is Dictionary or not row.has_all(["agreement_id", "offer_id", "agreement_type",
			"country_a_id", "country_b_id", "payer_country_id", "cost_pln", "duration_days",
			"exit_notice_days", "obligations", "start_date", "end_date", "status", "history"]) \
			or not row.get("agreement_id") is String or _agreement_number(row.agreement_id) < 1 \
			or not row.get("offer_id") is String or not _valid_pair(row.country_a_id, row.country_b_id) \
			or row.agreement_type != AGREEMENT_DEFENSE_PACT \
			or not _country_ids.has(row.payer_country_id) or not _is_valid_terms({
				"agreement_type": row.agreement_type, "cost_pln": row.cost_pln,
				"duration_days": row.duration_days, "exit_notice_days": row.exit_notice_days,
				"obligations": row.obligations}) \
			or not row.get("start_date") is String or not row.get("end_date") is String \
			or not DomainDate.is_valid(row.start_date) or not DomainDate.is_valid(row.end_date) \
			or row.start_date > current_date or row.end_date <= row.start_date \
			or row.end_date != DomainDate.add_days(row.start_date, row.duration_days) \
			or row.status not in [AGREEMENT_ACTIVE, AGREEMENT_EXPIRED] \
			or (row.status == AGREEMENT_ACTIVE and row.end_date <= current_date) \
			or (row.status == AGREEMENT_EXPIRED and row.end_date > current_date) \
			or not row.get("history") is Array or row.history.is_empty():
		return false
	for entry in row.history:
		if not entry is Dictionary or not entry.get("date") is String \
				or not DomainDate.is_valid(entry.date) or entry.date > current_date \
				or not entry.get("status") is String or not entry.get("reason_id") is String:
			return false
	return true


func _accepted_offer_matches_agreement(offer: Dictionary, agreement: Dictionary) -> bool:
	var terms: Dictionary = offer.get("terms", {})
	var history: Array = offer.get("history", [])
	if history.is_empty() or not history.back() is Dictionary:
		return false
	var acceptance: Dictionary = history.back()
	return offer.get("status") == OFFER_ACCEPTED \
		and offer.get("agreement_id") == agreement.get("agreement_id") \
		and offer.get("sender_country_id") == agreement.get("country_a_id") \
		and offer.get("recipient_country_id") == agreement.get("country_b_id") \
		and agreement.get("payer_country_id") == _player_country_id \
		and offer.get("agreement_type") == agreement.get("agreement_type") \
		and terms.get("agreement_type") == agreement.get("agreement_type") \
		and terms.get("cost_pln") == agreement.get("cost_pln") \
		and terms.get("duration_days") == agreement.get("duration_days") \
		and terms.get("exit_notice_days") == agreement.get("exit_notice_days") \
		and terms.get("obligations") == agreement.get("obligations") \
		and acceptance.get("status") == OFFER_ACCEPTED \
		and acceptance.get("date") == agreement.get("start_date") \
		and acceptance.get("actor_country_id") == offer.get("recipient_country_id")


func _ensure_relationship(country_a_id: String, country_b_id: String, date: String) -> void:
	var key := _pair_key(country_a_id, country_b_id)
	if not _relationships.has(key):
		_relationships[key] = _create_relationship(country_a_id, country_b_id, date)


func _create_relationship(country_a_id: String, country_b_id: String, date: String) -> Dictionary:
	var first := country_a_id
	var second := country_b_id
	if second < first:
		var swap := first
		first = second
		second = swap
	var entry := {"date": date, "actor_country_id": "", "reason_id": "scenario_baseline",
		"trust": 50, "economic_cooperation": 50, "security": 50,
		"trust_delta": 0, "economic_cooperation_delta": 0, "security_delta": 0}
	return {"country_a_id": first, "country_b_id": second, "trust": 50,
		"economic_cooperation": 50, "security": 50, "history": [entry]}


func _apply_relationship_change(country_a_id: String, country_b_id: String, date: String,
		trust_delta: int, economic_delta: int, security_delta: int,
		reason_id: String, offer_id: String) -> void:
	_ensure_relationship(country_a_id, country_b_id, date)
	var key := _pair_key(country_a_id, country_b_id)
	var row: Dictionary = _relationships[key]
	row.trust = clampi(int(row.trust) + trust_delta, 0, 100)
	row.economic_cooperation = clampi(int(row.economic_cooperation) + economic_delta, 0, 100)
	row.security = clampi(int(row.security) + security_delta, 0, 100)
	row.history.append({"date": date, "actor_country_id": "", "reason_id": reason_id,
		"offer_id": offer_id, "trust": row.trust,
		"economic_cooperation": row.economic_cooperation, "security": row.security,
		"trust_delta": trust_delta, "economic_cooperation_delta": economic_delta,
		"security_delta": security_delta})
	_relationships[key] = row


func _has_active_agreement(country_a_id: String, country_b_id: String,
		agreement_type: String, date: String) -> bool:
	for agreement: Dictionary in _agreements:
		if agreement.status == AGREEMENT_ACTIVE and agreement.end_date > date \
				and agreement.agreement_type == agreement_type \
				and _pair_key(agreement.country_a_id, agreement.country_b_id) \
				== _pair_key(country_a_id, country_b_id):
			return true
	return false


func _find_offer(offer_id: String) -> Dictionary:
	for offer: Dictionary in _offers:
		if offer.offer_id == offer_id:
			return offer.duplicate(true)
	return {}


func _store_offer(offer: Dictionary) -> void:
	for index in _offers.size():
		if _offers[index].offer_id == offer.offer_id:
			_offers[index] = offer.duplicate(true)
			return


func _valid_pair(country_a_id: String, country_b_id: String) -> bool:
	return not country_a_id.is_empty() and not country_b_id.is_empty() \
		and country_a_id != country_b_id \
		and _country_ids.has(country_a_id) and _country_ids.has(country_b_id)


func _pair_key(country_a_id: String, country_b_id: String) -> String:
	return country_a_id + "|" + country_b_id if country_a_id < country_b_id \
		else country_b_id + "|" + country_a_id


func _offer_number(offer_id: String) -> int:
	if not offer_id.begins_with("diplomatic-offer-"):
		return -1
	var number := offer_id.trim_prefix("diplomatic-offer-").to_int()
	return number if number > 0 and "diplomatic-offer-%08d" % number == offer_id else -1


func _agreement_number(agreement_id: String) -> int:
	if not agreement_id.begins_with("defense-pact-"):
		return -1
	var number := agreement_id.trim_prefix("defense-pact-").to_int()
	return number if number > 0 and "defense-pact-%08d" % number == agreement_id else -1


func _failure(reason: String) -> Dictionary:
	return {"success": false, "reason": reason}


static func obligations_for_type(agreement_type: String) -> Array[String]:
	if agreement_type != AGREEMENT_DEFENSE_PACT:
		return []
	return ["annual_security_consultation", "consult_before_defensive_action"]
