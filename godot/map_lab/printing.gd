extends Node2D

# Only the tabletop and unit counters need dynamic printing.
const L = preload("res://map_lab/layout.gd")
const Config = preload("res://map/config.gd")
const TITLE = preload("res://art/type/Marcellus-Regular.ttf")
const INK := Color("#361c11")
const GOLD := Color("#f5c176")
const BLUE := Color("#124773")
const RED := Color("#9d301e")
const BRASS := Color("#b87c3a")
var role: String
var data: Dictionary
var span: Vector2

static func make(parent: Node, what: String, size: Vector2, info: Dictionary, density: float) -> ViewportTexture:
	return make_sheet(parent, what, size, info, density).get_texture()

static func make_sheet(parent: Node, what: String, size: Vector2, info: Dictionary, density: float) -> SubViewport:
	var sheet := SubViewport.new()
	sheet.size = Vector2i((density * size).round())
	sheet.disable_3d = true
	sheet.transparent_bg = true
	sheet.render_target_update_mode = SubViewport.UPDATE_ONCE
	var ink := new()
	ink.role = what
	ink.span = size
	ink.scale = Vector2(sheet.size) / size
	ink.data = info
	if what in ["board", "mat"]:
		var mask := ShaderMaterial.new()
		mask.shader = Shader.new()
		# Hide the white background at the torn and stitched edges in the renderer.
		mask.shader.code = """
			shader_type canvas_item;
			varying vec4 tint;
			void vertex() { tint = COLOR; }
			void fragment() {
				if (tint.rgb == vec3(1.0)) {
					vec4 src = texture(TEXTURE, UV);
					float white = min(src.r, min(src.g, src.b));
					float edge = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
					float cutoff = mix(0.70, 0.91, smoothstep(0.04, 0.08, edge));
					COLOR.a *= 1.0 - smoothstep(cutoff, cutoff + 0.08, white);
					// The white matte tapers through gray before reaching the
					// torn paper. Keep the warm fibers even where they're bright.
					// Mats use the wide (3:1 or wider) format in surfaces.gd.
					if (TEXTURE_PIXEL_SIZE.y < 3.0 * TEXTURE_PIXEL_SIZE.x) {
						float chroma = max(src.r, max(src.g, src.b)) - white;
						float matte = smoothstep(0.25, 0.45, white) * (1.0 - smoothstep(0.04, 0.15, chroma));
						COLOR.a *= 1.0 - matte * (1.0 - smoothstep(0.09, 0.14, edge));
					}
				}
			}
		"""
		ink.material = mask
	sheet.add_child(ink)
	parent.add_child(sheet)
	return sheet

func _draw() -> void:
	match role:
		"board": _board()
		"mat": draw_texture_rect(data.cloth, Rect2(Vector2.ZERO, span), false)
		"flag": _flag(data.seat)
		"slot":
			var edge := StyleBoxFlat.new()
			edge.draw_center = false
			edge.border_color = Color("#895122d0")
			edge.set_border_width_all(2)
			edge.set_corner_radius_all(5)
			draw_style_box(edge, Rect2(Vector2.ZERO, span))

func _words(value: String, at: Vector2, px: int, color: Color, width: float, font: Font = TITLE) -> void:
	while px > 6 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	var baseline := at + Vector2(-width * 0.5, (font.get_ascent(px) - font.get_descent(px)) * 0.5)
	draw_string(font, baseline, value, HORIZONTAL_ALIGNMENT_CENTER, width + 0.5, px, color)

func _stud(p: Vector2, radius := 4.0) -> void:
	draw_circle(p + Vector2(0, 1), radius + 1, INK, true, -1, true)
	draw_circle(p, radius, BRASS, true, -1, true)
	draw_circle(p - Vector2.ONE * radius * 0.32, radius * 0.48, GOLD, true, -1, true)

func _route(a: Vector2, b: Vector2, bend: float) -> void:
	var control := a.lerp(b, 0.5) + Vector2(bend, 0)
	var count := maxi(3, roundi(a.distance_to(b) / 15))
	for i in count:
		var from := float(i) / count
		var to := (i + 0.56) / count
		draw_line(a.lerp(control, from).lerp(control.lerp(b, from), from),
			a.lerp(control, to).lerp(control.lerp(b, to), to), Color("#673812c9"), 3, true)

func _board() -> void:
	draw_texture_rect(data.paper, Rect2(Vector2(0, -18), span + Vector2(0, 36)), false)
	for index in 2:
		var edge := Vector2(L.FIELD.x * 0.5 + 6, 0)
		_route(L.field(index) + edge, L.field(index + 1) - edge, 0)
	for seat in 2:
		var side := 1 if seat == 0 else -1
		var home := L.base(seat)
		for site in Config.BASE_NEIGHBORS:
			var dx: int = site - 1
			_route(home + Vector2(dx * 300, -side * 67),
				L.field(site) + Vector2(dx * L.FIELD.x * 0.4, side * L.FIELD.y * 0.4), dx * 78)
	_compass(Vector2(147, 443))

func _compass(center: Vector2) -> void:
	var sepia := Color("#663917b0")
	for radius in [37, 41]:
		draw_arc(center, radius, 0, TAU, 64, sepia, 1.1, true)
	for i in 8:
		var v := Vector2.UP.rotated(i * TAU / 8)
		var s := v.orthogonal() * 6
		var tip := center + v * (54 if i % 2 == 0 else 30)
		draw_colored_polygon(PackedVector2Array([center + s, tip, center]), sepia)
		draw_polyline(PackedVector2Array([tip, center - s, center]), sepia, 1.4, true)
		if i % 2 == 0: _words(["N", "E", "S", "W"][i / 2], center + v * 68, 15, INK, 25)
	_stud(center, 4)

func _flag(seat: int) -> void:
	var p := PackedVector2Array([Vector2(6, 8), Vector2(49, 24), Vector2(6, 42)])
	draw_colored_polygon(p, BLUE if seat == 0 else RED)
	draw_polyline(p, INK, 1.6, true)
	draw_line(Vector2(6, 7), Vector2(6, 74), INK, 5)
	draw_line(Vector2(5, 7), Vector2(5, 74), GOLD, 2)
	_stud(Vector2(6, 6), 4.6)
