extends RefCounted

# One source for F6 Reset, the next dev launch and future exports.
const FILE := "map/tabletop_defaults.json"
static var tabs: Dictionary = read("res://" + FILE)

static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary: return {}
	for tab in data:
		if not data[tab] is Dictionary: return {}
		# Older playtest builds saved a temporary comparison switch.
		if tab == "Materials": data[tab].erase("bell_planished")
		for key in data[tab]:
			var number = data[tab][key]
			if not (number is float or number is int) or not is_finite(number): return {}
			# JSON numbers are floats. Keep millisecond fields typed for timers.
			if tab == "Shop" or (tab in ["Hover","Sand"] and key in ["hover","shimmer","reveal","sand","switch","gap","dismiss","linger","gold_time","cursor_radius"]):
				data[tab][key] = int(number)
	return data
