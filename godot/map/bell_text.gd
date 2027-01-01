extends Control

const TYPE = preload("res://art/type/AlegreyaSans-Bold.ttf")
const Motion = preload("res://game_motion.gd")
const DURATION := 0.30
var _old: Label
var _new: Label
var _progress := 1.0

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_old = _engraving(true)
	_new = _engraving(false)
	resized.connect(_fit)
	set_process(false)

func _engraving(outgoing: bool) -> Label:
	var label := Label.new()
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", TYPE)
	label.add_theme_color_override("font_color", Color("#2a160a"))
	label.add_theme_color_override("font_shadow_color", Color("#ffe6a4e0"))
	label.add_theme_constant_override("shadow_offset_x", 0)
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://map/bell_text.gdshader")
	ink.set_shader_parameter("outgoing", outgoing)
	label.material = ink
	add_child(label)
	return label

func _fit() -> void:
	if size.x <= 0 or size.y <= 0: return
	var unit := minf(size.x / 152.0, size.y / 40.0)
	for label: Label in [_old, _new]:
		var px := maxi(1, roundi(21 * unit))
		while px > 1 and TYPE.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > 116 * unit:
			px -= 1
		label.add_theme_font_size_override("font_size", px)
		label.add_theme_constant_override("shadow_offset_y", maxi(1, roundi(unit)))
		label.size = size
		label.material.set_shader_parameter("span", size)

func set_words(words: String) -> void:
	if words == _new.text: return
	# The command changes immediately. Only its engraving animates.
	if _progress >= 0.5: _old.text = _new.text
	_new.text = words
	_fit()
	# An idle plate starts at the reforming half of the transition.
	_progress = 0.43 if _old.text.is_empty() else 0.0
	if Motion.skip_visuals() or _old.text == words: _progress = 1.0
	_process(0.0)

func _process(delta: float) -> void:
	_progress = minf(1.0, _progress + delta / DURATION)
	_old.visible = _progress < 1.0
	_old.material.set_shader_parameter("progress", _progress)
	_new.material.set_shader_parameter("progress", _progress)
	set_process(_progress < 1.0)
	queue_redraw()

# A short drift links the two masks while the original letters are gone.
func _draw() -> void:
	if _progress >= 1.0: return
	var unit := minf(size.x / 152.0, size.y / 40.0)
	var envelope := smoothstep(0.13, 0.45, _progress) * (1.0 - smoothstep(0.50, 0.88, _progress))
	for i in 88:
		var along := fposmod(i * 0.618, 1.0) - 0.5
		var t := _progress - along * 0.14
		var point := Vector2(92.0 * along + (t - 0.5) * 16.0, 6.0 * sin(i * 3.7 + t * 5.0))
		point.y -= 5.0 * sin(PI * t) * cos(8.0 * along + i * 0.7)
		var grain := Color("#ffe5a4") if i % 3 else Color("#573008")
		grain.a = envelope * 0.86
		draw_circle(size * 0.5 + unit * point, unit * 0.72, grain, true, -1.0, true)
