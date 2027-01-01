extends RefCounted

# Palette names match the two rugs. Only the viewer knows when a face may
# be shown. A hidden order's two surfaces depend solely on its public owner.
const PALETTES := ["blue", "red"]
const DIRECTORY := "res://art/map/prints/"

static func back(seat: int) -> String:
	return DIRECTORY + PALETTES[seat] + ".png"

static func face(seat: int, action: String) -> String:
	return DIRECTORY + PALETTES[seat] + "-" + action.to_lower() + ".png"
