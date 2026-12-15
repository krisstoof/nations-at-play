extends RefCounted

const PROVENANCE := ["schema_version", "dataset_id", "source_crs", "source_archive_sha256",
	"administrative_reference_date", "geometry_snapshot_date"]

var _labels: Array[Dictionary] = []
var _error := ""


func get_last_error() -> String:
	return _error


func get_labels() -> Array[Dictionary]:
	return _labels.duplicate(true)


func load_from_directory(path: String, map_metadata: Dictionary, catalog: Variant) -> Error:
	_error = ""
	var file := FileAccess.open(path.path_join("map_labels.json"), FileAccess.READ)
	if file == null:
		_error = "Cannot open map_labels.json. Run python tools/gis/import_prg.py --download"
		return ERR_FILE_CANT_READ
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		_error = "Invalid map_labels.json: %s" % json.get_error_message()
		return ERR_PARSE_ERROR
	var data: Dictionary = json.data
	if not (data.get("label_schema_version") is int or data.get("label_schema_version") is float) \
			or data.label_schema_version != 1.0 \
			or data.get("projected_crs") != "EPSG:2180":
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
	for row in data.labels:
		if not row is Dictionary or not row.get("id") is String or row.id.is_empty() \
				or ids.has(row.id) or not row.get("kind") is String \
				or not row.get("map_position") is Array or row.map_position.size() != 2:
			_error = "Invalid label row"
			return ERR_INVALID_DATA
		for component in row.map_position:
			if not (component is float or component is int) or not is_finite(float(component)):
				_error = "Non-finite label coordinate in " + row.id
				return ERR_INVALID_DATA
		if not row.get("country_id") is String or catalog.get_country(row.get("country_id", "")) == null:
			_error = "Invalid label country in " + row.id
			return ERR_INVALID_DATA
		match row.kind:
			"country":
				country_count += 1
				if row.id != row.country_id + ":country" or row.region_id != "":
					_error = "Invalid country label: " + row.id
					return ERR_INVALID_DATA
				expected_country_id = row.country_id
			"region":
				region_count += 1
				var region: Variant = catalog.get_region(row.get("region_id", ""))
				if not row.get("region_id") is String or region == null \
						or region.country_id != row.country_id \
						or row.id != row.region_id:
					_error = "Invalid region label: " + row.id
					return ERR_INVALID_DATA
			"city":
				city_count += 1
				var region: Variant = catalog.get_region(row.get("region_id", ""))
				if not row.get("name") is String or row.name.is_empty() \
						or city_names.has(row.name) or region == null or region.country_id != row.country_id:
					_error = "Invalid city label: " + row.id
					return ERR_INVALID_DATA
				if not row.get("role") is String or not row.get("source") is Dictionary \
						or not row.source.get("prng_id") is String or row.source.prng_id.is_empty():
					_error = "Invalid city source metadata: " + row.id
					return ERR_INVALID_DATA
				city_names[row.name] = true
			_:
				_error = "Unknown label kind: " + str(row.kind)
				return ERR_INVALID_DATA
		ids[row.id] = true
		pending.append(row.duplicate(true))
	if country_count != 1 or region_count != catalog.get_region_ids(expected_country_id).size() \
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
	_labels = pending
	_error = ""
	return OK
