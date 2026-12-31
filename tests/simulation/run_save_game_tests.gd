extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Codec = preload("res://scripts/save/save_game_codec.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const Service = preload("res://scripts/save/save_game_service.gd")
const Validator = preload("res://scripts/save/save_game_validator.gd")
const MaintenanceConfig = preload("res://scripts/simulation/infrastructure_maintenance_config.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")

class RegionChangedReceiver extends RefCounted:
	var notification_count := 0
	var received_region_ids: Array[String] = []

	func on_regions_changed(region_ids: Array[String]) -> void:
		notification_count += 1
		received_region_ids.assign(region_ids)

var passed := 0
var failed := 0


func check(value: bool, message: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", message)


func make_engine(start_date: String = "2025-01-01") -> SimulationEngine:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	catalog.add_country(Country.new("XX", "Państwo testowe", "XX"))
	for i in 16:
		var id := "R%02d" % i
		catalog.add_region(Region.new(id, id, "PL", "PL", 1, id,
			Geometry.new("fixture", id, "EPSG:2180", "2025-01-01")))
	catalog.add_population_snapshot(PopulationSnapshot.new("R00", 0, "fixture", "2024-12-31", true))
	var engine := SimulationEngine.new()
	check(engine.initialize(catalog, {"scenario_id": "test", "country_id": "PL",
		"start_date": start_date, "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 16}) == OK, "engine fixture")
	return engine


func check_atomic_restore_rejection(engine: SimulationEngine, invalid_state: Dictionary,
		message: String) -> void:
	var before: Dictionary = engine.export_save_state()
	check(engine.restore_save_state(invalid_state) != OK and engine.export_save_state() == before,
		message)


func _initialize() -> void:
	_test_codec()
	_test_round_trip_and_atomic_rejection()
	_test_territorial_control_save_restore()
	_test_investment_cancellation_round_trip()
	_test_legacy_migration_save_compatibility()
	_test_legacy_upkeep_save_compatibility()
	_test_backup_recovery()
	_test_overwrite_preserves_campaigns()
	_test_semantic_rejections()
	_test_mistyped_save_rejections()
	_test_version_two_clock_migration()
	_test_domain_backup_recovery()
	_test_incompatible_previous_write_preserves_backup()
	_test_month_boundary_investment()
	_test_deterministic_continuation()
	_test_save_catalog_and_autosave_rotation()
	print("Save/load tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _test_codec() -> void:
	check(Service._normalize_schema_version(1) == 1
		and Service._normalize_schema_version(1.0) == 1,
		"schema versions accept exact int and JSON float representations")
	check(Service._normalize_schema_version(1.5) == null
		and Service._normalize_schema_version(INF) == null
		and Service._normalize_schema_version(NAN) == null
		and Service._normalize_schema_version("1") == null
		and Service._normalize_schema_version(2147483648) == null,
		"schema versions reject fractional, non-finite, mistyped and out-of-range values")
	var large := 9007199254740993
	var document := {"format_version": 1, "metadata": {"format_version": 1,
		"app_version": "test", "save_id": "test", "save_name": "Test",
		"scenario_id": "test", "country_id": "PL", "game_date": "2025-01-01",
		"step_index": large, "created_utc": "utc", "modified_utc": "utc"},
		"compatibility": {"scenario_id": "test", "country_id": "PL", "dataset_id": "fixture",
			"dataset_schema_version": 1, "administrative_reference_date": "2025-01-01",
			"population_dataset_id": "fixture", "simulation_rules_version": "test",
			"active_region_ids": [], "population_baseline_sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
			"rules_fingerprint": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
			"fingerprint": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"},
		"payload": {"simulation": {"scenario_id": "test", "country_id": "PL",
			"current_date": "2025-01-01", "money": large, "population": large, "step_index": large},
			"clock": {}, "view": {}}}
	var encoded: Dictionary = Codec.encode(document)
	check(encoded.success and encoded.text.contains("\"$int64\":\"9007199254740993\""), "64-bit values use exact decimal strings")
	var decoded: Dictionary = Codec.decode(encoded.text)
	check(decoded.success and decoded.document.payload.simulation.money == large,
		"64-bit integer round trips above 2^53")
	var clock_document := document.duplicate(true)
	var fraction := -2.1827872842550278e-11
	clock_document.payload.clock["fractional_usec"] = fraction
	var clock_encoded := Codec.encode(clock_document)
	var clock_decoded := Codec.decode(clock_encoded.text)
	check(clock_decoded.success
		and absf(clock_decoded.document.payload.clock.fractional_usec - fraction) < 1.0e-24,
		"the clock remainder from a live campaign survives JSON verification")
	var damaged: String = encoded.text.replace("9007199254740993", "9007199254740992")
	check(Codec.decode(damaged).error == "CHECKSUM_MISMATCH", "modified payload checksum rejected")
	var unsupported := document.duplicate(true)
	unsupported.format_version = 2
	var future_text: String = Codec.encode(unsupported).text
	var future_decoded: Dictionary = Codec.decode(future_text)
	check(future_decoded.success and Validator.validate_document(future_decoded.document).error == "UNSUPPORTED_VERSION",
		"unsupported version has explicit error")
	var float_schema := document.duplicate(true)
	float_schema.compatibility.dataset_schema_version = 1.0
	var float_schema_encoded: Dictionary = Codec.encode(float_schema)
	var float_schema_decoded: Dictionary = Codec.decode(float_schema_encoded.text)
	check(float_schema_decoded.success
		and Validator.validate_document(float_schema_decoded.document).error == "INVALID_COMPATIBILITY",
		"persisted compatibility documents still require an integer schema version")
	check(not Codec.decode("{truncated").success, "truncated JSON rejected")
	check(not Codec._is_int64_text("9223372036854775808") and not Codec._is_int64_text("1e5")
		and not Codec._is_int64_text(""), "invalid integer encodings rejected")


func _test_round_trip_and_atomic_rejection() -> void:
	var engine := make_engine()
	var clock := Clock.new()
	check(clock.configure(engine) == OK, "clock configured")
	check(engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "MEDIUM"}).success, "investment started")
	check(engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R01", "scale": "SMALL"}).success, "parallel investment started")
	for _day in 13:
		engine.step()
	clock.set_speed(3)
	clock.set_paused(false)
	clock.advance(0.5 / float(clock.get_days_per_second()))
	clock.advance(0.0000003)
	clock.set_paused(true)
	var compatibility := Service.build_compatibility(engine, engine._catalog,
		{"dataset_id": "fixture", "schema_version": 1, "administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-test-%d" % Time.get_ticks_usec()
	var repository := Repository.new(test_dir)
	var service := Service.new()
	service.repository = repository
	var save_result: Dictionary = service.save("slot_01", engine, clock, "Test kampanii", compatibility)
	check(save_result.success, "save active investment")
	var close_zoom_document: Dictionary = repository.load_document("slot_01").document
	close_zoom_document.payload.view.zoom = 24.0
	check(Validator.validate_document(close_zoom_document).success,
		"save validator accepts the closer supported camera zoom")
	close_zoom_document.payload.view.zoom = 24.01
	check(Validator.validate_document(close_zoom_document).error == "INVALID_VIEW_STATE",
		"save validator rejects zoom above the supported camera limit")
	var second := make_engine()
	var second_clock := Clock.new()
	check(second_clock.configure(second) == OK, "restore clock configured")
	var unconfigured_clock := Clock.new()
	var unconfigured_before: Dictionary = second.export_save_state()
	var rejected_clock_load := service.restore("slot_01", second, unconfigured_clock, compatibility)
	check(not rejected_clock_load.get("success", false)
		and second.export_save_state() == unconfigured_before,
		"unconfigured clock cannot produce false-success restore")
	var load_result: Dictionary = service.restore("slot_01", second, second_clock, compatibility)
	check(load_result.success, "restore save into new engine")
	check(load_result.success and load_result.metadata.step_index == second.get_step_index()
		and load_result.metadata.step_index == engine.get_step_index(),
		"successful restore step matches save metadata and source")
	check(second.get_current_date() == engine.get_current_date() and second.get_step_index() == engine.get_step_index(),
		"date and step restored")
	check(second.get_investment_budget("PL") == engine.get_investment_budget("PL"), "budget restored exactly")
	check(second.get_reader().get_region_population("R00") == 0, "known population zero remains distinct")
	check(second.get_active_investment("R00").completed_days == 13, "investment progress restored")
	check(second.get_active_investment("R01").completed_days == 13, "parallel investment progress restored")
	check(second.get_reader().get_region_state("R00").active_order_ids == ["investment-00000001"], "order linkage restored")
	var reused_active_id_state: Dictionary = engine.export_save_state()
	reused_active_id_state.next_order_id = 1
	check_atomic_restore_rejection(second, reused_active_id_state,
		"restore rejects a next investment ID reused by an active order atomically")
	check(second_clock.is_paused() and second_clock.get_speed() == 3
		and second_clock.get_accumulated_usec() == clock.get_accumulated_usec()
		and is_equal_approx(second_clock.get_fractional_usec(), clock.get_fractional_usec()),
		"clock progress and fractional remainder restored paused")
	var date_signal_connections := second.date_changed.get_connections().size()
	check(service.restore("slot_01", second, second_clock, compatibility).success
		and second.date_changed.get_connections().size() == date_signal_connections,
		"repeated load does not add engine signal connections")
	var previous_date := second.get_current_date()
	var previous_budget: int = second.get_investment_budget("PL")
	var invalid_state: Dictionary = second.export_save_state()
	invalid_state.regions[0].region_id = "UNKNOWN"
	check(second.restore_save_state(invalid_state) != OK and second.get_current_date() == previous_date
		and second.get_investment_budget("PL") == previous_budget, "failed restore leaves live world unchanged")
	var invalid_document: Dictionary = service.create_document(engine, clock, "bad region",
		compatibility).document
	invalid_document.payload.simulation.regions[0].region_id = "UNKNOWN"
	check(repository.save_document("slot_02", invalid_document).success,
		"semantically invalid save can carry a valid re-created checksum")
	check(not service.restore("slot_02", second, second_clock, compatibility).success
		and second.get_current_date() == previous_date
		and second.get_investment_budget("PL") == previous_budget,
		"semantic rejection leaves current campaign untouched")
	for _day in 77:
		second.step()
	check(second.get_active_investment("R00").is_empty()
		and second.get_reader().get_infrastructure_index("R00") == 30, "remaining investment applies effect once")
	check(second.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "SMALL"}).success
		and second.get_active_investment("R00").order_id == "investment-00000003",
		"next investment ID remains unique after load")
	var bad_compatibility := compatibility.duplicate(true)
	bad_compatibility.dataset_id = "different"
	check(not service.load_slot("slot_01", bad_compatibility).success, "incompatible dataset rejected")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_territorial_control_save_restore() -> void:
	var source := make_engine()
	var original_population: Variant = source.get_reader().get_region_population("R02")
	var first_receiver := RegionChangedReceiver.new()
	var second_receiver := RegionChangedReceiver.new()
	source.regions_changed.connect(first_receiver.on_regions_changed)
	source.regions_changed.connect(second_receiver.on_regions_changed)
	check(source.apply_territorial_control_change({
		"region_id": "R02", "owner_country_id": "PL", "controller_country_id": "XX",
		"is_disputed": true, "reason_id": "military_occupation",
	}) == OK, "campaign accepts a validated occupation and dispute")
	check(first_receiver.notification_count == 1 and second_receiver.notification_count == 1
		and first_receiver.received_region_ids == ["R02"]
		and second_receiver.received_region_ids == ["R02"],
		"both typed Array[String] signal receivers get exactly one changed-region notification")
	check(source.get_country_id() == "PL"
		and source.get_reader().get_region_population("R02") == original_population,
		"territorial change keeps player identity and population separate")
	var saved: Dictionary = source.export_save_state()
	var target := make_engine()
	check(target.restore_save_state(saved) == OK, "disputed occupation restores from campaign save")
	var restored_control = target.get_reader().get_region_state("R02").territorial_control
	var restored_history: Array[Dictionary] = target.get_reader().get_control_change_history("R02")
	check(restored_control.owner_country_id == "PL" and restored_control.controller_country_id == "XX"
		and restored_control.is_disputed and restored_history.size() == 1
		and restored_history[0].date == "2025-01-01"
		and restored_history[0].reason_id == "military_occupation"
		and restored_history[0].previous_control.controller_country_id == "PL",
		"save preserves owner, controller, dispute, date, cause, and previous state")
	var unknown_history := saved.duplicate(true)
	unknown_history.territorial_control_history[0].region_id = "UNKNOWN"
	check_atomic_restore_rejection(target, unknown_history,
		"unknown control-history region is rejected before campaign state changes")

	var legacy := make_engine()
	var legacy_snapshot: Dictionary = make_engine().export_save_state()
	legacy_snapshot.erase("territorial_control_history")
	for row: Dictionary in legacy_snapshot.regions:
		row.erase("is_disputed")
	check(legacy.restore_save_state(legacy_snapshot) == OK
		and legacy.get_reader().get_control_change_history().is_empty()
		and not legacy.get_reader().get_region_state("R02").territorial_control.is_disputed,
		"pre-feature save initializes no dispute and empty control history")
	var unsupported_legacy := legacy_snapshot.duplicate(true)
	unsupported_legacy.regions[2].controller_country_id = "XX"
	var before: Dictionary = legacy.export_save_state()
	check(legacy.restore_save_state(unsupported_legacy) != OK and legacy.export_save_state() == before,
		"legacy save with unrecorded changed control is rejected atomically")
	var fresh := make_engine()
	check(fresh.get_reader().get_region_state("R02").territorial_control.controller_country_id == "PL"
		and fresh.get_reader().get_control_change_history().is_empty(),
		"new campaign starts from scenario ownership and control")
	source = null
	target = null
	legacy = null
	fresh = null


func _test_investment_cancellation_round_trip() -> void:
	var source := make_engine()
	var source_clock := Clock.new()
	check(source_clock.configure(source) == OK, "cancellation source clock configures")
	var started: Dictionary = source.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "SMALL"})
	check(started.success and source.execute_command({"type": "cancel_infrastructure_investment",
		"order_id": started.get("order", {}).get("order_id", "")}).success,
		"cancellation source records a refund before saving")
	var compatibility := Service.build_compatibility(source, source._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-cancellation-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	check(service.save("slot_01", source, source_clock, "Cancelled investment", compatibility).success,
		"campaign with a cancellation report and refund saves")
	var target := make_engine()
	var target_clock := Clock.new()
	check(target_clock.configure(target) == OK, "cancellation target clock configures")
	var loaded: Dictionary = service.restore("slot_01", target, target_clock, compatibility)
	check(loaded.success and target.get_investment_cancellation_reports() == source.get_investment_cancellation_reports()
		and target.get_current_month_finances("PL").investment_refunds_pln == 40_000_000
		and target.get_investment_budget("PL") == 4_990_000_000,
		"save codec restores cancellation history and its reconciled balance without refunding again")
	var balance: int = target.get_investment_budget("PL")
	check(not target.execute_command({"type": "cancel_infrastructure_investment",
		"order_id": started.order.order_id}).success and target.get_investment_budget("PL") == balance,
		"loaded cancellation history cannot apply a second refund")
	var invalid_report_state: Dictionary = source.export_save_state()
	invalid_report_state.investment_cancellation_reports[0].refund_pln += 1
	invalid_report_state.investment_cancellation_reports[0].net_cost_pln -= 1
	check(target.restore_save_state(invalid_report_state) != OK
		and target.get_investment_budget("PL") == balance,
		"restore rejects a self-consistent but formula-invalid cancellation refund atomically")
	var reused_cancelled_id_state: Dictionary = source.export_save_state()
	reused_cancelled_id_state.next_order_id = 1
	check_atomic_restore_rejection(target, reused_cancelled_id_state,
		"restore rejects a next investment ID reused by a cancelled order atomically")
	var mismatched_current_refunds: Dictionary = source.export_save_state()
	mismatched_current_refunds.month_finances.investment_refunds_pln += 1
	mismatched_current_refunds.month_finances.net_change_pln += 1
	mismatched_current_refunds.month_finances.closing_balance_pln += 1
	mismatched_current_refunds.budget_pln += 1
	check_atomic_restore_rejection(target, mismatched_current_refunds,
		"restore rejects a current-month refund ledger that differs from cancellation reports atomically")
	var completed := make_engine()
	check(completed.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "SMALL"}).success,
		"completed report fixture starts an investment")
	for _day in 30:
		completed.step()
	var reused_completed_id_state: Dictionary = completed.export_save_state()
	reused_completed_id_state.next_order_id = 1
	check(reused_completed_id_state.investment_completion_reports.size() == 1,
		"completed report fixture records a historical order")
	check_atomic_restore_rejection(make_engine(), reused_completed_id_state,
		"restore rejects a next investment ID reused by a completed order atomically")
	var closed_refund := make_engine("2025-01-31")
	var closed_start: Dictionary = closed_refund.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "SMALL"})
	check(closed_start.success and closed_refund.execute_command({"type": "cancel_infrastructure_investment",
		"order_id": closed_start.order.order_id}).success and closed_refund.step().success,
		"closed refund fixture cancels and closes its month")
	var mismatched_closed_refunds: Dictionary = closed_refund.export_save_state()
	mismatched_closed_refunds.last_month_finances.investment_refunds_pln += 1
	mismatched_closed_refunds.last_month_finances.net_change_pln += 1
	mismatched_closed_refunds.last_month_finances.closing_balance_pln += 1
	mismatched_closed_refunds.month_finances.opening_balance_pln += 1
	mismatched_closed_refunds.month_finances.closing_balance_pln += 1
	mismatched_closed_refunds.budget_pln += 1
	check_atomic_restore_rejection(make_engine("2025-01-31"), mismatched_closed_refunds,
		"restore rejects a latest closed-month refund ledger that differs from cancellation reports atomically")
	var legacy := make_engine()
	check(legacy.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "SMALL"}).success,
		"legacy finance fixture starts without a cancellation")
	var legacy_state: Dictionary = legacy.export_save_state()
	legacy_state.erase("investment_cancellation_reports")
	legacy_state.month_finances.erase("investment_refunds_pln")
	var legacy_target := make_engine()
	check(legacy_target.restore_save_state(legacy_state) == OK
		and legacy_target.get_current_month_finances("PL").investment_refunds_pln == 0,
		"legacy save without the refund ledger normalizes the optional amount to zero")
	var legacy_closed := make_engine("2025-01-31")
	check(legacy_closed.step().success, "legacy closed-period fixture creates a prior month")
	var legacy_closed_state: Dictionary = legacy_closed.export_save_state()
	legacy_closed_state.erase("investment_cancellation_reports")
	legacy_closed_state.last_month_finances.erase("investment_refunds_pln")
	legacy_closed_state.month_finances.erase("investment_refunds_pln")
	var legacy_closed_target := make_engine("2025-01-31")
	check(legacy_closed_target.restore_save_state(legacy_closed_state) == OK
		and legacy_closed_target.get_last_month_finances("PL").investment_refunds_pln == 0
		and legacy_closed_target.get_last_month_summary().investment_refunds_pln == 0,
		"legacy closed finance and monthly report both normalize missing refunds to zero")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_legacy_migration_save_compatibility() -> void:
	var source := make_engine()
	var source_clock := Clock.new()
	check(source_clock.configure(source) == OK, "legacy migration source clock configures")
	check(source.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "MEDIUM"}).success,
		"legacy migration fixture starts a medium project")
	for _day in 12:
		source.step()
	var compatibility := Service.build_compatibility(source, source._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var service := Service.new()
	var test_dir := "res://.godot/save-legacy-migration-%d" % Time.get_ticks_usec()
	service.repository = Repository.new(test_dir)
	var created: Dictionary = service.create_document(source, source_clock,
		"Legacy migration", compatibility)
	check(created.success and not created.document.compatibility.has(Validator.LEGACY_COMPATIBILITY_KEY),
		"new save excludes internal legacy compatibility metadata")
	if not created.success:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
		return
	var legacy_document: Dictionary = created.document.duplicate(true)
	legacy_document.compatibility = compatibility[Validator.LEGACY_COMPATIBILITY_KEY][1].duplicate(true)
	legacy_document.payload.simulation.migration_config = MigrationConfig.legacy_defaults()
	legacy_document.payload.simulation.erase("infrastructure_maintenance_config")
	legacy_document.payload.simulation.orders[0].erase("investment_type_id")
	for period in [legacy_document.payload.simulation.month_finances,
		legacy_document.payload.simulation.last_month_finances]:
		period.erase("finance_ledger_version")
		period.erase("diplomatic_expenses_pln")
		period.erase("infrastructure_maintenance_due_pln")
		period.erase("infrastructure_maintenance_paid_pln")
		period.erase("infrastructure_maintenance_unpaid_pln")
	check(Validator.validate_document(legacy_document, compatibility).success,
		"previous rules fingerprint and four-field migration config remain compatible")
	check(_write_checksummed_document(service.repository, "slot_01", legacy_document),
		"legacy migration save fixture is written with a valid checksum")
	var resumed := make_engine()
	var resumed_clock := Clock.new()
	check(resumed_clock.configure(resumed) == OK, "legacy migration target clock configures")
	var restored: Dictionary = service.restore("slot_01", resumed, resumed_clock, compatibility)
	check(restored.success and resumed.export_save_state().migration_config == MigrationConfig.defaults(),
		"legacy migration save restores and normalizes to the v2 default config")
	check(resumed.get_current_date() == "2025-01-13"
		and resumed.get_investment_budget("PL") == 4_800_000_000
		and resumed.get_active_investment("R00").investment_type_id == "TRANSPORT"
		and resumed.get_active_investment("R00").completed_days == 12,
		"old compatibility fingerprint migrates an in-progress untyped order without another charge")
	check(resumed.export_save_state().infrastructure_maintenance_config == MaintenanceConfig.defaults(),
		"legacy save without maintenance parameters adopts the versioned default balance")
	var incompatible_legacy := legacy_document.duplicate(true)
	incompatible_legacy.compatibility.dataset_id = "other-fixture"
	check(not Validator.validate_document(incompatible_legacy, compatibility).success,
		"legacy fingerprint compatibility still rejects a different dataset")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_legacy_upkeep_save_compatibility() -> void:
	var source := make_engine("2025-01-31")
	check(source.step().success, "legacy upkeep fixture closes a month without maintenance")
	var clock := Clock.new()
	check(clock.configure(source) == OK, "legacy upkeep source clock configures")
	var compatibility := Service.build_compatibility(source, source._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
			"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var service := Service.new()
	service.repository = Repository.new("res://.godot/save-legacy-upkeep-%d" % Time.get_ticks_usec())
	var created: Dictionary = service.create_document(source, clock, "Legacy upkeep", compatibility)
	check(created.success and compatibility.get(Validator.LEGACY_COMPATIBILITY_KEY, []).size() >= 2,
		"compatibility builder retains the immediately previous rules signature")
	if not created.success:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(service.repository.directory))
		return
	var legacy_document: Dictionary = created.document.duplicate(true)
	legacy_document.compatibility = compatibility[Validator.LEGACY_COMPATIBILITY_KEY][2].duplicate(true)
	legacy_document.payload.simulation.erase("infrastructure_maintenance_config")
	for period in [legacy_document.payload.simulation.month_finances,
		legacy_document.payload.simulation.last_month_finances]:
		period.erase("finance_ledger_version")
		period.erase("diplomatic_expenses_pln")
		period.erase("infrastructure_maintenance_due_pln")
		period.erase("infrastructure_maintenance_paid_pln")
		period.erase("infrastructure_maintenance_unpaid_pln")
	for key in ["finance_ledger_version", "diplomatic_expenses_pln",
			"infrastructure_maintenance_due_pln",
			"infrastructure_maintenance_paid_pln", "infrastructure_maintenance_unpaid_pln"]:
		legacy_document.payload.simulation.last_month_summary.erase(key)
	for region in legacy_document.payload.simulation.regions:
		if region.region_id == "R00":
			region.infrastructure_index = 35
	check(_write_checksummed_document(service.repository, "slot_01", legacy_document),
		"legacy upkeep campaign is stored with its original checksum")
	var target := make_engine("2025-01-31")
	var target_clock := Clock.new()
	check(target_clock.configure(target) == OK, "legacy upkeep target clock configures")
	var loaded: Dictionary = service.restore("slot_01", target, target_clock, compatibility)
	var historical: Dictionary = target.get_last_month_summary()
	check(loaded.success and historical.get("infrastructure_maintenance_due_pln") == 0
		and historical.get("infrastructure_maintenance_paid_pln") == 0
		and target.get_last_month_finances("PL").infrastructure_maintenance_unpaid_pln == 0,
		"legacy closed months keep zero historical upkeep and no reconstructed debt")
	var next_day: Dictionary = target.step()
	var current: Dictionary = target.get_current_month_finances("PL")
	check(next_day.success and current.infrastructure_maintenance_due_pln == 10_000
		and current.infrastructure_maintenance_paid_pln == 10_000
		and target.get_investment_budget("PL") == 4_999_990_000,
		"legacy campaign begins charging known upkeep from its next simulation day")
	var invalid_config: Dictionary = target.export_save_state()
	invalid_config.infrastructure_maintenance_config.config_version = 2
	check_atomic_restore_rejection(target, invalid_config,
		"restore rejects an unknown maintenance configuration version atomically")
	var invalid_ledger: Dictionary = target.export_save_state()
	invalid_ledger.month_finances.infrastructure_maintenance_unpaid_pln += 1
	check_atomic_restore_rejection(target, invalid_ledger,
		"restore rejects a maintenance shortfall that does not reconcile with the ledger")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(service.repository.directory))


