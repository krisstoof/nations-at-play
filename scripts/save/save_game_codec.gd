extends RefCounted

const FORMAT_VERSION := 1
const MAX_FILE_BYTES := 64 * 1024 * 1024
const MAX_NODES := 1000000


static func encode(document: Dictionary) -> Dictionary:
	var packed: Dictionary = _pack_ints(document)
	packed.erase("checksum")
	# The JSON reader can round a float differently from its in-memory value.
	# Hash what the reader will see, then write the original numeric spelling.
	var parsed: Variant = JSON.parse_string(JSON.stringify(packed, "", true, true))
	if not parsed is Dictionary:
		return {"success": false, "error": "INVALID_FORMAT"}
	var digest := _sha256(JSON.stringify(parsed, "", true, true))
	packed["checksum"] = {"algorithm": "SHA-256", "value": digest}
	return {"success": true, "text": JSON.stringify(packed, "", true, true)}


static func decode(text: String) -> Dictionary:
	if text.is_empty() or text.to_utf8_buffer().size() > MAX_FILE_BYTES:
		return {"success": false, "error": "FILE_TOO_LARGE" if not text.is_empty() else "INVALID_JSON"}
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return {"success": false, "error": "INVALID_JSON"}
	var parsed: Variant = parser.data
	if not parsed is Dictionary:
		return {"success": false, "error": "INVALID_JSON"}
	var node_count := [0]
	var decoded: Variant = _unpack_ints(parsed, node_count)
	if node_count[0] > MAX_NODES or not decoded is Dictionary:
		return {"success": false, "error": "INVALID_FORMAT"}
	var checksum: Variant = parsed.get("checksum")
	if not checksum is Dictionary or checksum.get("algorithm") != "SHA-256" \
			or not checksum.get("value") is String:
		return {"success": false, "error": "INVALID_FORMAT"}
	var unsigned: Dictionary = parsed.duplicate(true)
	unsigned.erase("checksum")
	if _sha256(_canonical_json(unsigned)) != checksum.value:
		return {"success": false, "error": "CHECKSUM_MISMATCH"}
	decoded["checksum"] = checksum.duplicate(true)
	return {"success": true, "document": decoded}


static func _pack_ints(value: Variant) -> Variant:
	if value is int:
		return {"$int64": str(value)}
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(_pack_ints(item))
		return result
	if value is Dictionary:
		var result := {}
		for key in value:
			result[str(key)] = _pack_ints(value[key])
		return result
	return value


static func _unpack_ints(value: Variant, count: Array) -> Variant:
	count[0] += 1
	if value is Dictionary:
		if value.size() == 1 and value.has("$int64"):
			var raw: Variant = value["$int64"]
			if not raw is String or not _is_int64_text(raw):
				return null
			return raw.to_int()
		var result := {}
		for key in value:
			result[key] = _unpack_ints(value[key], count)
		return result
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(_unpack_ints(item, count))
		return result
	return value


static func _is_int64_text(raw: String) -> bool:
	if raw.is_empty() or raw == "-" or raw.begins_with("+") or raw.contains("e") or raw.contains("E"):
		return false
	var digits := raw.substr(1) if raw.begins_with("-") else raw
	if digits.is_empty() or not digits.is_valid_int() or (digits.length() > 1 and digits.begins_with("0")):
		return false
	if raw.begins_with("-") and digits == "0":
		return false
	var maximum := "9223372036854775807"
	var minimum_magnitude := "9223372036854775808"
	var limit := minimum_magnitude if raw.begins_with("-") else maximum
	return digits.length() < limit.length() or (digits.length() == limit.length() and digits <= limit)


static func _canonical_json(value: Variant) -> String:
	return JSON.stringify(_sorted_value(value), "", false, true)


static func _sorted_value(value: Variant) -> Variant:
	if value is Array:
		var array: Array = []
		for item in value:
			array.append(_sorted_value(item))
		return array
	if value is Dictionary:
		var keys: Array = value.keys()
		keys.sort()
		var sorted := {}
		for key in keys:
			sorted[key] = _sorted_value(value[key])
		return sorted
	return value


static func _sha256(value: String) -> String:
	var context := HashingContext.new()
	if context.start(HashingContext.HASH_SHA256) != OK:
		return ""
	context.update(value.to_utf8_buffer())
	return context.finish().hex_encode()
