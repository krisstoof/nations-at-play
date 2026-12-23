extends ConfirmationDialog
class_name InvestmentCancellationConfirmation

signal cancellation_confirmed(report: Dictionary)
signal cancellation_rejected(reason: String)

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const AppTheme = preload("res://themes/nations_at_play.tres")

var _engine
var _pending_order_id := ""
var _shown_quote: Dictionary = {}


func _ready() -> void:
	theme = AppTheme
	title = "Anuluj inwestycję"
	get_ok_button().text = "Potwierdź anulowanie"
	get_cancel_button().text = "Zachowaj inwestycję"
	confirmed.connect(_confirm_pending)
	canceled.connect(_clear_pending)


func configure(engine) -> void:
	_engine = engine
	_engine.date_changed.connect(_on_date_changed)
	_engine.investment_progressed.connect(_on_order_changed)
	_engine.investment_completed.connect(_on_order_changed)


func request_order(order_id: String) -> bool:
	if _engine == null or order_id.is_empty():
		return false
	_pending_order_id = order_id
	if not _refresh_quote():
		_clear_pending()
		return false
	popup_centered()
	return true


func get_pending_order_id() -> String:
	return _pending_order_id


func _quote_command() -> Dictionary:
	return {"type": "cancel_infrastructure_investment", "order_id": _pending_order_id}


func _refresh_quote() -> bool:
	if _engine == null or _pending_order_id.is_empty():
		return false
	var quote: Dictionary = _engine.quote_investment_cancellation(_quote_command())
	if not quote.get("available", false):
		if visible:
			hide()
		cancellation_rejected.emit(str(quote.get("reason", "order_not_active")))
		_clear_pending()
		return false
	_shown_quote = quote.duplicate(true)
	dialog_text = _describe_quote(_shown_quote)
	return true


func _describe_quote(quote: Dictionary) -> String:
	var duration: int = int(quote.get("duration_days", 0))
	var completed: int = int(quote.get("completed_days", 0))
	var percent: int = roundi(100.0 * float(completed) / float(duration)) if duration > 0 else 0
	return "Anulować inwestycję w regionie %s?\n\n" % str(quote.get("region_name", quote.get("region_id", ""))) \
		+ "Koszt poniesiony: %s zł\n" % Formatter.format_population(int(quote.get("cost_pln", 0))) \
		+ "Postęp: %d/%d dni (%d%%) · pozostało %d dni\n" % [completed, duration, percent,
			int(quote.get("remaining_days", 0))] \
		+ "Zwrot: %s zł\n" % Formatter.format_population(int(quote.get("refund_pln", 0))) \
		+ "Koszt netto: %s zł\n\n" % Formatter.format_population(int(quote.get("net_cost_pln", 0))) \
		+ "Anulowanie nie zwiększy poziomu infrastruktury."


func _on_date_changed(_date: String) -> void:
	if visible:
		_refresh_quote()


func _on_order_changed(order: Dictionary) -> void:
	if visible and str(order.get("order_id", "")) == _pending_order_id:
		_refresh_quote()


func _confirm_pending() -> void:
	if _engine == null or _pending_order_id.is_empty():
		_clear_pending()
		return
	var latest: Dictionary = _engine.quote_investment_cancellation(_quote_command())
	if not latest.get("available", false):
		cancellation_rejected.emit(str(latest.get("reason", "order_not_active")))
		_clear_pending()
		return
	if not _same_quote(latest, _shown_quote):
		_shown_quote = latest.duplicate(true)
		dialog_text = _describe_quote(_shown_quote)
		call_deferred("popup_centered")
		return
	var result: Dictionary = _engine.execute_command(_quote_command())
	if not result.get("success", false):
		cancellation_rejected.emit(str(result.get("reason", "invalid_order_state")))
		_clear_pending()
		return
	cancellation_confirmed.emit(result.cancellation_report.duplicate(true))
	_clear_pending()


func _same_quote(left: Dictionary, right: Dictionary) -> bool:
	for key in ["current_date", "completed_days", "remaining_days", "refund_pln", "net_cost_pln"]:
		if left.get(key) != right.get(key):
			return false
	return true


func _clear_pending() -> void:
	_pending_order_id = ""
	_shown_quote.clear()
