extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Service = preload("res://scripts/save/save_game_service.gd")
const Codec = preload("res://scripts/save/save_game_codec.gd")
const Validator = preload("res://scripts/save/save_game_validator.gd")
const RUNS := 3


func _initialize() -> void:
	for count in [16, 380, 1000]:
		for run_index in RUNS:
			_run_benchmark(count, run_index)
	quit()


func _run_benchmark(count: int, run_index: int) -> void:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	var overrides := {}
	for i in count:
		var id := "R%04d" % i
		var index := 25 + i % 3
		overrides[id] = index
		catalog.add_region(Region.new(id, id, "PL", "PL", 1, id,
			Geometry.new("synthetic", id, "EPSG:2180", "2025-01-01")))
		catalog.add_population_snapshot(PopulationSnapshot.new(id, 1_000_000 + i,
			"synthetic", "2024-12-31", true))
	var config := {"scenario_id": "save-benchmark", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1, "infrastructure_index": 25,
		"infrastructure_overrides": overrides, "expected_region_count": count}
	var engine := SimulationEngine.new()
	assert(engine.initialize(catalog, config) == OK)
	assert(engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R0000", "scale": "SMALL"}).success)
	var month_start := Time.get_ticks_usec()
	for _day in 31:
		assert(engine.step().success)
	var month_usec := Time.get_ticks_usec() - month_start
	assert(engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R0001", "scale": "SMALL"}).success)
	var clock := Clock.new()
	assert(clock.configure(engine) == OK)
	clock.set_speed(2)
	clock.set_paused(false)
	clock.advance(1.0 / float(clock.get_days_per_second()))
	clock.set_paused(true)
	var compatibility := Service.build_compatibility(engine, catalog,
		{"dataset_id": "synthetic", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "synthetic-pop-v1")
	var service := Service.new()
	var started := Time.get_ticks_usec()
	var created: Dictionary = service.create_document(engine, clock, "Benchmark %d" % count,
		compatibility)
	var snapshot_usec := Time.get_ticks_usec() - started
	assert(created.success)
	started = Time.get_ticks_usec()
	var encoded: Dictionary = Codec.encode(created.document)
	var serialize_usec := Time.get_ticks_usec() - started
	assert(encoded.success)
	started = Time.get_ticks_usec()
	var checksum := Codec._sha256(encoded.text)
	var checksum_usec := Time.get_ticks_usec() - started
	assert(not checksum.is_empty())
	var temp_dir := "res://.godot/save-benchmark"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(temp_dir))
	var path := temp_dir.path_join("benchmark-%d.napsave" % count)
	started = Time.get_ticks_usec()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(encoded.text)
	file.flush()
	file.close()
	var write_usec := Time.get_ticks_usec() - started
	var file_size := FileAccess.get_file_as_bytes(path).size()
	started = Time.get_ticks_usec()
	var read_text: String = FileAccess.get_file_as_string(path)
	var read_usec := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	var decoded: Dictionary = Codec.decode(read_text)
	if not decoded.success:
		printerr("Decode error for %d regions: %s" % [count, decoded.error])
	assert(decoded.success)
	var decode_usec := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	var valid: Dictionary = Validator.validate_document(decoded.document, compatibility)
	assert(valid.success)
	var validate_usec := Time.get_ticks_usec() - started
	var restored := _make_empty_engine(catalog, config)
	started = Time.get_ticks_usec()
	assert(restored.restore_save_state(decoded.document.payload.simulation) == OK)
	var restore_usec := Time.get_ticks_usec() - started
	assert(restored.get_last_country_migration("PL") == engine.get_last_country_migration("PL"))
	assert(restored.get_last_month_summary() == engine.get_last_month_summary())
	var serialized: String = encoded.text.to_lower()
	assert(not serialized.contains("vertices") and not serialized.contains("mesh")
		and not serialized.contains("geometry"))
	var flow_count: int = engine.get_last_country_migration("PL").get("flows", []).size()
	print("SAVE_BENCH run=%d regions=%d bytes=%d month_days_us=%d snapshot_us=%d serialize_us=%d checksum_us=%d write_us=%d read_us=%d decode_us=%d validation_us=%d restore_us=%d migration_flows=%d active_orders=%d" % [
		run_index, count, file_size, month_usec, snapshot_usec, serialize_usec, checksum_usec, write_usec,
		read_usec, decode_usec, validate_usec, restore_usec, flow_count,
		engine.get_active_investments("PL").size()])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _make_empty_engine(catalog, config: Dictionary) -> SimulationEngine:
	var copy := SimulationEngine.new()
	assert(copy.initialize(catalog, config) == OK)
	return copy
