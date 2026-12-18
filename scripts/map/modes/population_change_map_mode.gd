extends RefCounted

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const NO_DATA := Color("687582")
const ZERO := Color("e6e1d4")
const DECREASE := [Color("f7c38c"), Color("e48b45"), Color("aa4c17")]
const INCREASE := [Color("afdbf2"), Color("599fce"), Color("276394")]
# Fixed symmetric thresholds in people. One outlier never rescales the map.
const MODERATE := 100
const LARGE := 1000


func prepare(renderer, reader) -> Dictionary:
	var period: Dictionary = reader.get_last_population_period() if reader != null else {}
	var colors := {}
	var labels := {}
	var active_regions := {}
	if reader != null:
		for id in reader.get_active_region_ids():
			active_regions[id] = true
	for id in renderer.get_region_ids():
		var delta: Variant = null
		var in_simulation := active_regions.has(id)
		if not period.is_empty() and in_simulation:
			delta = population_delta(reader.get_last_region_migration(id))
		colors[id] = color_for(delta)
		# Only the simulated regions have player-facing value labels. Other
		# geography keeps the no-data fill and legend swatch without flooding
		# the map with redundant "brak danych" captions.
		if in_simulation:
			var caption := "— brak porównania" if period.is_empty() else format_change(delta)
			labels[id] = {"text": caption, "compact_text": compact_change(delta),
				"priority": 1 if delta is int and delta != 0 else 0}
	return {"ok": true, "colors": colors, "labels": labels,
		"legend": {"population_change": true, "period": period, "classes": legend_classes()}}


static func population_delta(row: Dictionary) -> Variant:
	if row.get("opening_population") is int and row.get("closing_population") is int:
		return row.closing_population - row.opening_population
	return null


static func format_change(delta: Variant) -> String:
	if delta == null:
		return "— brak danych"
	if delta == 0:
		return "= 0 os."
	return ("▲ +" if delta > 0 else "▼ −") + Formatter.format_population(absi(delta)) + " os."


static func compact_change(delta: Variant) -> String:
	if delta == null:
		return "—"
	if delta == 0:
		return "= 0"
	if absi(delta) < LARGE:
		return format_change(delta)
	var rounded_tens := roundi(float(absi(delta)) / 100.0)
	var thousands := ("%.1f" % (float(rounded_tens) / 10.0)).replace(".", ",")
	return ("▲ +" if delta > 0 else "▼ −") + thousands + " tys."


static func color_for(delta: Variant) -> Color:
	if delta == null:
		return NO_DATA
	if delta == 0:
		return ZERO
	var magnitude := absi(delta)
	var index := 2 if magnitude >= LARGE else (1 if magnitude >= MODERATE else 0)
	return INCREASE[index] if delta > 0 else DECREASE[index]


static func legend_classes() -> Array[Dictionary]:
	return [
		{"label": "▼ ≤ −%s" % Formatter.format_population(LARGE), "color": DECREASE[2]},
		{"label": "▼ −%d do −%d" % [LARGE - 1, MODERATE], "color": DECREASE[1]},
		{"label": "▼ −%d do −1" % (MODERATE - 1), "color": DECREASE[0]},
		{"label": "= 0", "color": ZERO},
		{"label": "▲ +1 do +%d" % (MODERATE - 1), "color": INCREASE[0]},
		{"label": "▲ +%d do +%d" % [MODERATE, LARGE - 1], "color": INCREASE[1]},
		{"label": "▲ ≥ +%s" % Formatter.format_population(LARGE), "color": INCREASE[2]},
		{"label": "— brak danych", "color": NO_DATA},
	]
