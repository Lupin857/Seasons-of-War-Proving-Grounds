extends Node2D

# Only the tabletop and unit counters need dynamic printing.
const L = preload("res://map_lab/layout.gd")
const Config = preload("res://map/config.gd")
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
	# Only legacy dropped prints need a white key. Native assets carry alpha.
	if (what == "board" and info.paper is ImageTexture) or (what == "mat" and info.cloth is ImageTexture):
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
		"mat":
			draw_texture_rect(data.cloth, Rect2(Vector2.ZERO, span), false)
			_embroider_mat()
		"flag": _flag(data.seat)
		"slot":
			var edge := StyleBoxFlat.new()
			edge.draw_center = false
			edge.border_color = Color("#895122d0")
			edge.set_border_width_all(2)
			edge.set_corner_radius_all(5)
			draw_style_box(edge, Rect2(Vector2.ZERO, span))

# Baked thread masks from the helmet, blade and tent on the fronts of
# dec22/000, 127 and 090. Both seats share one transparent atlas.
const MAT_SYMBOLS := preload("res://art/map/mat_symbols.png")
enum Symbol { UNIT, GEAR, SUPPORT }

func _embroider_mat() -> void:
	# Map card coordinates to the woven field, excluding transparent fringe.
	var corner := L.location(3).position
	var portrait := L.UNIT - Vector2(2, 6)
	var sideways := Vector2(L.UNIT.y, L.UNIT.x) - Vector2.ONE * 2
	_stitched_frame(L.pile(0, false) - corner, sideways, Symbol.UNIT, PI * 0.5)
	_stitched_frame(L.pile(0, true) - corner, portrait, Symbol.UNIT)
	_stitched_frame(Vector2(L.GEAR_X, L.base(0).y) - corner, portrait, Symbol.GEAR)
	var left := L.support(0, 0, Config.CAP)
	var right := L.support(0, Config.CAP - 1, Config.CAP)
	_stitched_frame((left + right) * 0.5 - corner, Vector2(right.x - left.x + L.UNIT.x + 2, portrait.y), Symbol.SUPPORT)

# Sampled at the 18th, 44th, 70th and 91st percentiles of warm thread
# pixels across the top and bottom bindings of each 3072 x 622 print.
const THREADS := [
	[Color("#987b67"), Color("#b89d87"), Color("#d8c3af"), Color("#f5e8d8")],
	[Color("#ab714b"), Color("#bc875d"), Color("#d09f73"), Color("#e6be90")]
]
# Alpha edge samples every 122 source pixels, from x = 72. Follow the
# original binding at both ends without distorting the card placement.
const SELVAGE := [
	[[30,27,29,27,21,24,25,28,29,33,29,24,27,29,30,34,25,29,28,25,23,22,22,24,27],
	 [27,27,24,24,28,30,25,26,28,30,25,28,29,26,26,24,26,26,26,26,32,25,19,21,22]],
	[[9,9,13,10,13,11,16,14,13,12,10,12,12,11,12,13,11,11,11,11,11,8,7,8,13],
	 [16,15,10,13,14,13,13,11,15,15,11,12,16,15,18,14,14,16,15,12,16,17,13,11,14]]
]

func set_stitches(width: float, length: float, pigment: float) -> void:
	var options := Vector3(width,length,pigment)
	if data.get("stitch") == options: return
	data.stitch = options
	get_viewport().render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()

func _contour(pos: Vector2) -> Vector2:
	if not data.has("inset"): return pos
	var inset: Vector4 = data.inset
	var ratio := clampf((pos.x*3072.0/span.x-72.0)/122.0,0,23.999)
	var index := floori(ratio)
	var offset := Vector2.ZERO
	for edge in 2:
		var samples: Array = SELVAGE[int(data.rival)][edge]
		var depth := lerpf(samples[index],samples[index+1],ratio-index)
		offset[edge] = depth-inset.y if edge==0 else inset.w-depth
	# Follow the binding closely at the hem. Keep the card centres aligned
	# with their slots where the cloth lies flat.
	var edge_weight := smoothstep(.22,.90,absf(pos.y/span.y-.5)*2.0)
	return pos + Vector2.DOWN*lerpf(offset.x,offset.y,pos.y/span.y)*span.y/622.0*edge_weight

func _thread(a: Vector2, b: Vector2, dye: Color, width := 1.0) -> void:
	var options: Vector3 = data.get("stitch",Vector3.ONE)
	var palette: Array = THREADS[int(data.get("rival",false))]
	width *= options.x
	var lift := Vector2(.15,.25)*options.x
	a = _contour(a)
	b = _contour(b)
	draw_line(a+lift,b+lift,Color("#1e0b0d74"),width+.26,true)
	draw_line(a,b,dye*Color(options.z,options.z,options.z,.90),width,true)
	draw_line(a-lift*.53,b-lift*.53,Color(palette[3],.28*options.z),width*.32,true)

