extends RefCounted
## Visual timing only. Decisions, drag input and manual battle steps keep their normal timing.
const SETTINGS := "user://motion.cfg"
static var reduced := false
# The lab owns this isolated override. The game uses its regular values when it is empty.
static var preview: Dictionary = {}

static func duration(key: String, fallback: float) -> float:
	return float(preview.get(key,fallback))

static func enabled(key: String, fallback := true) -> bool:
	return bool(preview.get(key,fallback))

static func skip_visuals() -> bool:
	return not enabled("animations",not reduced)


static func load_preference() -> void:
	var settings := ConfigFile.new()
	if settings.load(SETTINGS)==OK and settings.has_section_key("display","reduce_motion"):
		reduced=bool(settings.get_value("display","reduce_motion"))
	elif OS.has_feature("web"):
		reduced=bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches",true))

static func set_reduced(enabled: bool) -> void:
	reduced=enabled
	var settings := ConfigFile.new()
	settings.set_value("display","reduce_motion",enabled)
	settings.save(SETTINGS)

static func tween(node: Node) -> Tween:
	var motion := node.create_tween()
	if skip_visuals(): motion.set_speed_scale(10000.0)
	return motion
static func rejection_offset(progress: float) -> float:
	return sin(progress * TAU * 2.5) * (1.0 - progress)

static func deal_delay(index: int, count: int, spread: float) -> float:
	var remaining := 1.0 - float(index) / maxi(1, count - 1)
	return spread * (1.0 - remaining * remaining)
