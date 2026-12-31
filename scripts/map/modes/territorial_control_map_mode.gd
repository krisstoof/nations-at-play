extends RefCounted

const NO_DATA_COLOR := Color("41515d")
const DISPUTED_COLOR := Color("d5a34b")
const MIXED_COLOR := Color("ead68a")


func prepare(catalog, renderer: Node, reader = null) -> Dictionary:
	var colors := {}
	var has_campaign_state := false
	var rendered_ids: Array[String] = renderer.get_region_ids()
	var country_view: bool = renderer.has_method("is_country_view") and renderer.is_country_view()
	for region_id in rendered_ids:
		var definition = catalog.get_region(region_id)
		var area_id: String = region_id
		if definition != null and (definition.admin_level == 0 or country_view):
			area_id = str(definition.country_id)
		var control: Dictionary = reader.get_territorial_control(area_id) \
			if reader != null and reader.has_method("get_territorial_control") else {"found": false}
		if not control.get("found", false):
			colors[region_id] = NO_DATA_COLOR
			continue
		has_campaign_state = true
		if control.get("is_mixed", false):
			colors[region_id] = MIXED_COLOR
		elif control.get("is_disputed", false):
			colors[region_id] = DISPUTED_COLOR
		else:
			var controller_id := str(control.get("controller_country_id", ""))
			colors[region_id] = renderer.get_country_fill_color(controller_id) \
				if not controller_id.is_empty() and renderer.has_method("get_country_fill_color") \
				else NO_DATA_COLOR
	return {
		"ok": true,
		"colors": colors,
		"legend": {
			"territorial_control": true,
			"territorial_control_note": "Kolor pokazuje faktycznego kontrolera. Złoty oznacza spór, jasny złoty — mieszaną kontrolę kraju w widoku państw, a szary — brak stanu kampanii.",
			"has_data": has_campaign_state,
		},
	}


static func legend_classes() -> Array[Dictionary]:
	return [
		{"label": "Obszar sporny", "color": DISPUTED_COLOR},
		{"label": "Mieszana kontrola kraju", "color": MIXED_COLOR},
		{"label": "Brak stanu kampanii", "color": NO_DATA_COLOR},
	]
