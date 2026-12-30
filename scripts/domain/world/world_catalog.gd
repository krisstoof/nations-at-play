extends RefCounted

const CountryDefinition = preload("res://scripts/domain/geography/country_definition.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")

var _countries := {}
var _regions := {}
var _snapshots := {}
var _children := {}
var _sealed := false


func seal() -> void:
	_sealed = true


func add_country(definition: CountryDefinition) -> Error:
	if _sealed:
		return ERR_LOCKED
	if definition == null or not definition.is_valid():
		return ERR_INVALID_PARAMETER
	if _children.has(definition.id):
		return ERR_ALREADY_EXISTS
	_countries[definition.id] = definition
	_children[definition.id] = []
	return OK


func add_region(definition: RegionDefinition) -> Error:
	return add_regions([definition])


## Validates the complete hierarchy batch before changing any catalog index.
func add_regions(definitions: Array) -> Error:
	if _sealed:
		return ERR_LOCKED
	var pending := {}
	for definition in definitions:
		if definition == null or not definition is RegionDefinition or not definition.is_valid():
			return ERR_INVALID_PARAMETER
		if _children.has(definition.id) or pending.has(definition.id):
			return ERR_ALREADY_EXISTS
		if not _countries.has(definition.country_id):
			return ERR_DOES_NOT_EXIST
		if definition.admin_level == 0:
			if definition.parent_id != definition.country_id \
					or definition.administrative_unit_type != "country":
				return ERR_INVALID_PARAMETER
		elif definition.admin_level == 1:
			if definition.parent_id != definition.country_id:
				return ERR_INVALID_PARAMETER
		else:
			var parent: RegionDefinition = pending.get(definition.parent_id, get_region(definition.parent_id))
			if parent == null:
				return ERR_DOES_NOT_EXIST
			if parent.country_id != definition.country_id or parent.admin_level != definition.admin_level - 1:
				return ERR_INVALID_PARAMETER
		pending[definition.id] = definition
	for definition: RegionDefinition in definitions:
		_regions[definition.id] = definition
		_children[definition.id] = []
		_children[definition.parent_id].append(definition.id)
	return OK


func add_population_snapshot(snapshot: PopulationSnapshot) -> Error:
	return add_population_snapshots([snapshot])


## Validates the whole batch before registering any historical population data.
func add_population_snapshots(snapshots: Array) -> Error:
	if _sealed:
		return ERR_LOCKED
	var pending := {}
	for snapshot in snapshots:
		if snapshot == null or not snapshot is PopulationSnapshot or not snapshot.is_valid():
			return ERR_INVALID_PARAMETER
		if not _regions.has(snapshot.region_id):
			return ERR_DOES_NOT_EXIST
		if _snapshots.has(snapshot.region_id) or pending.has(snapshot.region_id):
			return ERR_ALREADY_EXISTS
		pending[snapshot.region_id] = snapshot
	_snapshots.merge(pending)
	return OK


func get_country(id: String) -> CountryDefinition:
	return _countries.get(id)


func get_country_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_countries.keys())
	ids.sort()
	return ids


func get_region(id: String) -> RegionDefinition:
	return _regions.get(id)


func get_parent_id(id: String) -> String:
	var region := get_region(id)
	return region.parent_id if region != null else ""


func get_population_snapshot(id: String) -> PopulationSnapshot:
	return _snapshots.get(id)


func get_children(id: String) -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_children.get(id, []))
	ids.sort()
	return ids


func get_region_ids(country_id: String) -> Array[String]:
	var ids: Array[String] = []
	for region: RegionDefinition in _regions.values():
		if region.country_id == country_id:
			ids.append(region.id)
	ids.sort()
	return ids


func get_region_ids_at_level(country_id: String, admin_level: int) -> Array[String]:
	var ids: Array[String] = []
	for region: RegionDefinition in _regions.values():
		if region.country_id == country_id and region.admin_level == admin_level:
			ids.append(region.id)
	ids.sort()
	return ids
