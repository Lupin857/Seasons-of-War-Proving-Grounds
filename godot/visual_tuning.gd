extends RefCounted

const PATH := "user://oasis-visual-presets.json"
# Each slider describes the setting's range and the shipped value.
const GROUPS := {
	"Phase motion": [
		["shop_rug", "Shop rug roll (s)", .15, 2.0, .02, .69],
		["shop_deal", "Shop card deal (s)", .18, 1.60, .02, .61],
		["mobilize_entry", "Mobilize card entrance (s)", .12, 1.45, .02, .29],
		["mobilize_gather", "Mobilize gather (s)", .12, 1.6, .02, .30],
		["caravan_fold", "Caravan crop (s)", .07, 1.5, .02, .30],
		["battle_entry", "Battle deck landing (s)", .16, 1.75, .02, .58],
		["battle_motion", "Battle motion (× duration)", .35, 2.5, .05, 1.0],
		["battle_read", "Auto reading pause (×)", .25, 2.5, .05, 1.0],
	],
	"Lighting": [
		["sun_energy", "Sun strength", 0.0, 1.1, .01, .43],
		["sun_warmth", "Sun warmth", 0.0, 1.0, .01, 0.0],
		["sun_angle", "Sun height", 24.0, 78.0, .5, 45.2654],
		["sun_direction", "Sun direction", -180.0, 180.0, 1.0, -30.0],
		["ambient", "Ambient light", 0.0, 1.25, .01, .60],
	],
	"Shadows": [
		["shadow_opacity", "Cast shadow strength", 0.0, 1.0, .01, .78],
		["shadow_bias", "Surface shadow bias", .3, 3.0, .05, 1.5],
		["contact", "Contact shadow strength", 0.0, 1.5, .01, 1.0],
		["contact_softness", "Contact shadow softness", .55, 1.8, .05, 1.0],
	],
	"Drag": [
		["hover", "Hover height", 0.0, .42, .01, .14],
		["lift", "Drag height", .25, 1.6, .01, .86],
		["pickup", "Pickup response", 4.0, 36.0, .5, 16.0],
		["settle", "Release time", .45, 2.0, .05, 1.0],
	],
	"Tilt": [
		["hover_facing", "Face camera on hover", 0.0, 1.0, .05, 1.0],
		["drag_facing", "Face camera while held", 0.0, 1.0, .05, 1.0],
		["side_tip", "Left / right tip (°)", 0.0, 24.0, .5, 9.0],
		["edge_tip", "Edge tilt in depth (°)", 0.0, 20.0, .5, 5.0],
		["travel_pitch", "Forward / back tilt (°)", 0.0, 18.0, .5, 0.0],
		["response", "Tilt response", 3.0, 32.0, .5, 14.0],
	],
	"Flights": [
		["flight_time", "Flight time", .45, 2.0, .05, 1.0],
		["flight_arc", "Flight height", 0.0, 2.0, .05, 1.0],
		["flight_ease", "Ease into launch and landing", 0.0, 1.0, .05, 1.0],
		["deal_spacing", "Deal spacing", .3, 2.2, .05, 1.0],
	]
}

static func clean(values: Dictionary = {}) -> Dictionary:
	var out := {}
	var old_lean = values.get("lean",1.0)
	var legacy_scale := clampf(float(old_lean),0.0,2.2) if old_lean is float or old_lean is int else 1.0
	var defaults := {"side_tip":9.0*legacy_scale,"edge_tip":5.0*legacy_scale}
	for group in GROUPS.values():
		for field in group:
			var value = values.get(field[0],defaults.get(field[0],field[5]))
			if not (value is float or value is int) or not is_finite(float(value)):
				value = field[5]
			out[field[0]] = clampf(float(value),field[2],field[3])
	return out

static func read_presets() -> Dictionary:
	if FileAccess.file_exists(PATH):
		var contents = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if contents is Dictionary:
			var presets = contents.get("profiles")
			if presets is Dictionary:
				return {"active":str(contents.get("active","")),"profiles":presets}
	return {"active":"","profiles":{}}

static func write_presets(data: Dictionary) -> bool:
	var file := FileAccess.open(PATH+".new",FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify(data,"  "))
	file.close()
	return DirAccess.rename_absolute(PATH+".new",PATH)==OK
