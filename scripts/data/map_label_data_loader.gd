extends RefCounted

const PROVENANCE := ["schema_version", "dataset_id", "source_crs", "source_archive_sha256",
	"administrative_reference_date", "geometry_snapshot_date"]

var _labels: Array[Dictionary] = []
var _error := ""
var _load_timing_ms := {"file_io_ms": 0.0, "json_parse_ms": 0.0}


func get_last_error() -> String:
	return _error


func get_load_timing_diagnostics() -> Dictionary:
	return _load_timing_ms.duplicate()


func _add_load_timing(key: String, started_usec: int) -> void:
	_load_timing_ms[key] = float(_load_timing_ms.get(key, 0.0)) \
		+ float(Time.get_ticks_usec() - started_usec) / 1000.0


func get_labels() -> Array[Dictionary]:
	return _labels.duplicate(true)


func load_from_directory(path: String, map_metadata: Dictionary, catalog: Variant) -> Error:
	_load_timing_ms = {"file_io_ms": 0.0, "json_parse_ms": 0.0}
	_error = ""
	if catalog == null:
		_error = "Missing world catalog for map labels"
		return ERR_INVALID_DATA
	if not catalog is Object:
		_error = "Invalid world catalog for map labels"
		return ERR_INVALID_DATA
	if not catalog.has_method("get_country") or not catalog.has_method("get_region") \
			or not catalog.has_method("get_region_ids"):
		_error = "Invalid world catalog for map labels"
		return ERR_INVALID_DATA
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open(path.path_join("map_labels.json"), FileAccess.READ)
	if file == null:
		_add_load_timing("file_io_ms", io_started_usec)
		_error = "Cannot open map_labels.json. Run python tools/gis/import_prg.py --download"
		return ERR_FILE_CANT_READ
	var contents := file.get_as_text()
	_add_load_timing("file_io_ms", io_started_usec)
	var json := JSON.new()
	var parse_started_usec := Time.get_ticks_usec()
	var parse_error := json.parse(contents)
	_add_load_timing("json_parse_ms", parse_started_usec)
	if parse_error != OK or not json.data is Dictionary:
		_error = "Invalid map_labels.json: %s" % json.get_error_message()
		return ERR_PARSE_ERROR
	var data: Dictionary = json.data
	if not (data.get("label_schema_version") is int or data.get("label_schema_version") is float) \
			or data.label_schema_version != 1.0 \
			or data.get("projected_crs") not in ["EPSG:2180", "EPSG:3035"]:
		_error = "Unsupported label dataset schema or projected CRS"
		return ERR_INVALID_DATA
	for key in PROVENANCE:
		if not data.has(key) or not map_metadata.has(key) or not is_same(data[key], map_metadata[key]):
			_error = "Label and map data disagree on " + key
			return ERR_INVALID_DATA
	for key in ["projected_crs", "meters_per_map_unit", "origin_easting_m", "origin_northing_m"]:
		if not data.has(key) or not map_metadata.has(key) or not is_same(data[key], map_metadata[key]):
			_error = "Label and map data disagree on " + key
			return ERR_INVALID_DATA
	if not data.get("labels") is Array or data.labels.is_empty():
		_error = "Expected a non-empty label set"
		return ERR_INVALID_DATA
	var ids := {}
	var city_names := {}
	var region_count := 0
	var city_count := 0
	var country_count := 0
	var expected_country_id := ""
	var pending: Array[Dictionary] = []
	for raw_row in data.labels:
		if not raw_row is Dictionary:
			_error = "Invalid label row"
			return ERR_INVALID_DATA
		var row: Dictionary = raw_row
		for field in ["id", "kind", "country_id", "map_position", "priority"]:
			if not row.has(field):
				_error = "Missing required label field: " + field
				return ERR_INVALID_DATA
		var label_id: Variant = row["id"]
		var kind: Variant = row["kind"]
		var country_id: Variant = row["country_id"]
		var map_position: Variant = row["map_position"]
		var priority: Variant = row["priority"]
		if not label_id is String:
			_error = "Invalid label id type"
			return ERR_INVALID_DATA
		if label_id.is_empty() or ids.has(label_id):
			_error = "Empty or duplicate label id: " + label_id
			return ERR_INVALID_DATA
		if not kind is String:
			_error = "Invalid label kind type: " + label_id
			return ERR_INVALID_DATA
		if not country_id is String:
			_error = "Invalid label country id type: " + label_id
			return ERR_INVALID_DATA
		if country_id.is_empty():
			_error = "Empty label country id: " + label_id
			return ERR_INVALID_DATA
		if not map_position is Array:
			_error = "Invalid map position in label: " + label_id
			return ERR_INVALID_DATA
		if map_position.size() != 2:
			_error = "Invalid map position in label: " + label_id
			return ERR_INVALID_DATA
		if not (priority is int or priority is float):
			_error = "Invalid label priority: " + label_id
			return ERR_INVALID_DATA
		if not is_finite(float(priority)):
			_error = "Invalid label priority: " + label_id
			return ERR_INVALID_DATA
		for component in map_position:
			if not component is float and not component is int:
				_error = "Invalid label coordinate in " + label_id
				return ERR_INVALID_DATA
			if not is_finite(float(component)):
				_error = "Non-finite label coordinate in " + label_id
				return ERR_INVALID_DATA
		if catalog.get_country(country_id) == null:
			_error = "Invalid label country in " + label_id
			return ERR_INVALID_DATA
		match kind:
			"country":
				country_count += 1
				if not row.has("region_id"):
					_error = "Missing region_id in country label: " + label_id
					return ERR_INVALID_DATA
				var region_id: Variant = row["region_id"]
				if not region_id is String:
					_error = "Invalid region_id type in country label: " + label_id
					return ERR_INVALID_DATA
				if not region_id.is_empty() or label_id != country_id + ":country":
					_error = "Invalid country label: " + label_id
					return ERR_INVALID_DATA
				expected_country_id = country_id
			"region":
				region_count += 1
				if not row.has("region_id"):
					_error = "Missing region_id in region label: " + label_id
					return ERR_INVALID_DATA
				var region_id: Variant = row["region_id"]
				if not region_id is String:
					_error = "Invalid region_id type in region label: " + label_id
					return ERR_INVALID_DATA
				if region_id.is_empty() or label_id != region_id:
					_error = "Invalid region_id in region label: " + label_id
					return ERR_INVALID_DATA
				var region: Variant = catalog.get_region(region_id)
				if region == null or region.country_id != country_id:
					_error = "Invalid region label: " + label_id
					return ERR_INVALID_DATA
			"city":
				city_count += 1
				if not row.has("region_id"):
					_error = "Missing region_id in city label: " + label_id
					return ERR_INVALID_DATA
				var region_id: Variant = row["region_id"]
				if not region_id is String:
					_error = "Invalid region_id type in city label: " + label_id
					return ERR_INVALID_DATA
				var city_name: Variant = row.get("name")
				var role: Variant = row.get("role")
				var city_source: Variant = row.get("source")
				if region_id.is_empty():
					_error = "Empty region_id in city label: " + label_id
					return ERR_INVALID_DATA
				if not city_name is String:
					_error = "Invalid city name: " + label_id
					return ERR_INVALID_DATA
				if city_name.is_empty():
					_error = "Invalid city name: " + label_id
					return ERR_INVALID_DATA
				if city_names.has(city_name):
					_error = "Duplicate city name: " + city_name
					return ERR_INVALID_DATA
				if not role is String:
					_error = "Invalid city role: " + label_id
					return ERR_INVALID_DATA
				if role.is_empty():
					_error = "Invalid city role: " + label_id
					return ERR_INVALID_DATA
				if not city_source is Dictionary:
					_error = "Invalid city source metadata: " + label_id
					return ERR_INVALID_DATA
				if not city_source.has("prng_id"):
					_error = "Missing PRNG id in city source: " + label_id
					return ERR_INVALID_DATA
				var prng_id: Variant = city_source["prng_id"]
				if not prng_id is String:
					_error = "Invalid city source metadata: " + label_id
					return ERR_INVALID_DATA
				if prng_id.is_empty():
					_error = "Invalid city label fields: " + label_id
					return ERR_INVALID_DATA
				var region: Variant = catalog.get_region(region_id)
				if region == null or region.country_id != country_id:
					_error = "Invalid city region: " + label_id
					return ERR_INVALID_DATA
				city_names[city_name] = true
			_:
				_error = "Unknown label kind: " + str(kind)
				return ERR_INVALID_DATA
		ids[label_id] = true
		pending.append(row.duplicate(true))
	if country_count != 1 or region_count != catalog.get_region_ids_at_level(expected_country_id, 1).size() \
			or city_count != data.labels.size() - region_count - country_count:
		_error = "Label kind counts are inconsistent"
		return ERR_INVALID_DATA
	if city_count > 0:
		var source: Variant = data.get("city_data_source")
		if not source is Dictionary:
			_error = "Missing PRNG source metadata"
			return ERR_INVALID_DATA
		for field in ["provider", "dataset", "source_url", "feature_type", "retrieved_at",
				"source_response_sha256", "licence", "coordinate_reference_system", "response_crs"]:
			if not source.get(field) is String or source[field].strip_edges().is_empty():
				_error = "Missing PRNG source metadata field " + field
				return ERR_INVALID_DATA
		var source_digest: String = source.source_response_sha256
		if source_digest.length() != 64 or not source_digest.is_valid_hex_number(false) \
				or source_digest[0] in ["+", "-"] or source.coordinate_reference_system != "EPSG:2180":
			_error = "Invalid PRNG source metadata"
			return ERR_INVALID_DATA
		if source.get("response_axis_order") != ["Northing", "Easting"] \
				or source.get("normalized_coordinate_order") != ["easting", "northing"]:
			_error = "PRNG coordinates are not normalized to [easting, northing]"
			return ERR_INVALID_DATA
	# Keep PRNG validation and the Polish-only dataset independent of foreign points.
	if map_metadata.get("country_source_dataset_id") == "natural-earth-europe-5.1.1":
		_append_capitals(pending, map_metadata, catalog, ids, city_names)
	_labels = pending
	_error = ""
	return OK


