extends RefCounted
class_name InvestmentCancellationReport

## Immutable facts about a cancelled order. This record never applies a refund.
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const REQUIRED_KEYS := ["report_id", "order_id", "region_id", "country_id", "investment_scale",
	"start_date", "cancellation_date", "cost_pln", "refund_pln", "net_cost_pln",
	"duration_days", "completed_days", "remaining_days"]

var report_id: String
var order_id: String
var region_id: String
var country_id: String
var investment_type_id: String = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID
var investment_scale: String
var start_date: String
var cancellation_date: String
var cost_pln: int
var refund_pln: int
var net_cost_pln: int
var duration_days: int
var completed_days: int
var remaining_days: int


static func create(order: Dictionary, cancellation_date: String,
		refund_pln: int) -> InvestmentCancellationReport:
	var duration: int = int(order.get("duration_days", 0))
	var completed: int = int(order.get("completed_days", -1))
	var cost: int = int(order.get("cost_pln", -1))
	return from_dictionary({
		"report_id": order.get("order_id", ""), "order_id": order.get("order_id", ""),
		"region_id": order.get("region_id", ""), "country_id": order.get("country_id", ""),
		"investment_type_id": order.get("investment_type_id", InvestmentConfig.DEFAULT_PROJECT_TYPE_ID),
		"investment_scale": order.get("investment_scale", ""),
		"start_date": order.get("start_date", ""), "cancellation_date": cancellation_date,
		"cost_pln": cost, "refund_pln": refund_pln, "net_cost_pln": cost - refund_pln,
		"duration_days": duration, "completed_days": completed,
		"remaining_days": duration - completed})


static func from_dictionary(value: Dictionary) -> InvestmentCancellationReport:
	if not is_valid(value):
		return null
	var normalized := value.duplicate(true)
	if not normalized.has("investment_type_id"):
		normalized["investment_type_id"] = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID
	var report := InvestmentCancellationReport.new()
	for key in REQUIRED_KEYS:
		report.set(key, normalized[key])
	report.investment_type_id = normalized.investment_type_id
	return report


func to_dictionary() -> Dictionary:
	var result := {}
	for key in REQUIRED_KEYS:
		result[key] = get(key)
	result["investment_type_id"] = investment_type_id
	return result


static func is_valid(value: Variant) -> bool:
	if not value is Dictionary or not value.has_all(REQUIRED_KEYS):
		return false
	var type_id: Variant = value.get("investment_type_id", InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
	if not type_id is String or not InvestmentConfig.is_project_type_available(type_id):
		return false
	for key in ["report_id", "order_id", "region_id", "country_id", "investment_scale",
			"start_date", "cancellation_date"]:
		if not value.get(key) is String or value[key].is_empty():
			return false
	if value.report_id != value.order_id or not _is_valid_order_id(value.order_id) \
			or not DomainDate.is_valid(value.start_date) \
			or not DomainDate.is_valid(value.cancellation_date) \
			or value.cancellation_date < value.start_date:
		return false
	for key in ["cost_pln", "refund_pln", "net_cost_pln", "duration_days",
			"completed_days", "remaining_days"]:
		if not value.get(key) is int:
			return false
	if value.cost_pln <= 0 or value.refund_pln < 0 or value.refund_pln > value.cost_pln \
			or value.net_cost_pln != value.cost_pln - value.refund_pln \
			or value.duration_days < 1 or value.duration_days > InvestmentConfig.MAX_CONTRACT_DURATION_DAYS \
			or value.completed_days < 0 or value.completed_days >= value.duration_days \
			or value.remaining_days != value.duration_days - value.completed_days:
		return false
	var scale := InvestmentConfig.get_scale(value.investment_scale)
	if scale.is_empty():
		return false
	var expected_refund: int = (value.cost_pln * value.remaining_days
		* InvestmentConfig.CANCELLATION_UNUSED_COST_REFUND_BPS) \
		/ (value.duration_days * InvestmentConfig.BASIS_POINTS)
	if value.refund_pln != expected_refund:
		return false
	var expected_date: String = value.start_date
	for _day in value.completed_days:
		expected_date = Calendar.next_day(expected_date)
		if expected_date.is_empty():
			return false
	return expected_date == value.cancellation_date


static func _is_valid_order_id(value: String) -> bool:
	if not value.begins_with("investment-"):
		return false
	var number: int = value.trim_prefix("investment-").to_int()
	return number > 0 and "investment-%08d" % number == value
