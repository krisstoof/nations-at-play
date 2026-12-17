extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Calculator = preload("res://scripts/simulation/regional_economy_calculator.gd")


func _catalog(count: int):
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for i in count:
		var id := "R%04d" % i
		catalog.add_region(Region.new(id, id, "PL", "PL", 1, id,
			Geometry.new("synthetic", id, "EPSG:2180", "2025-01-01")))
		catalog.add_population_snapshot(Snapshot.new(id, 1_000_000, "synthetic", "2024-12-31", true))
	return catalog


func _engine(count: int):
	var engine := SimulationEngine.new()
	var error := engine.initialize(_catalog(count), {"scenario_id": "benchmark", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": count})
	if error != OK:
		push_error("benchmark init failed: %s" % error)
	return engine


func _initialize() -> void:
	for region_count in [16, 380, 1000]:
		var engine = _engine(region_count)
		for day_count in [365, 3650]:
			var calc_start := Time.get_ticks_usec()
			for day in day_count:
				for id in engine.get_active_region_ids():
					Calculator.calculate(engine.get_reader().get_region_population(id), 25)
			var calc_elapsed := Time.get_ticks_usec() - calc_start
			var full_start := Time.get_ticks_usec()
			var close_elapsed := 0
			for day in day_count:
				var start := Time.get_ticks_usec()
				var result: Dictionary = engine.step()
				var elapsed := Time.get_ticks_usec() - start
				if result.month_closed:
					close_elapsed += elapsed
			var full_elapsed := Time.get_ticks_usec() - full_start
			print("BENCH regions=%d days=%d calculator_total_us=%d calculator_us/day=%.2f full_total_us=%d full_us/day=%.2f month_close_total_us=%d" % [
				region_count, day_count, calc_elapsed, float(calc_elapsed) / day_count,
				full_elapsed, float(full_elapsed) / day_count, close_elapsed])
		var investing = _engine(region_count)
		var command := {"type": "start_infrastructure_investment", "region_id": "R0000", "scale": "SMALL"}
		investing.execute_command(command)
		var active_start := Time.get_ticks_usec()
		for day in 30:
			investing.step()
		print("BENCH regions=%d active_investment_30_days_total_us=%d avg_us/day=%.2f" % [
			region_count, Time.get_ticks_usec() - active_start,
			float(Time.get_ticks_usec() - active_start) / 30.0])
	quit()
