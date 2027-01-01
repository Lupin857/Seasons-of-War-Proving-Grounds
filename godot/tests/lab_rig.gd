extends RefCounted

# A temporary F6-compatible lighting override for the paused opening only.
# Sun from upper left. Keep most of the level sheet's direct irradiance
# under the lower sun while reducing the diffuse fill in the roll shadows.
const SIDE := {
	"light_angle":30., "light_direction":-110.,
	"light_energy":1.38, "light_fill":.21
}

static func apply_mode(screen, mode: int) -> bool:
	if mode < 0 or mode > 3: return false
	var roll = screen.opening.roll
	var sheet: MeshInstance3D
	var projection: MeshInstance3D
	for entry in roll.planes:
		if not entry.paper or entry.mode != 1: continue
		if entry.mat.shader == roll.Roll: sheet = entry.node
		if entry.mat.shader == roll.Shade: projection = entry.node
	if not sheet or not projection or not sheet.visible: return false
	var sun: DirectionalLight3D = screen.table.sun
	if not sun.shadow_enabled: return false

	# Keep the actual two-sided alpha depth prepass on the deformed roll.
	# Both sides cast as the paper turns over. Disable the old projection
	# on wood so the measured scene contains only one shadow solution.
	projection.visible = mode == 0
	sheet.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if mode == 0
		else GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED)
	var tuning = screen.hover_preview.tuning
	var saved: Dictionary = tuning.lighting
	if mode >= 2:
		tuning.lighting = saved.merged(SIDE, true)
		if mode == 3: tuning.lighting.light_fill = .28
	screen.lighting.apply(screen)
	tuning.lighting = saved
	return sun.shadow_opacity > 0. and sun.light_energy > 0.
