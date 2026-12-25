extends RefCounted

# Presentation settings shared by table meshes, hand controllers and F6.
const SELECTION := {
	"fade_in_ms":140.0, "fade_out_ms":330.0,
	"rim_px":1.7, "glow":1.05, "glint_speed":1.15, "hover_gain":1.5, "burst":1.0,
	"card_sand":1.0, "field_sand":1.35,
	"density_fx":10.0, "grain_size":0.6,
	"grain_speed":1.25, "grain_life":2.35, "grain_randomness":40.0,
	"grain_wind":1.0, "grain_turbulence":0.5,
	"swirl_pulse":0.25, "swirl_drift":0.5,
	"wake_force":1.0, "wake_curl":1.0, "wake_scale":1.25, "wake_ms":600.0,
}
const MOTION := {
	"spring":20.0, "damping":1.15, "lift":0.2, "spread":0.35,
	"cascade":8.0, "inertia":2.0, "drag_tilt":24.0, "grip":0.3,
	"impact":1.55, "hand_retract_ms":370.0, "return_ms":470.0, "magnet":0.12, "finish":1.5,
}
static var values := SELECTION.merged(MOTION)
