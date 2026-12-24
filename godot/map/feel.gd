extends RefCounted

# Presentation settings shared by table meshes, hand controllers and F6.
const SELECTION := {
	"rim_px":1.7, "glow":1.05, "density_fx":3.0, "grain_size":0.55,
	"grain_speed":1.0, "grain_life":2.0, "glint_speed":1.15,
	"hover_gain":1.5, "burst":1.0,
}
const MOTION := {
	"spring":32.0, "damping":0.97, "lift":0.085, "spread":0.4,
	"cascade":8.0, "inertia":1.0, "drag_tilt":12.0, "grip":0.3,
	"impact":1.0, "return_ms":245.0, "magnet":0.12, "finish":1.5,
}
static var values := SELECTION.merged(MOTION)