func _append_capitals(pending: Array[Dictionary], metadata: Dictionary, catalog: Variant,
		ids: Dictionary, city_names: Dictionary) -> void:
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open("res://data/europe/national_capitals.json", FileAccess.READ)
	if file == null:
		_add_load_timing("file_io_ms", io_started_usec)
		push_warning("Missing optional Europe capitals layer.")
		return
	var contents := file.get_as_text()
	_add_load_timing("file_io_ms", io_started_usec)
	var parse_started_usec := Time.get_ticks_usec()
	var parsed: Variant = JSON.parse_string(contents)
	_add_load_timing("json_parse_ms", parse_started_usec)
	if not parsed is Dictionary or parsed.get("schema_version") != 1 \
			or parsed.get("projected_crs") != metadata.projected_crs or metadata.projected_crs != "EPSG:3035" \
			or parsed.get("source") != "Natural Earth Populated Places 5.1.2" \
			or parsed.get("source_crs") != "EPSG:4326" \
			or parsed.get("source_url") != "https://naturalearth.s3.amazonaws.com/10m_cultural/ne_10m_populated_places.zip" \
			or parsed.get("sha256") != "cd149186f03d2603e0410da399b980a4357d0ac32d3a2305a49ed3dffcc41d7b" \
			or not parsed.get("capitals") is Dictionary or parsed.capitals.size() != 44:
		push_warning("Invalid optional Europe capitals layer.")
		return
	var scale := float(metadata.meters_per_map_unit)
	if not is_finite(scale) or scale <= 0.0:
		push_warning("Invalid map scale for Europe capitals.")
		return
	var added: Array[Dictionary] = []
	var added_ids := {}
	var added_names := {}
	for code: String in parsed.capitals:
		var city: Variant = parsed.capitals[code]
		var label_id := code + ":capital"
		if code in ["PL", "AX", "FO", "GG", "GI", "IM", "JE"] or ids.has(label_id) \
				or catalog.get_country(code) == null or not city is Dictionary \
				or not city.get("name") is String or city.name.strip_edges().is_empty() \
				or city_names.has(city.name) or added_names.has(city.name) \
				or not city.get("ne_id") is String or city.ne_id.is_empty() \
				or typeof(city.get("easting_m")) not in [TYPE_FLOAT, TYPE_INT] \
				or typeof(city.get("northing_m")) not in [TYPE_FLOAT, TYPE_INT]:
			push_warning("Invalid or ambiguous ADM0 capital: " + code)
			return
		var region_id := "ADM0-" + code
		var region = catalog.get_region(region_id)
		if region == null or region.admin_level != 0 or region.country_id != code:
			push_warning("Missing ADM0 geometry for capital: " + code)
			return
		var easting := float(city.easting_m)
		var northing := float(city.northing_m)
		var x := (easting - float(metadata.origin_easting_m)) / scale
		var y := (float(metadata.origin_northing_m) - northing) / scale
		if not is_finite(easting) or not is_finite(northing) or not is_finite(x) or not is_finite(y) \
				or x < 0.0 or y < 0.0 or x > metadata.map_bounds[2] or y > metadata.map_bounds[3]:
			push_warning("Europe capital is outside the displayed map extent: " + code)
			return
		added.append({"id": label_id, "kind": "city", "role": "country_capital",
			"country_id": code, "region_id": region_id, "name": city.name, "priority": 85,
			"map_position": [x, y], "source": {"dataset": parsed.source, "ne_id": city.ne_id}})
		added_ids[label_id] = true
		added_names[city.name] = true
	if added.size() != 44:
		push_warning("Incomplete optional Europe capitals layer.")
		return
	pending.append_array(added)
	ids.merge(added_ids)
	city_names.merge(added_names)
