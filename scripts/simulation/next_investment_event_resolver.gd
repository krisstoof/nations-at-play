extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")

const MAX_DAYS_TO_EVENT := 3_652_058


static func resolve(engine, country_id: String) -> Dictionary:
	if engine == null or not engine.is_initialized() or country_id.is_empty():
		return {"available": false, "reason": "invalid_target"}
	var current_date: String = engine.get_current_date()
	if not DomainDate.is_valid(current_date):
		return {"available": false, "reason": "invalid_current_date"}
	var investments: Array = engine.get_active_investments(country_id)
	if investments.is_empty():
		return {"available": false, "reason": "no_active_investments"}
	var due_by_date: Dictionary = {}
	var invalid_ids: Array[String] = []
	for investment in investments:
		if not _is_valid_investment(investment, current_date):
			invalid_ids.append(str(investment.get("order_id", "")) if investment is Dictionary else "")
			continue
		var end_date: String = investment.end_date
		if not due_by_date.has(end_date):
			due_by_date[end_date] = []
		due_by_date[end_date].append(investment)
	if due_by_date.is_empty():
		return {"available": false, "reason": "invalid_target", "invalid_order_ids": invalid_ids}
	var dates := due_by_date.keys()
	dates.sort()
	var target_date: String = dates[0]
	var orders: Array = due_by_date[target_date]
	orders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.order_id == b.order_id:
			return a.region_id < b.region_id
		return a.order_id < b.order_id)
	var target_order_ids: Array[String] = []
	var target_region_ids: Array[String] = []
	for order in orders:
		target_order_ids.append(order.order_id)
		if not target_region_ids.has(order.region_id):
			target_region_ids.append(order.region_id)
	target_region_ids.sort()
	var calendar_days_remaining := days_between(current_date, target_date)
	var days_remaining: int = orders[0].duration_days - orders[0].completed_days
	if days_remaining <= 0 or days_remaining != calendar_days_remaining:
		return {"available": false, "reason": "invalid_target", "invalid_order_ids": invalid_ids}
	return {"available": true, "reason": "", "target_date": target_date,
		"days_remaining": days_remaining,
		"order_ids": target_order_ids, "region_ids": target_region_ids,
		"region_id": target_region_ids[0] if target_region_ids.size() == 1 else "",
		"order_count": orders.size()}


static func _is_valid_investment(investment: Variant, current_date: String) -> bool:
	if not investment is Dictionary or not investment.has_all(["order_id", "region_id", "start_date",
			"end_date", "duration_days", "completed_days"]):
		return false
	if not investment.order_id is String or investment.order_id.is_empty() \
			or not investment.region_id is String or investment.region_id.is_empty() \
			or not investment.start_date is String or not investment.end_date is String \
			or not DomainDate.is_valid(investment.start_date) or not DomainDate.is_valid(investment.end_date) \
			or not investment.duration_days is int or investment.duration_days < 1 \
			or not investment.completed_days is int or investment.completed_days < 0 \
			or investment.completed_days >= investment.duration_days:
		return false
	if investment.end_date <= current_date or investment.start_date > current_date:
		return false
	var start_ordinal := DomainDate.ordinal_day(investment.start_date)
	var current_ordinal := DomainDate.ordinal_day(current_date)
	var end_ordinal := DomainDate.ordinal_day(investment.end_date)
	return start_ordinal >= 0 and current_ordinal >= start_ordinal and end_ordinal > current_ordinal \
		and end_ordinal - start_ordinal == investment.duration_days \
		and current_ordinal - start_ordinal == investment.completed_days \
		and end_ordinal - current_ordinal == investment.duration_days - investment.completed_days


static func days_between(start_date: String, end_date: String) -> int:
	if not DomainDate.is_valid(start_date) or not DomainDate.is_valid(end_date) or end_date < start_date:
		return -1
	var days := DomainDate.ordinal_day(end_date) - DomainDate.ordinal_day(start_date)
	return days if days >= 0 and days <= MAX_DAYS_TO_EVENT else -1
