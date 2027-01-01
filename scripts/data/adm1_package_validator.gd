extends RefCounted

const MAX_RECONCILED_BOUNDARY_DEVIATION_M := 125.0


static func validate_reconciliation(reconciliation: Variant, expected_region_ids: Array,
		country_id: String) -> Dictionary:
	if not reconciliation is Dictionary \
			or not reconciliation.get("out_of_view_region_ids") is Array \
			or not reconciliation.get("viewport_clipped_region_ids") is Array:
		return {"success": false, "error": "reconciliation metadata is invalid"}
	var out_of_view_ids: Array = reconciliation.out_of_view_region_ids
	var unique_out_of_view := {}
	for raw_region_id: Variant in out_of_view_ids:
		if not raw_region_id is String or raw_region_id.is_empty() \
				or not raw_region_id.begins_with(country_id + "-ADM1-") \
				or expected_region_ids.has(raw_region_id) or unique_out_of_view.has(raw_region_id):
			return {"success": false, "error": "reconciliation region IDs are invalid"}
		unique_out_of_view[raw_region_id] = true
	var source_region_ids := {}
	for region_id in expected_region_ids:
		source_region_ids[region_id] = true
	for region_id in unique_out_of_view:
		source_region_ids[region_id] = true
	var unique_clipped := {}
	for raw_region_id: Variant in reconciliation.viewport_clipped_region_ids:
		if not raw_region_id is String or not source_region_ids.has(raw_region_id) \
				or unique_clipped.has(raw_region_id):
			return {"success": false, "error": "viewport clipping region IDs are invalid"}
		unique_clipped[raw_region_id] = true
	var source_feature_count: Variant = reconciliation.get("source_feature_count", -1)
	var visible_feature_count: Variant = reconciliation.get("visible_feature_count", -1)
	var omitted_component_count: Variant = reconciliation.get("viewport_omitted_component_count", -1)
	var omitted_area_m2: Variant = reconciliation.get("viewport_omitted_area_m2", -1)
	if not _number(source_feature_count) or source_feature_count != expected_region_ids.size() \
			+ unique_out_of_view.size() or not _number(visible_feature_count) \
			or visible_feature_count != expected_region_ids.size() \
			or not _number(omitted_component_count) or omitted_component_count < 0 \
			or omitted_component_count != int(omitted_component_count) \
			or not _number(omitted_area_m2) or omitted_area_m2 < 0 \
			or (omitted_component_count == 0) != (omitted_area_m2 <= 0.1) \
			or (omitted_component_count == 0) != unique_clipped.is_empty():
		return {"success": false, "error": "reconciliation feature counts are invalid"}
	var after_audit: Variant = reconciliation.get("after_reconciliation", {})
	if not after_audit is Dictionary or after_audit.get("coverage_valid") != true \
			or not _number(after_audit.get("symmetric_difference_m2")) \
			or after_audit.symmetric_difference_m2 < 0 or after_audit.symmetric_difference_m2 > 0.1 \
			or not _number(after_audit.get("boundary_hausdorff_m")) \
			or after_audit.boundary_hausdorff_m < 0 \
			or after_audit.boundary_hausdorff_m > MAX_RECONCILED_BOUNDARY_DEVIATION_M \
			or not _number(after_audit.get("maximum_boundary_hausdorff_m")) \
			or after_audit.maximum_boundary_hausdorff_m != MAX_RECONCILED_BOUNDARY_DEVIATION_M:
		return {"success": false, "error": "reconciliation audit failed"}
	return {"success": true}