func _stitch(a: Vector2, b: Vector2, normal: Vector2, madder: bool) -> void:
	var pitch := 5.9 if madder else 8.3
	var count := maxi(1,roundi(a.distance_to(b)/pitch))
	var along := a.direction_to(b)
	var palette: Array = THREADS[int(madder)]
	for i in count:
		var seed := a.x*.41 + a.y*.19 + i*7.83
		var p := a.lerp(b,float(i)/count) + normal*.28*sin(seed)
		var q := a.lerp(b,float(i+1)/count) + normal*.28*sin(seed+7.83)
		var mid := p.lerp(q,.5+.055*cos(seed))
		var dye: Color = palette[0].lerp(palette[2],.5+.46*sin(seed*3.74))
		if madder:
			# Narrow chevrons like the crimson rug's original selvage.
			var tip := mid + normal*(3.1+.37*cos(seed))
			_thread(p,tip,dye,.91)
			_thread(tip,q,dye.darkened(.12),.83)
		else:
			# A fine running stitch caught by a short, angled binding loop.
			_thread(p,q-along*.6,dye,.72)
			var knot := mid+normal*(2.1+.32*cos(seed))
			_thread(mid-normal*.8-along*.83,knot,dye.darkened(.13),1.06)
			_thread(knot,mid+along*.74,dye.lightened(.08),.82)

func _stitched_frame(center: Vector2, size: Vector2, symbol: Symbol, turn := 0.0) -> void:
	var madder: bool = data.get("rival",false)
	var inset: Vector4 = data.get("inset",Vector4.ZERO)
	var texel: Vector2 = span / data.cloth.get_size()
	var start := texel * Vector2(inset.x,inset.y)
	var fit := (span-start-texel*Vector2(inset.z,inset.w)) / span
	center = start+center*fit
	var options: Vector3 = data.get("stitch",Vector3.ONE)
	var half := (size*.5 - Vector2(5,1))*fit
	for side in [-1,1]:
		for end in [-1,1]:
			var corner := center + half*Vector2(end,side)
			var along := Vector2.RIGHT*(-float(end))
			var across := Vector2.DOWN*(-float(side))
			_stitch(corner,corner+along*minf(half.x*.86,25.0*options.y),across,madder)
			_stitch(corner,corner+across*minf(half.y*.8,21.0*options.y),along,madder)
	var source := Rect2(symbol * 150, 0, 150, 150)
	var mark := L.rect(Vector2.ZERO, Vector2.ONE * 85)
	var palette: Array = THREADS[int(madder)]
	draw_set_transform(_contour(center), turn)
	draw_texture_rect_region(MAT_SYMBOLS, Rect2(mark.position + Vector2(.72,1.12),mark.size),source,Color("#1a0d0abe"))
	draw_texture_rect_region(MAT_SYMBOLS, Rect2(mark.position - Vector2(.35,.58),mark.size),source,Color(palette[3],.64))
	# Vary thread shade without shifting individual strips out of register.
	for i in 75:
		var sample_area := Rect2(source.position + Vector2(0,2*i),Vector2(150,2))
		var strip := Rect2(mark.position + Vector2(0,85.0*i/75.0),Vector2(85,85.0/75.0))
		var dye: Color = palette[1].lerp(palette[3],.36+.25*cos(i*1.77+center.x))
		draw_texture_rect_region(MAT_SYMBOLS,strip,sample_area,dye*Color(options.z,options.z,options.z))
	draw_set_transform(Vector2.ZERO)


func _stud(p: Vector2, radius := 4.0) -> void:
	draw_circle(p + Vector2(0, 1), radius + 1, INK, true, -1, true)
	draw_circle(p, radius, BRASS, true, -1, true)
	draw_circle(p - Vector2.ONE * radius * 0.32, radius * 0.48, GOLD, true, -1, true)

const TERRAIN := preload("res://art/map/table/desert-ink.png")
const CORNERS := preload("res://art/map/table/cartouche.png")

# The print follows the projected placements, including cameras where the
# two bases sit at different distances from the edge. Bake only on a change.
func set_map_layout(areas: Array[Rect2], strengths: Vector2, road := Vector3.ONE, rose_center := Vector2(1500,450)) -> void:
	if data.get("areas", []) == areas and data.get("ink") == strengths and data.get("road") == road and data.get("rose_center") == rose_center: return
	data.rose_center = rose_center
	data.areas = areas
	data.ink = strengths
	data.road = road
	get_viewport().render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()

