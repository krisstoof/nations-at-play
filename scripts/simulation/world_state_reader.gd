extends RefCounted

var _world
var _engine: WeakRef


func _init(world, engine) -> void:
	_world = world
	_engine = weakref(engine)


func get_region_state(id: String):
	return _world.get_region_state(id)


func get_region_population(id: String):
	var state = _world.get_region_state(id)
	return state.population.total_population if state != null and state.population != null else null


func get_active_region_ids() -> Array[String]:
	return _world.get_active_region_ids()


func aggregate_population(id: String) -> Dictionary:
	return _world.aggregate_population(id)


func get_step_index() -> int:
	return _engine.get_ref().get_step_index()


func get_current_date() -> String:
	return _engine.get_ref().get_current_date()
