extends RefCounted

# Directory of actual F6 sections. Controls inherit their section, never a second
# value or save path. Cross-list a section when designers look in both places.
const TOPICS := {
	"Cards and wear": ["Card stock and wear", "Battle scratches", "Battle finish", "Edge damage", "Chip clusters", "Linen and gloss", "Satin cards", "Card previews", "Placement & finish", "Lighting presets and diagnostics"],
	"Hover previews": ["Preview timing", "Tilt & placement", "Card previews", "Satin cards", "Dissolve", "Wind & cursor"],
	"Hands and orders": ["Hands", "Hand movement", "Hand timing", "Dragging", "Planning orders", "Placement & finish", "Selection glow", "Drag trail", "Formation and hand"],
	"Bowls and coins": ["Water bowls", "Bowl physics", "Rigid coin settling", "Bowls and Water", "Brass reflections", "Cursor reflection", "Opening replay"],
	"Bell and brass": ["Bell", "Brass reflections", "Cursor reflection", "Water bowls", "Merchant case preview"],
	"Wood and map": ["Wooden tabletop", "Wood reflections and grain", "Map ink and roads", "Parchment", "Parchment relief", "Surface roughness", "Material depth", "Parchment dust"],
	"Rugs": ["Both rugs", "Indigo fabric and embroidery", "Crimson fabric and embroidery", "Woven rugs", "Rugs", "Rug dust", "Surface roughness", "Material depth"],
	"Standards": ["Replacement preview", "Position on battlefield", "Placement", "Battle positions", "Battle gusts", "Winning sweep", "Fall and landing", "Battlefield takeover", "Linen and suspension", "Surface detail"],
	"Shop and tray": ["Shop sandbox", "Draw & purchase", "Sales & closing", "Market and draft", "Merchant case preview", "Material depth", "Brass reflections", "Hands"],
	"Opening and draft": ["Opening replay", "Timeline", "Parchment", "Parchment dust", "Rugs", "Rug dust", "Battlefield deck", "Deal and landing", "Battlefield flip", "Bell", "Bowls and Water", "Market and draft"],
	"Formation and gear": ["Test scenarios", "Formation and hand", "Attachments", "Attachment compression", "Deck gathering", "Camera and lighting", "Hands"],
	"Battle and strikes": ["Duel replay", "Test duel setup", "Combat timing", "Windup", "Lunge", "Shape", "Attachment compression", "Recoil and return", "Landing", "Skid trails", "Dust", "Sand grains", "Camera shake", "Camera and lighting"],
	"Damage and tokens": ["Wooden damage cubes", "Damage physics", "Wound sand", "Battle tokens", "Discarded token sand", "Sand grains", "Duel replay"],
	"Sand and dust": ["Ambient dust", "Dissolve", "Wind & cursor", "Selection glow", "Sand grains", "Wind & swirls", "Drag trail", "Parchment dust", "Rug dust", "Dust", "Wound sand", "Discarded token sand"],
	"Camera": ["Framing", "Perspective", "Hands", "Camera and lighting", "Camera shake", "Timeline"],
	"Light and shadows": ["Lighting presets and diagnostics", "Daylight", "Tent canopy", "Shadows and edges", "Sun shadows and resolution", "Ambient occlusion (SSAO)", "Indirect lighting (SSIL)", "Local reflections", "Brass reflections", "Cursor reflection", "Ambient dust"],
	"Tests and performance": ["Frame timing and GPU", "Lighting presets and diagnostics", "Opening replay", "Shop sandbox", "Test scenarios", "Duel replay", "Test duel setup", "Replacement preview"]
}

const LABELS := {
	"Water bowls":"Bowl finish and coin diameter",
	"Bowls and Water":"Bowl size, entrance and coin drops",
	"Bowl physics":"Drag, flick and coin physics",
	"Hands":"Hand placement for both players",
	"Damage physics":"Wound cube physics",
	"Dust":"Impact dust",
	"Shape":"Squash and stretch",
	"Placement & finish":"Target pull and satin reflection",
	"Camera and lighting":"Battle camera and dimming"
}

const KEYWORDS := {
	"coin_diameter":"size scale tokens",
	"bowl_roughness":"softness blur polish gloss",
	"wood_planks":"walnut wood oil original switch"
}

const ALIASES := {
	"Bell":"plate hammered brass plunger service bell model",
	"Water bowls":"metal finish",
	"Rigid coin settling":"bowl physics rattle damping",
	"Bowl physics":"coins shake flip drag toss",
	"Attachments":"equipment gear weapons shield",
	"Replacement preview":"standard flag banner takeover test",
	"Test scenarios":"mobilize attack defend",
	"Test duel setup":"unit gear weapons",
	"Duel replay":"test duel scrub",
	"Wooden damage cubes":"wound",
	"Damage physics":"wound cube",
	"Ambient dust":"motes particles",
	"Linen and gloss":"card weave texture",
	"Satin cards":"gloss reflections",
	"Hands":"position extent layout",
	"Lighting presets and diagnostics":"sun tent mask wear effects",
	"Frame timing and GPU":"fps stutter profiling"
}

