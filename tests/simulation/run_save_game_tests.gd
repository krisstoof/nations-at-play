extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Codec = preload("res://scripts/save/save_game_codec.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const Service = preload("res://scripts/save/save_game_service.gd")
const Validator = preload("res://scripts/save/save_game_validator.gd")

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


func _initialize() -> void:
	_test_codec()
	_test_round_trip_and_atomic_rejection()
	_test_backup_recovery()
	_test_month_boundary_investment()
	_test_deterministic_continuation()
	print("Save/load tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _test_codec() -> void:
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
	var damaged: String = encoded.text.replace("9007199254740993", "9007199254740992")
	check(Codec.decode(damaged).error == "CHECKSUM_MISMATCH", "modified payload checksum rejected")
	var unsupported := document.duplicate(true)
	unsupported.format_version = 2
	var future_text: String = Codec.encode(unsupported).text
	var future_decoded: Dictionary = Codec.decode(future_text)
	check(future_decoded.success and Validator.validate_document(future_decoded.document).error == "UNSUPPORTED_VERSION",
		"unsupported version has explicit error")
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
	clock.set_speed(4)
	clock.set_paused(false)
	clock.advance(0.25)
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
	var second := make_engine()
	var second_clock := Clock.new()
	check(second_clock.configure(second) == OK, "restore clock configured")
	var load_result: Dictionary = service.restore("slot_01", second, second_clock, compatibility)
	check(load_result.success, "restore save into new engine")
	check(second.get_current_date() == engine.get_current_date() and second.get_step_index() == engine.get_step_index(),
		"date and step restored")
	check(second.get_investment_budget("PL") == engine.get_investment_budget("PL"), "budget restored exactly")
	check(second.get_reader().get_region_population("R00") == 0, "known population zero remains distinct")
	check(second.get_active_investment("R00").completed_days == 13, "investment progress restored")
	check(second.get_active_investment("R01").completed_days == 13, "parallel investment progress restored")
	check(second.get_reader().get_region_state("R00").active_order_ids == ["investment-00000001"], "order linkage restored")
	check(second_clock.is_paused() and second_clock.get_speed() == 4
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


func _test_deterministic_continuation() -> void:
	var control := make_engine()
	var resumed := make_engine()
	var control_clock := Clock.new()
	var saved_clock := Clock.new()
	check(control_clock.configure(control) == OK and saved_clock.configure(resumed) == OK,
		"determinism clocks configured")
	for engine in [control, resumed]:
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
	for days in [1, 30, 365, 3650]:
		for _day in days:
			control.step()
			reloaded.step()
		check(control.export_save_state() == reloaded.export_save_state(),
			"deterministic continuation after %d additional days" % days)
	check(control_clock.is_paused() and reloaded_clock.is_paused(), "determinism sessions remain paused")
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
	var file := FileAccess.open(main_path, FileAccess.WRITE)
	file.store_string("{truncated")
	file.close()
	var restored: Dictionary = repository.load_document("slot_01")
	check(restored.success and restored.get("backup_available", false)
		and restored.document.metadata.game_date == "2025-01-01", "valid backup available after main corruption")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
