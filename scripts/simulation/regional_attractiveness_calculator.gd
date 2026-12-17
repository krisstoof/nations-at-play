extends RefCounted


static func calculate(infrastructure_index: int) -> Dictionary:
	if infrastructure_index < 0 or infrastructure_index > 100:
		return {"success": false, "error": "invalid_infrastructure"}
	return {"success": true, "attractiveness_score": infrastructure_index}
