extends RefCounted


static func calculate(infrastructure_index: int, employment_bonus_bps: int = 0) -> Dictionary:
	if infrastructure_index < 0 or infrastructure_index > 100:
		return {"success": false, "error": "invalid_infrastructure"}
	if employment_bonus_bps < 0 or employment_bonus_bps > 1_000:
		return {"success": false, "error": "invalid_employment_bonus"}
	return {"success": true, "attractiveness_score": floori(infrastructure_index / 2.0) \
		+ floori(employment_bonus_bps / 20.0)}
