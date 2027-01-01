extends RefCounted

# Keep the primary slot for compatibility with the other game modes and playback.
static func items(unit: Dictionary) -> Array:
	var result := []
	if unit.get("gear", "") != "": result.append(unit.gear)
	result.append_array(unit.get("extra_gear", []))
	return result

static func capacity(unit: Dictionary) -> int:
	return 3 if unit.name == "Master Swordsman" else 1

static func assign(unit: Dictionary, gear: Array) -> void:
	unit.gear = gear.front() if not gear.is_empty() else ""
	unit.extra_gear = gear.slice(1)

static func bonus(unit: Dictionary, catalog: Dictionary) -> int:
	if unit.get("gear", "") == "" and (not unit.has("extra_gear") or unit.extra_gear.is_empty()): return 0
	var total := 0
	for name in items(unit):
		total += int(catalog[name].get("lv", [0])[0])
	return total
