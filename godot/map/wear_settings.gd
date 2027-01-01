extends RefCounted

# Shared by F6 and Wear Studio. Only the live Lighting tab persists changes.
const GROUPS := {
 "Battle scratches": {
  "wear_participate": ["Per battle", 0, 100, 1, "%"],
  "wear_hit": ["Per 1x hit", 0, 100, 1, "%"],
  "wear_faint": ["Faint at rest", 0, 100, 1, "%"],
  "wear_clear": ["Clear at rest", 0, 100, 1, "%"],
  "wear_field_min": ["Light clash", 0, 100, 1, "%"],
  "wear_field_max": ["Heavy clash", 0, 100, 1, "%"]
 },
 "Edge damage": {
  "wear_edge": ["White core per 1x", 0, 100, 1, "%"],
  "wear_bend": ["Bend at 2x", 0, 100, 1, "%"],
  "wear_bend_step": ["Extra bend per 1x", 0, 100, 1, "%"],
  "wear_top": ["Top edge weight", 0, 100, 1, ""],
  "wear_left": ["Left edge weight", 0, 100, 1, ""],
  "wear_right": ["Right edge weight", 0, 100, 1, ""],
  "wear_bottom": ["Bottom edge weight", 0, 100, 1, ""]
 },
 "Chip clusters": {
  "wear_new": ["New chips", 0, 100, 1, ""],
  "wear_grow": ["Widen old chips", 0, 100, 1, ""],
  "wear_both": ["Both together", 0, 100, 1, ""],
  "wear_radius_min": ["Light hit radius", 0, 15, 0.25, " mm"],
  "wear_radius_max": ["Heavy hit radius", 0, 20, 0.25, " mm"]
 },
 "Battle finish": {
  "wear_abrasion": ["Rub per battle", 0, 4, 0.05, "x"],
  "wear_burnish": ["Polished patches", 0, 100, 1, "%"],
  "wear_strength": ["Battle wear", 0, 4, 0.05, "x"],
  "wear_cloud": ["Matte haze", 0, 4, 0.05, "x"],
  "wear_polish": ["Burnished sheen", 0, 4, 0.05, "x"],
  "wear_length": ["Scratch length", 0, 4, 0.05, "x"],
  "wear_chip_size": ["Exposed stock", 0, 4, 0.05, "x"],
  "wear_corner": ["Corner lift", 0, 4, 0.05, "x"],
  "wear_oil": ["Finger oil", 0, 4, 0.05, "x"],
  "wear_oil_seconds": ["Oil fade time", 1, 90, 1, " s"]
 }
}
const HELP := {
 "wear_participate": "Chance of a longer scratch for each fighter and its gear, even without wounds.",
 "wear_hit": "Extra chance per hit. At double effective Might this chance doubles.",
 "wear_faint": "Share of new long scratches barely visible away from reflections.",
 "wear_clear": "Share of new long scratches visible in diffuse light. Remaining scratches appear in reflections.",
 "wear_field_min": "Chance of scratching the battlefield during a low-power clash.",
 "wear_field_max": "Chance of scratching the battlefield during a powerful clash.",
 "wear_edge": "Chance to expose white stock per hit equal to full boosted Might. Scales with damage.",
 "wear_bend": "Corner bend chance at double Might. No bends at or below full Might.",
 "wear_bend_step": "Percentage points added for every additional multiple above double Might.",
 "wear_top": "Relative chance of selecting this edge from the card owner's perspective.",
 "wear_left": "Relative chance of selecting this edge from the card owner's perspective.",
 "wear_right": "Relative chance of selecting this edge from the card owner's perspective.",
 "wear_bottom": "Relative chance of selecting this edge from the card owner's perspective.",
 "wear_new": "Relative weight for adding chips without enlarging nearby ones.",
 "wear_grow": "Relative weight for worsening nearby chips only.",
 "wear_both": "Relative weight for creating and widening chips in one hit. Strong hits favor this.",
 "wear_radius_min": "Distance along the edge in which a light hit can worsen chips.",
 "wear_radius_max": "Distance along the edge in which a hard hit can worsen chips.",
 "wear_abrasion": "Amount of microscopic abrasion gained from participating in one battle.",
 "wear_burnish": "Chance for rubbing to polish a patch instead of dulling it.",
 "wear_strength": "Strength of accumulated marks. Zero hides battle wear.",
 "wear_cloud": "Softening of the satin reflection in rubbed areas.",
 "wear_polish": "Brightness of polished patches under reflected light.",
 "wear_length": "Length of battle scratches. Depth has a separate control in Card stock and wear.",
 "wear_chip_size": "Size of pale paper fibers revealed at chipped edges.",
 "wear_corner": "Amount a damaged tip lifts when face up.",
 "wear_oil": "Strength of temporary sheen on a card after pickup.",
 "wear_oil_seconds": "Seconds before the sheen of a pickup disappears."
}
static func options(base: Dictionary) -> Dictionary:
	var result := base.duplicate()
	for group in GROUPS.values(): result.merge(group)
	return result

static func section(key: String) -> String:
	for title in GROUPS:
		if GROUPS[title].keys()[0] == key: return title
	return ""
