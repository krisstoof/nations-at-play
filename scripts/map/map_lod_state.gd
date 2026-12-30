extends RefCounted

## Hysteretic thresholds are measured in MapCameraState.zoom multiples.
const COUNTRY_ENTER_ZOOM := 2.85
const COUNTRY_EXIT_ZOOM := 3.15
const COUNTRY_MPP_EXIT_RATIO := 1.18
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
	return update_country_view_meters_per_pixel(COUNTRY_EXIT_ZOOM / zoom, 1.0)


## The existing detail threshold is the reference m/px value. Returning to the
## overview needs 18% more ground per pixel, which leaves one shared hysteresis
## band for fills, borders, hit testing, selection and labels.
func update_country_view_meters_per_pixel(meters_per_pixel: float,
		detail_enter_meters_per_pixel: float, reset: bool = false) -> bool:
	if not is_finite(meters_per_pixel) or meters_per_pixel <= 0.0 \
			or not is_finite(detail_enter_meters_per_pixel) or detail_enter_meters_per_pixel <= 0.0:
		return country_view
	if reset:
		country_view = meters_per_pixel >= detail_enter_meters_per_pixel
	elif country_view and meters_per_pixel < detail_enter_meters_per_pixel:
		country_view = false
	elif not country_view and meters_per_pixel >= detail_enter_meters_per_pixel * COUNTRY_MPP_EXIT_RATIO:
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
