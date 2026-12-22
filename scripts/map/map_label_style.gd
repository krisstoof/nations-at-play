extends RefCounted

const COUNTRY_ENTER_ZOOM := 1.45
const COUNTRY_EXIT_ZOOM := 1.65
const COUNTRY_DETAIL_ENTER_ZOOM := 1.65
const COUNTRY_DETAIL_EXIT_ZOOM := 1.45
const REGION_ENTER_ZOOM := 1.55
const REGION_EXIT_ZOOM := 1.35
const CITY_ENTER_ZOOM := 2.65
const CITY_EXIT_ZOOM := 2.35
const COUNTRY_CAPITAL_ENTER_ZOOM := 1.55
const COUNTRY_CAPITAL_EXIT_ZOOM := 1.35

const COUNTRY_FONT_SIZE := 24
const REGION_FONT_SIZE := 17
const CITY_FONT_SIZE := 14
const COUNTRY_COLOR := Color("e6e9e9")
const REGION_COLOR := Color("e6e9e9")
const CITY_COLOR := Color("e6e9e9")
const CAPITAL_COLOR := Color("d1b477")
const HALO_COLOR := Color("0d1622")


static func is_capital(role: String) -> bool:
	return role in ["country_capital", "country_and_voivodeship_capital"]


static func is_visible(kind: String, zoom: float, was_visible: bool, role: String = "") -> bool:
	match kind:
		"country":
			return zoom <= (COUNTRY_EXIT_ZOOM if was_visible else COUNTRY_ENTER_ZOOM) \
				or zoom >= (COUNTRY_DETAIL_EXIT_ZOOM if was_visible else COUNTRY_DETAIL_ENTER_ZOOM)
		"region":
			return zoom >= (REGION_EXIT_ZOOM if was_visible else REGION_ENTER_ZOOM)
		"city":
			if is_capital(role):
				return zoom >= (COUNTRY_CAPITAL_EXIT_ZOOM if was_visible else COUNTRY_CAPITAL_ENTER_ZOOM)
			return zoom >= (CITY_EXIT_ZOOM if was_visible else CITY_ENTER_ZOOM)
	return false


static func font_size(kind: String, definition: Dictionary = {}, zoom: float = 1.0) -> int:
	match kind:
		"country":
			var country_size := int(definition.get("font_size", COUNTRY_FONT_SIZE))
			return country_size + country_font_step(zoom)
		"region":
			return REGION_FONT_SIZE
		"city": return CITY_FONT_SIZE
	return CITY_FONT_SIZE


static func country_font_step(zoom: float) -> int:
	return clampi(roundi(zoom - COUNTRY_DETAIL_ENTER_ZOOM), 0, 2)


static func label_text(definition: Dictionary, region_name: String = "") -> String:
	match definition.get("kind", ""):
		"country": return "Polska" if definition.get("country_id", "") == "PL" else region_name
		"region": return region_name.trim_prefix("województwo ").trim_prefix("Województwo ")
		"city": return str(definition.get("name", ""))
	return ""
