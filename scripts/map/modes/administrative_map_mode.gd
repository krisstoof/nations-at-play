extends RefCounted
## Restores the exact colors captured when MapRenderer built each region.


func prepare(renderer: Node) -> Dictionary:
	var colors := {}
	for region_id in renderer.get_region_ids():
		var region = renderer.get_region(region_id)
		if region == null:
			return {"ok": false}
		colors[region_id] = region.get_administrative_fill_color()
	return {"ok": true, "colors": colors, "legend": {}}