func _corners(area: Rect2, site: int) -> void:
	var extent := 76.0 if site >= 3 else 62.0
	for i in 4:
		var sign_xy := Vector2(1 if i % 2 == 0 else -1, 1 if i < 2 else -1)
		var center := area.get_center() - sign_xy * (area.size * 0.5 - Vector2.ONE * extent * (28.0/76.0))
		var src := Rect2(Vector2(site,i)*256,Vector2.ONE*256)
		draw_texture_rect_region(CORNERS,L.rect(center,Vector2.ONE*extent),src,Color(1,1,1,data.ink.y))

func _route(a: Vector2, b: Vector2, bend: float, seed_id: int) -> void:
	# Local seed keeps the ink identical through redraws and leaves match RNG alone.
	var rng := RandomNumberGenerator.new()
	rng.seed = 507 + seed_id
	var length := a.distance_to(b)
	var normal := a.direction_to(b).orthogonal()
	var c := a.lerp(b,0.32) + normal*bend
	var d := a.lerp(b,0.72) - normal*bend*0.54
	var road: Vector3 = data.road
	var samples := maxi(3,ceili(length/3.2))
	var prev := [a-normal*2.2*road.y,a+normal*2.2*road.y]
	for i in range(1,samples+1):
		var t := float(i)/samples
		var point := a.bezier_interpolate(c,d,b,t)
		var across := a.bezier_derivative(c,d,b,t).normalized().orthogonal()
		var gap := (2.2+.18*sin(t*19+seed_id)+rng.randf_range(-.08,.08))*road.y
		# Ink thins across the three vertical creases and the horizontal fold.
		var delta := (point/span - Vector2(.5,.5)).abs()
		var fold := minf(absf(delta.x-.25)*span.x,minf(delta.x*span.x,delta.y*span.y))
		var wear := 1.0-.38*road.z*(1.0-smoothstep(.2,6.0,fold))
		for side in 2:
			var next := point+across*(gap*(side*2-1)+rng.randf_range(-.17,.17))
			var opacity: float = rng.randf_range(.49,.76)*data.ink.y*wear
			if rng.randf() < .05*road.z: opacity *= .28
			var width := rng.randf_range(.91,1.32)*road.x
			draw_line(prev[side],next,Color("#673e22",opacity),width,true)
			prev[side] = next

func _terrain() -> void:
	# Move the original engraving from the score track to the bell foot.
	var rose := Rect2(78,356,184,181)
	var tint := Color(1,1,1,data.ink.x)
	var scale_px := TERRAIN.get_size()/span
	for part in [Rect2(0,0,span.x,rose.position.y),
			Rect2(0,rose.end.y,span.x,span.y-rose.end.y),
			Rect2(0,rose.position.y,rose.position.x,rose.size.y),
			Rect2(rose.end.x,rose.position.y,span.x-rose.end.x,rose.size.y)]:
		draw_texture_rect_region(TERRAIN,part,Rect2(part.position*scale_px,part.size*scale_px),tint)
	draw_texture_rect_region(TERRAIN,L.rect(data.rose_center,rose.size*.71),
			Rect2(rose.position*scale_px,rose.size*scale_px),tint)

func _board() -> void:
	draw_texture_rect(data.paper,Rect2(Vector2.ZERO,span),false)
	if not data.has("areas"): return
	_terrain()
	var areas: Array[Rect2] = data.areas
	for site in 5: _corners(areas[site],site)
	for site in 2:
		var left := areas[site]
		var right := areas[site+1]
		_route(Vector2(left.end.x+5,left.get_center().y),Vector2(right.position.x-5,right.get_center().y),6,site)
	for seat in 2:
		var side := 1 if seat == 0 else -1
		var base := areas[seat+3]
		for site in Config.BASE_NEIGHBORS:
			var dir: int = site-1
			var field := areas[site]
			var a := base.get_center()+Vector2(dir*.12,-side*.43)*base.size
			var b := field.get_center()+Vector2(dir*.13,side*.5)*field.size
			_route(a,b,side*dir*(37 if seat == 0 else 27),2+site+seat*3)

func _flag(seat: int) -> void:
	var p := PackedVector2Array([Vector2(6, 8), Vector2(49, 24), Vector2(6, 42)])
	draw_colored_polygon(p, BLUE if seat == 0 else RED)
	draw_polyline(p, INK, 1.6, true)
	draw_line(Vector2(6, 7), Vector2(6, 74), INK, 5)
	draw_line(Vector2(5, 7), Vector2(5, 74), GOLD, 2)
	_stud(Vector2(6, 6), 4.6)
