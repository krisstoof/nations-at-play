extends RefCounted

## Hysteretic thresholds are measured in MapCameraState.zoom multiples.
const LOD1_ENTER_ZOOM := 4.0
const LOD0_RETURN_ZOOM := 3.5
const LOD2_ENTER_ZOOM := 8.0
const LOD1_RETURN_ZOOM := 7.0

var level := 0


func reset() -> void:
	level = 0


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
