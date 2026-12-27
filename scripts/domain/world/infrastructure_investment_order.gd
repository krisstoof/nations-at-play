extends RefCounted

# The engine owns the record; callers receive only deep copies.
static func create(order_id: String, region_id: String, country_id: String,
		investment_type_id: String, scale: String,
		quote: Dictionary, start_date: String, start_step_index: int) -> Dictionary:
	return {"order_id": order_id, "region_id": region_id, "country_id": country_id,
		"investment_type_id": investment_type_id, "investment_scale": scale,
		"cost_pln": quote.cost_pln,
		"duration_days": quote.duration_days, "completed_days": 0,
		"infrastructure_gain": quote.get("infrastructure_gain", 0),
		"employment_bonus_bps": quote.get("employment_bonus_bps", 0),
		"housing_capacity_people": quote.get("housing_capacity_people", 0),
		"start_date": start_date,
		"start_step_index": start_step_index, "end_date": quote.end_date, "status": "IN_PROGRESS"}