func _test_deterministic_continuation() -> void:
	var control := make_engine()
	var resumed := make_engine()
	var control_clock := Clock.new()
	var saved_clock := Clock.new()
	check(control_clock.configure(control) == OK and saved_clock.configure(resumed) == OK,
		"determinism clocks configured")
	for engine in [control, resumed]:
		var base_state: RegionState = engine._world.get_region_state("R00")
		check(engine._world.replace_region_state(RegionState.new("R00",
			base_state.territorial_control, 35, base_state.population,
			base_state.active_order_ids)) == OK,
			"determinism fixture has known infrastructure upkeep")
		check(engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R00", "scale": "MEDIUM"}).success, "determinism investment")
		check(engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R01", "scale": "SMALL"}).success, "determinism parallel investment")
	for _day in 45:
		control.step()
		resumed.step()
	var compatibility := Service.build_compatibility(resumed, resumed._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-determinism-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	check(service.save("slot_01", resumed, saved_clock, "Determinism", compatibility).success,
		"save determinism checkpoint")
	var reloaded := make_engine()
	var reloaded_clock := Clock.new()
	check(reloaded_clock.configure(reloaded) == OK
		and service.restore("slot_01", reloaded, reloaded_clock, compatibility).success,
		"reload determinism checkpoint")
	var closed_months := [0]
	reloaded.month_closed.connect(func(_summary: Dictionary) -> void: closed_months[0] += 1)
	for days in [1, 30, 365, 3650]:
		for _day in days:
			control.step()
			reloaded.step()
		check(control.export_save_state() == reloaded.export_save_state(),
			"deterministic continuation after %d additional days" % days)
	check(control_clock.is_paused() and reloaded_clock.is_paused(), "determinism sessions remain paused")
	check(closed_months[0] >= 2, "loaded campaign can close multiple subsequent months")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_month_boundary_investment() -> void:
	var control := make_engine("2025-01-02")
	var source := make_engine("2025-01-02")
	var target_engine := make_engine()
	var clock := Clock.new()
	var restored_clock := Clock.new()
	check(clock.configure(source) == OK and restored_clock.configure(target_engine) == OK,
		"month-boundary clocks configured")
	for _day in 29:
		control.step()
		source.step()
	check(source.get_current_date() == "2025-01-31", "month-boundary fixture reaches January 31")
	clock.set_paused(true)
	check(source.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "SMALL"}).success,
		"investment can be placed while paused at month end")
	check(control.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "SMALL"}).success,
		"control investment placed at month end")
	var compatibility := Service.build_compatibility(source, source._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-month-boundary-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	check(service.save("slot_01", source, clock, "Month boundary", compatibility).success,
		"save paused investment at month end")
	check(service.restore("slot_01", target_engine, restored_clock, compatibility).success,
		"restore paused investment at month end")
	control.step()
	target_engine.step()
	check(control.get_current_date() == "2025-02-01"
		and control.export_save_state() == target_engine.export_save_state(),
		"month-boundary investment resumes deterministically after load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_backup_recovery() -> void:
	var test_dir := "res://.godot/save-backup-test-%d" % Time.get_ticks_usec()
	var repository := Repository.new(test_dir)
	var document := {"format_version": 1, "metadata": {"format_version": 1, "app_version": "test",
		"save_id": "id", "save_name": "name",
		"scenario_id": "test", "country_id": "PL", "game_date": "2025-01-01", "step_index": 0,
		"created_utc": "utc", "modified_utc": "utc"},
		"compatibility": {"scenario_id": "test", "country_id": "PL", "dataset_id": "fixture",
			"dataset_schema_version": 1, "administrative_reference_date": "2025-01-01",
			"population_dataset_id": "fixture", "simulation_rules_version": "test",
			"active_region_ids": [], "population_baseline_sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
			"rules_fingerprint": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
			"fingerprint": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"},
		"payload": {"simulation": {"scenario_id": "test", "country_id": "PL",
			"current_date": "2025-01-01", "step_index": 0}, "clock": {}, "view": {"camera_x": 0.0,
			"camera_y": 0.0, "zoom": 1.0, "map_mode": 0,
			"selected_region_id": "", "legend_expanded": false}}}
	check(repository.save_document("slot_01", document).success, "first atomic file save")
	document.metadata.game_date = "2025-01-02"
	document.metadata.modified_utc = "utc-2"
	document.payload.simulation.current_date = "2025-01-02"
	check(repository.save_document("slot_01", document).success, "replacement saves backup")
	var main_path := ProjectSettings.globalize_path(repository.slot_path("slot_01"))
	var backup_path := main_path + ".bak"
	var file := FileAccess.open(main_path, FileAccess.WRITE)
	file.store_string("{truncated")
	file.close()
	var corrupt_main := repository.slot_metadata("slot_01")
	check(corrupt_main.available and corrupt_main.get("recovery_available", false)
		and corrupt_main.get("main_state") == "corrupt"
		and corrupt_main.backup_metadata.game_date == "2025-01-01",
		"corrupt main is distinguished from usable backup metadata")
	var missing_error: Dictionary = repository.load_document("slot_01")
	check(not missing_error.success and missing_error.backup_available,
		"repository does not silently load backup after corrupt main")
	DirAccess.remove_absolute(main_path)
	var missing_main := repository.slot_metadata("slot_01")
	check(missing_main.get("main_state") == "missing" and missing_main.recovery_available
		and missing_main.metadata.game_date == "2025-01-01",
		"missing main still exposes valid backup metadata")
	file = FileAccess.open(backup_path, FileAccess.WRITE)
	file.store_string("{also broken")
	file.close()
	var both_corrupt := repository.slot_metadata("slot_01")
	check(not both_corrupt.available and not both_corrupt.recovery_available
		and both_corrupt.get("backup_state") == "corrupt", "two corrupt copies are unavailable")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_overwrite_preserves_campaigns() -> void:
	var engine := make_engine()
	var clock := Clock.new()
	clock.configure(engine)
	var target_engine := make_engine()
	var target_clock := Clock.new()
	target_clock.configure(target_engine)
	var compatibility := Service.build_compatibility(engine, engine._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-overwrite-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	var repository = service.repository
	var other_slots := ["slot_02", "slot_03", "quicksave"]
	var other_metadata := {}
	for slot: String in other_slots:
		check(service.save(slot, engine, clock, "Untouched " + slot, compatibility).success,
			"prepare an independent campaign in " + slot)
		other_metadata[slot] = repository.slot_metadata(slot)
	var state_a: Dictionary = engine.export_save_state()
	var date_a: String = engine.get_current_date()
	var budget_a: int = engine.get_investment_budget("PL")
	check(service.save("slot_01", engine, clock, "Campaign A", compatibility).success,
		"save the original campaign in an occupied slot")
	var region_id := "R00"
	check(engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "scale": "SMALL"}).success,
		"prepare a replacement campaign with an active construction")
	for _day in 3:
		engine.step()
	var state_b: Dictionary = engine.export_save_state()
	var date_b: String = engine.get_current_date()
	var budget_b: int = engine.get_investment_budget("PL")
	var investments_b: Array = engine.get_active_investments("PL")
	check(date_b != date_a and budget_b != budget_a and not investments_b.is_empty(),
		"replacement campaign has a changed date, budget and active construction")
	check(service.save("slot_01", engine, clock, "Campaign B", compatibility).success,
		"replace an occupied slot after advancing the campaign")
	var candidates: Dictionary = repository.read_slot_candidates("slot_01", compatibility)
	check(candidates.main.success and candidates.backup.success
		and candidates.main.document.metadata.save_name == "Campaign B"
		and candidates.main.document.metadata.game_date == date_b
		and candidates.main.document.payload.simulation == state_b,
		"main file contains the replacement campaign state")
	check(candidates.backup.document.metadata.save_name == "Campaign A"
		and candidates.backup.document.metadata.game_date == date_a
		and candidates.backup.document.payload.simulation == state_a,
		"backup keeps the campaign that was replaced")
	var temp_path := ProjectSettings.globalize_path(repository.slot_path("slot_01") + ".tmp")
	check(DirAccess.make_dir_absolute(temp_path) == OK, "prepare a controlled temporary-file write failure")
	var failed_save: Dictionary = service.save("slot_01", engine, clock,
		"Campaign C", compatibility)
	check(not failed_save.success and failed_save.error == "FILE_WRITE_FAILED",
		"temporary-file failure is reported as a save error")
	var after_failure: Dictionary = repository.read_slot_candidates("slot_01", compatibility)
	check(after_failure.main.success and after_failure.backup.success
		and after_failure.main.document.metadata.save_name == "Campaign B"
		and after_failure.backup.document.metadata.save_name == "Campaign A",
		"failed replacement leaves both the previous main save and its backup available")
	for slot: String in other_slots:
		var current: Dictionary = repository.slot_metadata(slot)
		check(current.main_metadata == other_metadata[slot].main_metadata
			and current.backup_metadata == other_metadata[slot].backup_metadata,
			"overwriting slot_01 leaves " + slot + " unchanged")
	DirAccess.remove_absolute(temp_path)
	check(service.restore("slot_01", target_engine, target_clock, compatibility).success
		and target_engine.get_current_date() == date_b
		and target_engine.get_investment_budget("PL") == budget_b
		and target_engine.get_active_investments("PL") == investments_b,
		"loading the replacement restores its date, budget and construction progress")
	var absolute_dir := ProjectSettings.globalize_path(test_dir)
	for filename in DirAccess.get_files_at(absolute_dir):
		DirAccess.remove_absolute(absolute_dir.path_join(filename))
	DirAccess.remove_absolute(absolute_dir)


func _test_semantic_rejections() -> void:
	var engine := make_engine()
	var clock := Clock.new()
	clock.configure(engine)
	var compatibility := Service.build_compatibility(engine, engine._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-semantic-test-%d" % Time.get_ticks_usec()
	var repository := Repository.new(test_dir)
	var service := Service.new()
	service.repository = repository
	var base: Dictionary = service.create_document(engine, clock, "Semantic", compatibility).document
	var cases: Array[Dictionary] = []
	var missing_period := base.duplicate(true)
	missing_period.payload.simulation.erase("days_in_period")
	cases.append({"document": missing_period, "name": "required simulation period field"})
	var missing_population := base.duplicate(true)
	missing_population.payload.simulation.regions[0].erase("population")
	cases.append({"document": missing_population, "name": "required population field"})
	var missing_housing := base.duplicate(true)
	missing_housing.payload.simulation.regions[0].erase("housing_capacity_people")
	cases.append({"document": missing_housing, "name": "required housing field"})
	var unknown_known_population := base.duplicate(true)
	unknown_known_population.payload.simulation.regions[0].population = null
	cases.append({"document": unknown_known_population, "name": "known population cannot become unknown"})
	var unknown_known_housing := base.duplicate(true)
	unknown_known_housing.payload.simulation.regions[0].housing_capacity_people = null
	cases.append({"document": unknown_known_housing, "name": "known population requires known housing"})
	var impossible_month := base.duplicate(true)
	impossible_month.payload.simulation.days_in_period = 31
	impossible_month.payload.simulation.month_finances.days = 31
	cases.append({"document": impossible_month, "name": "period length matches current calendar date"})
	var impossible_finance := base.duplicate(true)
	impossible_finance.payload.simulation.month_finances.days = 1
	cases.append({"document": impossible_finance, "name": "finance day count matches elapsed days"})
	var impossible_current_date := base.duplicate(true)
	impossible_current_date.payload.simulation.current_date = "2025-01-02"
	impossible_current_date.metadata.game_date = "2025-01-02"
	cases.append({"document": impossible_current_date, "name": "step index matches current date"})
	var impossible_start_date := base.duplicate(true)
	impossible_start_date.payload.simulation.start_date = "2025-01-02"
	cases.append({"document": impossible_start_date, "name": "current date cannot precede scenario start"})
	var impossible_step := base.duplicate(true)
	impossible_step.payload.simulation.step_index = 1
	impossible_step.metadata.step_index = 1
	cases.append({"document": impossible_step, "name": "step counter matches elapsed calendar days"})
	var population_imbalance := base.duplicate(true)
	population_imbalance.payload.simulation.regions[0].population.total_population = 1
	cases.append({"document": population_imbalance, "name": "known country population balance"})
	for index in cases.size():
		var slot: String = ["slot_01", "slot_02", "slot_03", "quicksave"][index % 4]
		var document: Dictionary = cases[index].document
		check(repository.save_document(slot, document).success,
			"malformed %s document has a valid recomputed checksum" % cases[index].name)
		var candidate: Dictionary = repository.read_slot_candidates(slot, compatibility).main
		check(candidate.success, "%s passes JSON/checksum/structure" % cases[index].name)
		var prepared := service.prepare_load(slot, engine, compatibility)
		check(not prepared.success and prepared.error == "INVALID_SAVE_STATE",
			"semantic validator rejects %s" % cases[index].name)
		var before: Dictionary = engine.export_save_state()
		check(not service.restore(slot, engine, clock, compatibility).success
			and engine.export_save_state() == before,
			"failed load of %s leaves live campaign unchanged" % cases[index].name)
	var monthly := make_engine()
	for _day in 31:
		monthly.step()
	var monthly_clock := Clock.new()
	monthly_clock.configure(monthly)
	var monthly_base: Dictionary = service.create_document(monthly, monthly_clock,
		"Closed month", compatibility).document
	var bad_closed_month := monthly_base.duplicate(true)
	bad_closed_month.payload.simulation.last_month_summary.end_date = "2025-01-30"
	_check_invalid_semantic_doc(repository, service, monthly, compatibility,
		"slot_01", bad_closed_month, "last closed financial month matches calendar")
	var bad_migration_period := monthly_base.duplicate(true)
	bad_migration_period.payload.simulation.last_month_summary.migration.country.month = 2
	_check_invalid_semantic_doc(repository, service, monthly, compatibility,
		"slot_02", bad_migration_period, "migration report matches closed month")
	var broken_finance_continuity := monthly_base.duplicate(true)
	broken_finance_continuity.payload.simulation.last_month_finances.closing_balance_pln += 1
	broken_finance_continuity.payload.simulation.last_month_finances.net_change_pln += 1
	broken_finance_continuity.payload.simulation.last_month_finances.investment_income_pln += 1
	_check_invalid_semantic_doc(repository, service, monthly, compatibility,
		"slot_03", broken_finance_continuity, "financial periods are balance-contiguous")
	var unknown_row: Dictionary = monthly_base.payload.simulation.last_month_summary.migration.regions.R01
	check(unknown_row.housing_capacity_people == null and unknown_row.opening_available_housing_people == null
		and unknown_row.available_housing_people == null and unknown_row.eligible_destination_count == null
		and unknown_row.potential_outflow_people == null and unknown_row.eligible_incoming_source_count == null,
		"unknown population keeps valid null housing and migration diagnostic fields")
	check(repository.save_document("quicksave", monthly_base).success
		and service.prepare_load("quicksave", monthly, compatibility).success,
		"valid nullable migration fields survive save and restore validation")
	var earlier_v2_document: Dictionary = monthly_base.duplicate(true)
	for region_id in earlier_v2_document.payload.simulation.last_month_summary.migration.regions:
		var earlier_v2_row: Dictionary = earlier_v2_document.payload.simulation.last_month_summary.migration.regions[region_id]
		earlier_v2_row.erase("spontaneous_compatible_destination_count")
		earlier_v2_row.erase("spontaneous_sampled_incoming_source_count")
	var earlier_v2_service := Service.new()
	earlier_v2_service.repository = Repository.new(test_dir.path_join("earlier_v2_diagnostics"))
	check(earlier_v2_service.repository.save_document("slot_01", earlier_v2_document).success
		and earlier_v2_service.prepare_load("slot_01", monthly, compatibility).success,
		"older v2 migration reports without optional sample diagnostics remain loadable")
	var migration_cases: Array[Dictionary] = []
	var bad_country_id := monthly_base.duplicate(true)
	bad_country_id.payload.simulation.last_month_summary.migration.country.country_id = "X"
	migration_cases.append({"document": bad_country_id, "name": "migration country ID mismatch"})
	var bad_region_id := monthly_base.duplicate(true)
	bad_region_id.payload.simulation.last_month_summary.migration.regions.R00.region_id = "R01"
	migration_cases.append({"document": bad_region_id, "name": "migration region ID mismatch"})
	var bad_housing_type := monthly_base.duplicate(true)
	bad_housing_type.payload.simulation.last_month_summary.migration.regions.R00.housing_capacity_people = "0"
	migration_cases.append({"document": bad_housing_type, "name": "migration housing capacity type"})
	var bad_available_housing := monthly_base.duplicate(true)
	bad_available_housing.payload.simulation.last_month_summary.migration.regions.R00.available_housing_people = 1
	migration_cases.append({"document": bad_available_housing, "name": "migration available housing mismatch"})
	var bad_attractiveness := monthly_base.duplicate(true)
	bad_attractiveness.payload.simulation.last_month_summary.migration.regions.R00.attractiveness_score = 101
	migration_cases.append({"document": bad_attractiveness, "name": "migration attractiveness range"})
	var bad_opening_housing := monthly_base.duplicate(true)
	bad_opening_housing.payload.simulation.last_month_summary.migration.regions.R00.opening_available_housing_people = "0"
	migration_cases.append({"document": bad_opening_housing, "name": "opening migration housing type"})
	var bad_diagnostic_count := monthly_base.duplicate(true)
	bad_diagnostic_count.payload.simulation.last_month_summary.migration.regions.R00.eligible_destination_count = -1
	migration_cases.append({"document": bad_diagnostic_count, "name": "negative migration destination count"})
	var bad_component_total := monthly_base.duplicate(true)
	bad_component_total.payload.simulation.last_month_summary.migration.regions.R00.economic_incoming_people += 1
	migration_cases.append({"document": bad_component_total, "name": "migration component total mismatch"})
	var bad_flow_components := monthly_base.duplicate(true)
	if not bad_flow_components.payload.simulation.last_month_summary.migration.flows.is_empty():
		bad_flow_components.payload.simulation.last_month_summary.migration.flows[0].spontaneous_people += 1
		migration_cases.append({"document": bad_flow_components, "name": "migration flow component mismatch"})
	var bad_spontaneous_range := monthly_base.duplicate(true)
	bad_spontaneous_range.payload.simulation.migration_config.spontaneous_min_bps = 3
	migration_cases.append({"document": bad_spontaneous_range, "name": "invalid saved spontaneous rate range"})
	var bad_sample_count := monthly_base.duplicate(true)
	var bad_sample_region: Dictionary = bad_sample_count.payload.simulation.last_month_summary.migration.regions.R00
	bad_sample_region["spontaneous_sampled_incoming_source_count"] = \
		bad_sample_region.spontaneous_potential_incoming_source_count + 1
	migration_cases.append({"document": bad_sample_count,
		"name": "sampled incoming sources exceed spontaneous source candidates"})
	for index in migration_cases.size():
		var case_dir := test_dir.path_join("migration_case_%d" % index)
		var case_service := Service.new()
		case_service.repository = Repository.new(case_dir)
		check(case_service.repository.save_document("slot_01", monthly_base).success,
			"%s valid recovery source saved" % migration_cases[index].name)
		check(case_service.repository.save_document("slot_01", migration_cases[index].document).success,
			"%s malformed document stored with recomputed checksum" % migration_cases[index].name)
		var checksum_candidate: Dictionary = case_service.repository.read_slot_candidates(
			"slot_01", compatibility).main
		check(checksum_candidate.success,
			"%s passes checksum and document-structure validation" % migration_cases[index].name)
		var before_engine: Dictionary = monthly.export_save_state()
		var before_clock: Dictionary = monthly_clock.export_save_state()
		var prepared := case_service.prepare_load("slot_01", monthly, compatibility)
		check(prepared.success and prepared.get("recovery_required", false),
			"%s rejects primary and offers the valid backup" % migration_cases[index].name)
		var denied := case_service.restore("slot_01", monthly, monthly_clock, compatibility)
		check(not denied.get("success", false) and denied.get("error") == "BACKUP_CONFIRMATION_REQUIRED"
			and monthly.export_save_state() == before_engine
			and monthly_clock.export_save_state() == before_clock,
			"%s rejection is explicit and leaves world and clock unchanged" % migration_cases[index].name)
		var recovered := case_service.restore("slot_01", monthly, monthly_clock, compatibility, true)
		check(recovered.get("success", false) and monthly.export_save_state() == before_engine
			and monthly_clock.export_save_state() == before_clock,
			"%s can restore its valid backup without partial state" % migration_cases[index].name)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _check_invalid_semantic_doc(repository: Repository, service: Service, engine: SimulationEngine,
		compatibility: Dictionary, slot: String, document: Dictionary, label: String) -> void:
	check(repository.save_document(slot, document).success,
		"%s fixture has a correct recomputed checksum" % label)
	var candidate: Dictionary = repository.read_slot_candidates(slot, compatibility).main
	check(candidate.success, "%s fixture passes structural validation" % label)
	check(not service.prepare_load(slot, engine, compatibility).success,
		"%s is rejected semantically" % label)


func _test_mistyped_save_rejections() -> void:
	var engine := make_engine()
	var clock := Clock.new()
	check(clock.configure(engine) == OK, "type-rejection clock configured")
	var compatibility := Service.build_compatibility(engine, engine._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var service := Service.new()
	var test_dir := "res://.godot/save-type-test-%d" % Time.get_ticks_usec()
	var base: Dictionary = service.create_document(engine, clock, "Type checks", compatibility).document
	var cases: Array[Dictionary] = []
	var bad_date := base.duplicate(true)
	bad_date.payload.simulation.current_date = 1
	cases.append({"document": bad_date, "name": "numeric current_date"})
	var bad_format := base.duplicate(true)
	bad_format.metadata.format_version = "one"
	cases.append({"document": bad_format, "name": "string metadata.format_version"})
	var bad_scenario := base.duplicate(true)
	bad_scenario.payload.simulation.scenario_id = true
	cases.append({"document": bad_scenario, "name": "boolean scenario_id"})
	var bad_step := base.duplicate(true)
	bad_step.payload.simulation.step_index = true
	cases.append({"document": bad_step, "name": "boolean step_index"})
	var bad_metadata_step := base.duplicate(true)
	bad_metadata_step.metadata.step_index = true
	cases.append({"document": bad_metadata_step, "name": "boolean metadata.step_index"})
	var bad_metadata_scenario := base.duplicate(true)
	bad_metadata_scenario.metadata.scenario_id = true
	cases.append({"document": bad_metadata_scenario, "name": "boolean metadata.scenario_id"})
	for index in cases.size():
		var repository := Repository.new(test_dir.path_join("case_%d" % index))
		service.repository = repository
		var document: Dictionary = cases[index].document
		check(_write_checksummed_document(repository, "slot_01", document),
			"%s fixture written with recomputed checksum" % cases[index].name)
		var path := ProjectSettings.globalize_path(repository.slot_path("slot_01"))
		var decoded := Codec.decode(FileAccess.get_file_as_string(path))
		check(decoded.success, "%s fixture checksum verifies" % cases[index].name)
		var before: Dictionary = engine.export_save_state()
		var rejected := service.restore("slot_01", engine, clock, compatibility)
		check(not rejected.get("success", false) and rejected.get("error") != "OK"
			and engine.export_save_state() == before,
			"%s is rejected without false success or world mutation" % cases[index].name)
	var monthly := make_engine()
	for _day in 31:
		monthly.step()
	var monthly_clock := Clock.new()
	check(monthly_clock.configure(monthly) == OK, "monthly type-rejection clock configured")
	var monthly_compatibility := Service.build_compatibility(monthly, monthly._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	service.repository = Repository.new(test_dir.path_join("bad_month_summary"))
	var monthly_doc: Dictionary = service.create_document(monthly, monthly_clock,
		"Bad summary type", monthly_compatibility).document
	monthly_doc.payload.simulation.last_month_summary.year = "wrong"
	check(_write_checksummed_document(service.repository, "slot_01", monthly_doc),
		"mistyped last month summary uses recomputed checksum")
	var monthly_path := ProjectSettings.globalize_path(service.repository.slot_path("slot_01"))
	check(Codec.decode(FileAccess.get_file_as_string(monthly_path)).success,
		"mistyped summary checksum verifies")
	var monthly_before: Dictionary = monthly.export_save_state()
	var monthly_rejected := service.restore("slot_01", monthly, monthly_clock, monthly_compatibility)
	check(not monthly_rejected.get("success", false)
		and monthly.export_save_state() == monthly_before,
		"string summary year is rejected without mutating the world")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _write_checksummed_document(repository: Repository, slot: String,
		document: Dictionary) -> bool:
	var encoded: Dictionary = Codec.encode(document)
	if not encoded.success:
		return false
	var directory := ProjectSettings.globalize_path(repository.directory)
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return false
	var file := FileAccess.open(ProjectSettings.globalize_path(repository.slot_path(slot)), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(encoded.text)
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	return write_error == OK


func _test_version_two_clock_migration() -> void:
	var source := make_engine()
	var source_clock := Clock.new()
	check(source_clock.configure(source) == OK, "v2 clock migration source configures")
	for _day in 4:
		source.step()
	source_clock.set_speed(3)
	source_clock.set_paused(false)
	source_clock.advance(0.25 / float(source_clock.get_days_per_second()))
	var compatibility := Service.build_compatibility(source, source._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
			"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-v2-clock-test-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	var created: Dictionary = service.create_document(source, source_clock, "V2 clock",
		compatibility)
	check(created.success, "v2 clock migration fixture captures a valid campaign")
	var legacy_speeds := [[2, 4, 4], [2, 5, 4], [3, 1, 3], [3, 2, 4], [3, 3, 4]]
	for index in legacy_speeds.size():
		var pair: Array = legacy_speeds[index]
		var document: Dictionary = created.document.duplicate(true)
		document.payload.clock.config_version = pair[0]
		document.payload.clock.speed = pair[1]
		document.payload.clock.accumulated_usec = 250000
		document.payload.clock.fractional_usec = 0.5
		document.payload.clock.paused = false
		var slot := "slot_0%d" % ((index % 3) + 1)
		check(_write_checksummed_document(service.repository, slot, document),
			"v%d old speed %d save has a recomputed checksum" % [pair[0], pair[1]])
		var target := make_engine()
		var target_clock := Clock.new()
		check(target_clock.configure(target) == OK, "v2 migration target clock configures")
		var restored: Dictionary = service.restore(slot, target, target_clock, compatibility)
		check(restored.success and target.get_current_date() == "2025-01-05"
			and target.get_step_index() == 4,
			"v%d speed %d loads without changing the campaign date" % [pair[0], pair[1]])
		check(target_clock.get_speed() == pair[2] and target_clock.is_paused()
			and target_clock.get_accumulated_usec() == 250000
			and is_equal_approx(target_clock.get_fractional_usec(), 0.5)
			and target_clock.export_save_state().day_usec == Clock.DAY_USEC,
			"v%d speed %d maps to level %d and preserves day progress in a safe paused load" % [pair[0], pair[1], pair[2]])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_domain_backup_recovery() -> void:
	var engine := make_engine()
	var clock := Clock.new()
	clock.configure(engine)
	var compatibility := Service.build_compatibility(engine, engine._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-domain-backup-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	check(service.save("slot_01", engine, clock, "Valid", compatibility).success,
		"first domain-valid slot save")
	engine.step()
	check(service.save("slot_01", engine, clock, "Valid newer", compatibility).success,
		"second domain-valid slot save creates backup")
	var known_good_main_meta: Dictionary = service.repository.slot_metadata("slot_01").main_metadata
	var invalid_main: Dictionary = service.create_document(engine, clock, "Semantically bad",
		compatibility).document
	invalid_main.payload.simulation.current_date = 1
	var main_path := ProjectSettings.globalize_path(service.repository.slot_path("slot_01"))
	check(DirAccess.copy_absolute(main_path, main_path + ".bak") == OK,
		"retain current valid main as the recovery backup")
	check(_write_checksummed_document(service.repository, "slot_01", invalid_main),
		"type-invalid main has a valid recomputed checksum")
	var prepared := service.prepare_load("slot_01", engine, compatibility)
	check(prepared.success and prepared.get("recovery_required", false)
		and prepared.document.metadata.step_index == known_good_main_meta.step_index,
		"semantic failure selects the valid backup and its metadata")
	var before := engine.export_save_state()
	var denied := service.restore("slot_01", engine, clock, compatibility)
	check(not denied.success and denied.error == "BACKUP_CONFIRMATION_REQUIRED"
		and engine.export_save_state() == before,
		"backup recovery requires explicit confirmation and cancellation preserves game")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(
		service.repository.slot_path("slot_01")))
	var missing_main := service.prepare_load("slot_01", engine, compatibility)
	check(missing_main.success and missing_main.get("recovery_required", false)
		and missing_main.get("main_state") == "missing",
		"missing main file still permits explicitly confirmed valid backup recovery")
	var recovered := service.restore("slot_01", engine, clock, compatibility, true)
	check(recovered.success and recovered.get("recovered_from_backup", false)
		and engine.get_step_index() == known_good_main_meta.step_index,
		"explicit backup recovery restores the selected historical campaign")
	var after_recovery_save: Dictionary = service.save("slot_01", engine, clock,
		"After recovery", compatibility)
	check(after_recovery_save.success,
		"save after domain recovery succeeds: %s (simulation=%s, clock=%s)" % [
			after_recovery_save, engine.validate_save_state(engine.export_save_state()),
			Clock.is_valid_save_state(clock.export_save_state())])
	var after_save_meta: Dictionary = service.repository.slot_metadata("slot_01").backup_metadata
	check(after_save_meta.step_index == known_good_main_meta.step_index,
		"structurally valid but domain-invalid main never replaces valid backup")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_incompatible_previous_write_preserves_backup() -> void:
	var engine := make_engine()
	var clock := Clock.new()
	clock.configure(engine)
	var compatibility := Service.build_compatibility(engine, engine._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-incompatible-backup-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	check(service.save("slot_01", engine, clock, "Compatible backup", compatibility).success,
		"compatible save is written before the backup regression")
	engine.step()
	check(service.save("slot_01", engine, clock, "Compatible current", compatibility).success,
		"second compatible save creates a known-good backup")

	var incompatible_previous: Dictionary = service.create_document(engine, clock,
		"Incompatible previous", compatibility).document
	incompatible_previous.compatibility.dataset_id = "different-dataset"
	check(Validator.validate_document(incompatible_previous).success,
		"incompatible previous save remains structurally valid")
	check(not Validator.validate_document(incompatible_previous, compatibility).success,
		"incompatible previous save fails current campaign compatibility")
	check(_write_checksummed_document(service.repository, "slot_01", incompatible_previous),
		"incompatible previous save replaces the main file with a valid checksum")
	var before_overwrite: Dictionary = service.repository.read_slot_candidates(
		"slot_01", compatibility)
	check(not before_overwrite.main.success and before_overwrite.backup.success
		and before_overwrite.backup.metadata.save_name == "Compatible backup",
		"current campaign sees the incompatible main and the intact compatible backup")

	var saved := service.save("slot_01", engine, clock, "Current campaign", compatibility)
	var after_overwrite: Dictionary = service.repository.read_slot_candidates(
		"slot_01", compatibility)
	check(saved.success and after_overwrite.main.success and after_overwrite.backup.success
		and after_overwrite.backup.metadata.save_name == "Compatible backup",
		"overwriting an incompatible main preserves the previous compatible backup")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_save_catalog_and_autosave_rotation() -> void:
	var engine := make_engine()
	var clock := Clock.new()
	check(clock.configure(engine) == OK, "catalog test clock configures")
	var compatibility := Service.build_compatibility(engine, engine._catalog,
		{"dataset_id": "fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "fixture-pop-v1")
	var test_dir := "res://.godot/save-catalog-test-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	var repository = service.repository
	var duplicate_name := "Polska — test #86"
	var duplicate_ids: Array[String] = []
	for _index in 4:
		var result: Dictionary = service.save_named("", engine, clock, duplicate_name,
			compatibility)
		check(result.get("success", false), "fourth and duplicate-named manual save is accepted")
		duplicate_ids.append(str(result.get("save_id", "")))
	var manual_records: Array[Dictionary] = repository.list_saves("manual")
	var matches: Array[Dictionary] = manual_records.filter(
		func(record: Dictionary) -> bool:
			return record.get("save_name", "") == duplicate_name)
	check(matches.size() == 4 and duplicate_ids.size() == 4
		and duplicate_ids[0] != duplicate_ids[1],
		"duplicate Polish names have distinct IDs and all four manual campaigns are listed")
	var first_scan := repository.list_saves()
	var second_scan := repository.list_saves()
	check(first_scan.size() == second_scan.size()
		and first_scan.map(func(record: Dictionary) -> String: return record.save_id).size() == first_scan.size(),
		"rescanning the save directory does not duplicate catalog records")
	var generated_modified_utc_usec: Array[String] = []
	for index in 2:
		var save_id := "equal-a" if index == 0 else "equal-b"
		var equal_time: Dictionary = service.create_document(engine, clock, "Equal timestamp",
			compatibility, {}, {}, save_id, "manual")
		generated_modified_utc_usec.append(str(equal_time.document.metadata.modified_utc_usec))
		equal_time.document.metadata.modified_utc = "2025-01-01T00:00:00Z"
		equal_time.document.metadata.modified_utc_usec = str(index + 1).pad_zeros(20)
		check(repository.save_manual_document(save_id, equal_time.document).success,
			"equal timestamp fixture is written for " + save_id)
	check(generated_modified_utc_usec.size() == 2
		and generated_modified_utc_usec[0].length() == 20
		and generated_modified_utc_usec[1] > generated_modified_utc_usec[0],
		"new saves receive strictly increasing, fixed-width UTC microsecond timestamps")
	var legacy_equal_time: Dictionary = service.create_document(engine, clock, "Equal timestamp",
		compatibility, {}, {}, "equal-legacy", "manual")
	legacy_equal_time.document.metadata.modified_utc = "2025-01-01T00:00:00Z"
	legacy_equal_time.document.metadata.erase("modified_utc_usec")
	check(Validator.validate_document(legacy_equal_time.document).success
		and repository.save_manual_document("equal-legacy", legacy_equal_time.document).success,
		"legacy v1 save without the precise ordering field remains valid")
	var equal_records: Array[Dictionary] = repository.list_saves("manual").filter(
		func(record: Dictionary) -> bool:
			return record.get("save_name", "") == "Equal timestamp")
	check(equal_records.size() == 3 and equal_records[0].save_id == "equal-b"
		and equal_records[1].save_id == "equal-a" and equal_records[2].save_id == "equal-legacy",
		"same-second saves use precise modification order and retain stable ordering for legacy v1 saves")

	var thumbnail := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	thumbnail.fill(Color("#385b8a"))
	check(repository.save_thumbnail(duplicate_ids[0], thumbnail)
		and repository.load_thumbnail(duplicate_ids[0]).get_size() == Vector2i(320, 180),
		"campaign thumbnail is stored at the catalog size")

	var legacy_dir := test_dir.path_join("legacy-identity")
	var legacy_repository := Repository.new(legacy_dir)
	var legacy_document: Dictionary = service.create_document(engine, clock,
		"Copied legacy save", compatibility, {}, {}, "old-duplicate-id", "manual").document
	check(legacy_repository.save_document("slot_01", legacy_document).success
		and legacy_repository.save_document("slot_02", legacy_document).success
		and legacy_repository.save_document("quicksave", legacy_document).success,
		"legacy slots and quicksave can contain the same embedded save ID")
	var duplicate_legacy_records: Array[Dictionary] = legacy_repository.list_saves()
	var legacy_ids: Array[String] = []
	for record in duplicate_legacy_records:
		legacy_ids.append(str(record.save_id))
	check(duplicate_legacy_records.size() == 3
		and legacy_ids.has("legacy-slot_01") and legacy_ids.has("legacy-slot_02")
		and legacy_ids.has("legacy-quicksave"),
		"identical embedded IDs in old slots and quicksave produce unique catalog IDs")
	check(legacy_repository.save_thumbnail("old-duplicate-id", thumbnail)
		and legacy_repository.save_thumbnail("slot_02", thumbnail)
		and legacy_repository.save_thumbnail("quicksave", thumbnail),
		"legacy thumbnail fixture uses prior embedded, slot, and quicksave IDs")
	var legacy_embedded_thumbnail: Image = legacy_repository.load_thumbnail("legacy-slot_01")
	var legacy_slot_thumbnail: Image = legacy_repository.load_thumbnail("legacy-slot_02")
	var legacy_quick_thumbnail: Image = legacy_repository.load_thumbnail("legacy-quicksave")
	check(legacy_embedded_thumbnail != null and not legacy_embedded_thumbnail.is_empty()
		and legacy_slot_thumbnail != null and not legacy_slot_thumbnail.is_empty()
		and legacy_quick_thumbnail != null and not legacy_quick_thumbnail.is_empty(),
		"legacy catalog thumbnail IDs resolve prior embedded, slot, and quicksave IDs")
	check(legacy_repository.delete_save("legacy-slot_01").success
		and legacy_repository.find_save("legacy-slot_01").is_empty()
		and legacy_repository.find_save("legacy-slot_02").get("available", false)
		and legacy_repository.find_save("legacy-quicksave").get("available", false),
		"deleting one same-ID legacy save leaves the other slot and quicksave intact")
	var legacy_service := Service.new()
	legacy_service.repository = legacy_repository
	var saved_legacy_slot := legacy_service.save("slot_02", engine, clock,
		"Canonical legacy slot", compatibility, {}, false, thumbnail)
	var saved_legacy_quick := legacy_service.save("quicksave", engine, clock,
		"Canonical quicksave", compatibility, {}, false, thumbnail)
	var canonical_slot_document: Dictionary = legacy_repository.load_document("slot_02").document
	var canonical_quick_document: Dictionary = legacy_repository.load_document("quicksave").document
	var canonical_slot_thumbnail: Image = legacy_repository.load_thumbnail("legacy-slot_02")
	var canonical_quick_thumbnail: Image = legacy_repository.load_thumbnail("legacy-quicksave")
	check(saved_legacy_slot.get("success", false) and saved_legacy_quick.get("success", false)
		and saved_legacy_slot.get("save_id", "") == "legacy-slot_02"
		and saved_legacy_quick.get("save_id", "") == "legacy-quicksave"
		and canonical_slot_document.metadata.save_id == "legacy-slot_02"
		and canonical_slot_document.metadata.thumbnail_path == "thumbnails/legacy-slot_02.png"
		and canonical_quick_document.metadata.save_id == "legacy-quicksave"
		and canonical_quick_document.metadata.thumbnail_path == "thumbnails/legacy-quicksave.png"
		and FileAccess.file_exists(legacy_repository.thumbnail_path("legacy-slot_02"))
		and FileAccess.file_exists(legacy_repository.thumbnail_path("legacy-quicksave"))
		and canonical_slot_thumbnail != null and not canonical_slot_thumbnail.is_empty()
		and canonical_quick_thumbnail != null and not canonical_quick_thumbnail.is_empty(),
		"new legacy slot and quicksave writes use their stable catalog ID for metadata and thumbnails")

	check(service.save("slot_01", engine, clock, "Legacy A", compatibility).success
		and service.save("slot_01", engine, clock, "Legacy B", compatibility).success,
		"legacy slot overwrite keeps a readable backup")
	check(service.save("quicksave", engine, clock, "Quick", compatibility).success,
		"quicksave remains an independent catalog kind")
	var legacy_records: Array[Dictionary] = repository.list_saves()
	var legacy_matches := legacy_records.filter(
		func(record: Dictionary) -> bool:
			return record.get("legacy_slot", "") == "slot_01")
	var quick_matches := legacy_records.filter(
		func(record: Dictionary) -> bool:
			return record.get("kind", "") == "quick")
	check(legacy_matches.size() == 1 and legacy_matches[0].get("backup_available", false)
		and quick_matches.size() == 1,
		"legacy slots and quicksave are scanned once with backup metadata")
	var manual_checksum: String = repository.load_document("slot_01").document.checksum.value
	var quick_checksum: String = repository.load_document("quicksave").document.checksum.value

	var corrupt_directory := ProjectSettings.globalize_path(test_dir).path_join("manual")
	DirAccess.make_dir_recursive_absolute(corrupt_directory)
	var corrupt_path := corrupt_directory.path_join("corrupt-entry.napsave")
	var corrupt_file := FileAccess.open(corrupt_path, FileAccess.WRITE)
	if corrupt_file != null:
		corrupt_file.store_string("{broken save")
		corrupt_file.close()
	var with_corrupt := repository.list_saves("manual")
	var corrupt_matches := with_corrupt.filter(
		func(record: Dictionary) -> bool:
			return record.get("save_id", "") == "corrupt-entry")
	check(corrupt_matches.size() == 1 and corrupt_matches[0].get("corrupt", false)
		and with_corrupt.size() == 9,
		"a corrupt catalog row is visible and does not hide other campaigns")

	var cache_repository := Repository.new(test_dir.path_join("record-cache"))
	var cache_service := Service.new()
	cache_service.repository = cache_repository
	check(cache_service.save_named("cache-entry", engine, clock, "Cached record",
		compatibility).success and cache_repository.list_saves("manual").size() == 1,
		"catalog record cache starts from a verified manual save")
	var cache_path: String = cache_repository.manual_path("cache-entry")
	var original_text: String = FileAccess.get_file_as_string(cache_path)
	var packed: Variant = JSON.parse_string(original_text)
	var tampered_same_size := false
	var tampering_written := false
	if packed is Dictionary and packed.get("checksum") is Dictionary:
		var digest: String = str(packed.checksum.value)
		packed.checksum.value = ("0" if digest.substr(0, 1) != "0" else "1") + digest.substr(1)
		var tampered_text: String = JSON.stringify(packed, "", true, true)
		tampered_same_size = tampered_text.to_utf8_buffer().size() == original_text.to_utf8_buffer().size()
		var tampered_file := FileAccess.open(cache_path, FileAccess.WRITE) if tampered_same_size else null
		if tampered_file != null:
			tampered_file.store_string(tampered_text)
			tampered_file.flush()
			tampering_written = tampered_file.get_error() == OK
			tampered_file.close()
	var tampered_records: Array[Dictionary] = cache_repository.list_saves("manual")
	check(tampered_same_size and tampering_written and tampered_records.size() == 1
		and not tampered_records[0].get("available", true)
		and tampered_records[0].get("corrupt", false),
		"catalog cache detects and revalidates same-size save tampering")

	var autosave_ids: Array[String] = []
	for index in Service.AUTOSAVE_LIMIT:
		var auto_id := "auto-%02d" % (Service.AUTOSAVE_LIMIT - index)
		var created: Dictionary = service.create_document(engine, clock, "Autosave %d" % (index + 1),
			compatibility, {}, {}, auto_id, "autosave")
		created.document.metadata.modified_utc = "2025-01-01T00:00:00Z"
		created.document.metadata.modified_utc_usec = str(index + 1).pad_zeros(20)
		check(repository.save_autosave_document(created.document).success,
			"autosave %d is stored in the rotating catalog" % (index + 1))
		autosave_ids.append(auto_id)
	check(repository.save_thumbnail(autosave_ids[0], thumbnail),
		"oldest autosave thumbnail is present before rotation")
	var blocked := service.create_document(engine, clock, "Autosave failure", compatibility,
		{}, {}, "auto-failed", "autosave")
	var blocked_temp := ProjectSettings.globalize_path(repository.autosave_path("auto-failed") + ".tmp")
	check(DirAccess.make_dir_absolute(blocked_temp) == OK,
		"autosave failure fixture blocks its temporary file")
	var failed_rotation := repository.save_autosave_document(blocked.document)
	var after_failed_rotation: Array[Dictionary] = repository.list_saves("autosave")
	check(not failed_rotation.success and after_failed_rotation.size() == Service.AUTOSAVE_LIMIT
		and after_failed_rotation.any(func(record: Dictionary) -> bool: return record.save_id == autosave_ids[0]),
		"failed eleventh autosave write preserves all ten previous autosaves")
	DirAccess.remove_absolute(blocked_temp)
	var newest := service.create_document(engine, clock, "Autosave 11", compatibility,
		{}, {}, "auto-new", "autosave")
	newest.document.metadata.modified_utc = "2025-01-01T00:00:00Z"
	newest.document.metadata.modified_utc_usec = str(Service.AUTOSAVE_LIMIT + 1).pad_zeros(20)
	check(repository.save_autosave_document(newest.document).success,
		"eleventh successful autosave writes before pruning")
	var rotated: Array[Dictionary] = repository.list_saves("autosave")
	var all_intermediate_autosaves_present := true
	for index in range(1, autosave_ids.size()):
		all_intermediate_autosaves_present = all_intermediate_autosaves_present \
			and rotated.any(func(record: Dictionary) -> bool: return record.save_id == autosave_ids[index])
	check(rotated.size() == Service.AUTOSAVE_LIMIT
		and rotated.all(func(record: Dictionary) -> bool: return record.save_id != autosave_ids[0])
		and rotated.any(func(record: Dictionary) -> bool: return record.save_id == "auto-new")
		and rotated[0].save_id == "auto-new"
		and rotated[rotated.size() - 1].save_id == autosave_ids[1]
		and all_intermediate_autosaves_present
		and not FileAccess.file_exists(repository.thumbnail_path(autosave_ids[0])),
		"eleventh successful autosave leaves the ten newest entries and removes only the oldest")
	check(repository.list_saves("manual").size() == 9
		and repository.list_saves("quick").size() == 1
		and Service.AUTOSAVE_LIMIT == 10 and Repository.AUTOSAVE_LIMIT == 10,
		"autosave rotation leaves manual saves and quicksave unchanged")
	check(repository.load_document("slot_01").document.checksum.value == manual_checksum
		and repository.load_document("quicksave").document.checksum.value == quick_checksum,
		"autosave rotation preserves the exact manual and quicksave documents")
	check(service.save_named(duplicate_ids[0], engine, clock, "Replaced duplicate",
		compatibility).success, "named campaign overwrite stores a backup")
	var named_path := ProjectSettings.globalize_path(repository.manual_path(duplicate_ids[0]))
	check(DirAccess.remove_absolute(named_path) == OK,
		"named save fixture removes only its main file to exercise backup-only discovery")
	var backup_only := repository.find_save(duplicate_ids[0])
	var named_recovery := service.prepare_load_save(duplicate_ids[0], engine, compatibility)
	var recovery_engine := make_engine()
	var recovery_clock := Clock.new()
	check(recovery_clock.configure(recovery_engine) == OK, "named backup recovery clock configures")
	var recovered_named := service.restore_save(duplicate_ids[0], recovery_engine,
		recovery_clock, compatibility, true)
	check(backup_only.get("recovery_available", false)
		and named_recovery.get("recovery_required", false)
		and recovered_named.get("recovered_from_backup", false)
		and recovered_named.get("metadata", {}).get("save_name", "") == duplicate_name,
		"catalog discovers and restores a named save when only its valid .bak remains")

	check(repository.delete_save(duplicate_ids[0]).success
		and repository.find_save(duplicate_ids[0]).is_empty()
		and not FileAccess.file_exists(repository.manual_path(duplicate_ids[0]))
		and not FileAccess.file_exists(repository.manual_path(duplicate_ids[0]) + ".bak")
		and not FileAccess.file_exists(repository.thumbnail_path(duplicate_ids[0])),
		"deleting a named save removes its file family and thumbnail")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
