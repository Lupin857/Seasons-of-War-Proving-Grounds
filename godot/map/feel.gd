extends RefCounted

# Presentation settings shared by table meshes, hand controllers and F6.
const SELECTION := {
	"rim_px":1.4, "glow":1.0, "density_fx":1.0, "grain_size":1.0,
	"grain_speed":1.0, "grain_life":0.7, "glint_speed":1.0,
	"hover_gain":1.5, "burst":1.0,
}
const MOTION := {
	"spring":32.0, "damping":0.82, "lift":0.085, "spread":0.4,
	"cascade":8.0, "inertia":1.0, "drag_tilt":6.0, "grip":0.3,
	"impact":1.0, "return_ms":245.0, "magnet":0.12, "finish":1.0,
}
static var values := SELECTION.merged(MOTION)