static func validate_geometry_package(country_id: String, resource: Dictionary,
		metadata: Dictionary, root: Dictionary) -> Dictionary:
	var expected_ids: Variant = resource.get("region_ids", [])
	var expected_datasets: Variant = resource.get("identity_dataset_ids", [])
	var identity_reference_date: Variant = resource.get("identity_reference_date")
	if root.get("schema_version") != 1 or root.get("country_id") != country_id \
			or root.get("dataset_id") != metadata.get("adm1_source_dataset_id", "") \
			or root.get("source_archive_sha256") != metadata.get("adm1_source_archive_sha256", "") \
			or root.get("source_crs") != metadata.get("adm1_source_crs", "") \
			or root.get("projected_crs") != metadata.get("projected_crs", "") \
			or root.get("base_geometry_sha256") != metadata.get("source_geometry_sha256", "") \
			or (identity_reference_date != null and (not identity_reference_date is String \
				or identity_reference_date.is_empty())) \
			or root.get("identity_reference_date") != identity_reference_date \
			or not expected_ids is Array or expected_ids.is_empty() \
			or not expected_datasets is Array or expected_datasets.is_empty() \
			or not expected_datasets.has(root.get("identity_dataset_id")) \
			or not root.get("regions") is Array or root.regions.size() != expected_ids.size():
		return {"success": false, "error": "header or region index is invalid"}
	var audit := validate_reconciliation(resource.get("reconciliation"), expected_ids, country_id)
	if not audit.success:
		return audit
	var regions := {}
	for source_row in root.regions:
		if not source_row is Dictionary or not source_row.get("region_id") is String:
			return {"success": false, "error": "region record is invalid"}
		var region_id: String = source_row.region_id
		if region_id.strip_edges().is_empty() or not expected_ids.has(region_id) or regions.has(region_id) \
				or not expected_datasets.has(source_row.get("identity_dataset_id")) \
				or source_row.get("identity_reference_date") != identity_reference_date \
				or not is_valid_geometry(source_row, true):
			return {"success": false, "error": "region geometry or identity is invalid"}
		regions[region_id] = source_row
	for region_id in expected_ids:
		if not regions.has(region_id):
			return {"success": false, "error": "region set is incomplete"}
	return {"success": true, "regions": regions}


static func is_valid_geometry(row: Dictionary, require_viewport_audit := false) -> bool:
	var bounds: Variant = row.get("bbox")
	var has_viewport_audit := row.has("viewport_clipped") \
		or row.has("viewport_omitted_component_count") or row.has("viewport_omitted_area_m2")
	if not _numbers(bounds, 4) or bounds[0] >= bounds[2] or bounds[1] >= bounds[3] \
			or not _number(row.get("projected_area_m2")) or row.projected_area_m2 <= 0 \
			or (require_viewport_audit and not has_viewport_audit) \
			or not row.get("polygons") is Array or row.polygons.is_empty() \
			or not row.get("source_geometry_type") is String \
			or row.source_geometry_type not in ["Polygon", "MultiPolygon"] \
			or (row.source_geometry_type == "Polygon" and row.polygons.size() != 1):
		return false
	if has_viewport_audit:
		if not row.get("viewport_clipped") is bool \
				or not _number(row.get("viewport_omitted_component_count")) \
				or row.viewport_omitted_component_count < 0 \
				or row.viewport_omitted_component_count != int(row.viewport_omitted_component_count) \
				or not _number(row.get("viewport_omitted_area_m2")) or row.viewport_omitted_area_m2 < 0 \
				or (row.viewport_omitted_component_count == 0) != (row.viewport_omitted_area_m2 <= 0.1) \
				or row.viewport_clipped != (row.viewport_omitted_component_count > 0):
			return false
	var actual_bounds := [INF, INF, -INF, -INF]
	for polygon in row.polygons:
		if not polygon is Dictionary or not polygon.get("holes") is Array \
				or not _ring(polygon.get("exterior"), true, actual_bounds):
			return false
		for hole in polygon.holes:
			if not _ring(hole, false, actual_bounds):
				return false
	return actual_bounds == bounds


static func _ring(ring: Variant, exterior: bool, bounds: Array) -> bool:
	if not ring is Array or ring.size() < 4:
		return false
	var twice_area := 0.0
	for index in ring.size():
		var point: Variant = ring[index]
		if not _numbers(point, 2):
			return false
		bounds[0] = minf(bounds[0], float(point[0]))
		bounds[1] = minf(bounds[1], float(point[1]))
		bounds[2] = maxf(bounds[2], float(point[0]))
		bounds[3] = maxf(bounds[3], float(point[1]))
		if index > 0:
			twice_area += (float(ring[index - 1][0]) - float(ring[0][0])) \
				* (float(point[1]) - float(ring[0][1]))
			twice_area -= (float(ring[index - 1][1]) - float(ring[0][1])) \
				* (float(point[0]) - float(ring[0][0]))
	return ring[0] == ring[-1] and is_finite(twice_area) \
		and (twice_area < 0.0 if exterior else twice_area > 0.0)


static func _numbers(value: Variant, count: int) -> bool:
	if not value is Array or value.size() != count:
		return false
	for item in value:
		if not _number(item):
			return false
	return true


static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value)
