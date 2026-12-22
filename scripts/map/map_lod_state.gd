extends RefCounted

## Hysteretic thresholds are measured in MapCameraState.zoom multiples.
const COUNTRY_ENTER_ZOOM := 2.85
const COUNTRY_EXIT_ZOOM := 3.15
const LOD1_ENTER_ZOOM := 4.0
const LOD0_RETURN_ZOOM := 3.5
const LOD2_ENTER_ZOOM := 8.0
const LOD1_RETURN_ZOOM := 7.0

var level := 0
var country_view := true


func reset() -> void:
	level = 0
	country_view = true


func update_country_view(zoom: float) -> bool:
	if not is_finite(zoom) or zoom <= 0.0:
		return country_view
	if country_view and zoom > COUNTRY_EXIT_ZOOM:
		country_view = false
	elif not country_view and zoom <= COUNTRY_ENTER_ZOOM:
		country_view = true
	return country_view


func update_zoom(zoom: float) -> int:
	if not is_finite(zoom) or zoom <= 0.0:
		return level
	if level == 0 and zoom >= LOD1_ENTER_ZOOM:
		level = 1
	if level == 1:
		if zoom >= LOD2_ENTER_ZOOM:
			level = 2
		elif zoom < LOD0_RETURN_ZOOM:
			level = 0
	if level == 2 and zoom < LOD1_RETURN_ZOOM:
		level = 1
		if zoom < LOD0_RETURN_ZOOM:
			level = 0
	return level
