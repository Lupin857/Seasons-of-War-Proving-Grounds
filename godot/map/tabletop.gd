extends RefCounted

# The tabletop only supplies geometry and scenery. MapScreen owns all input,
# the inspector, the AI, game commands, transitions and the physical cards.
const Bowl = preload("res://map/water_bowl.gd")
const Hud = preload("res://game_hud_style.gd")
const L = preload("res://map_lab/layout.gd")
const Ink = preload("res://map_lab/printing.gd")
const Surfaces = preload("res://map_lab/surfaces.gd")
var materials := Surfaces.new()
var cam: Camera3D
var origin: Vector3
var span: Vector2
var card_size: Vector2
var blank_slot: Texture2D
var sheet: SubViewport
var paper_scale := Vector2.ONE
var flags := {}
var bowls := {}
var bowl_areas := {}
var latest_support := {}
var order_corners := [1, 1, 1]
var rugs: Array[Texture2D] = []
# Median matte insets in the blue and red cloth prints (left, top, right, bottom).
const RUG_INSETS := [Vector4(5,8,5,11), Vector4(8,2,13,1)]
var rug_corners: Array[PackedVector3Array] = []
var base_shift := Vector2.ZERO
var field_y := 0.0
# An eight-degree fan extends about 0.045 card heights past a square slot.
# Keep a narrow strip of parchment on both sides of that outermost corner.
const ROW_PITCH := 1.10
const FAN_CLEARANCE := 0.59
var layers := {}
var shadows := {}
var relief_meshes := {}
var inks := {}

func _init():
	materials.restore()

func point(at: Vector2) -> Vector2:
	var v := span * (at / L.SIZE - Vector2.ONE * 0.5)
	var pixel := cam.unproject_position(origin + Vector3(v.x, 0, v.y))
	# Keep supports, piles and orders with their rug as the camera moves.
	for seat in 2:
		if absf(at.y - L.base(seat).y) < L.MAT.y * 0.5:
			pixel.y += base_shift[seat]
	return pixel

func rect(at: Vector2, extent: Vector2) -> Rect2:
	# Measure each axis through the center. A projected diagonal changes width
	# depending on which side of the board the rectangle is on.
	var across := Vector2(extent.x * 0.5, 0)
	var along := Vector2(0, extent.y * 0.5)
	var width := point(at + across).x - point(at - across).x
	var height := point(at + along).y - point(at - along).y
	return L.rect(point(at), Vector2(width, height))

func begin(screen) -> void:
	bowls.clear()
	bowl_areas.clear()
	cam = screen.table.cam
	# One formation can occupy a field. Anchor the top opposite it. An
	# unoccupied neighbor leaves space to continue the same fan direction.
	for site in 3:
		var owner: int = screen.rules.control(site)
		if owner < 0 and site > 0: order_corners[site] = order_corners[site - 1]
		else: order_corners[site] = -1 if owner == 0 else 1
	var viewport: Vector2 = screen.rendered_size
	# Align the visible parchment edges with the viewport, allowing for the
	# irregular border and the perspective difference between near and far.
	var scale_factor := minf(viewport.x * 1.01 / L.SIZE.x, viewport.y / (L.SIZE.y - 48.0))
	var center := viewport * 0.5
	var top: Vector3 = screen.table._project(Vector2(center.x, 0), L.PAPER_Y)
	var bottom: Vector3 = screen.table._project(Vector2(center.x, viewport.y), L.PAPER_Y)
	var plane: Dictionary = screen.board.plane_rect(L.rect(center, L.SIZE * scale_factor), L.PAPER_Y)
	origin = (top + bottom) * 0.5
	span = Vector2(plane.span.x, (bottom.z - top.z) * L.SIZE.y / (L.SIZE.y - 48.0))
	# Match the old centre-row height at the default camera angle.
	card_size = L.UNIT * scale_factor * 0.92
	var half_mat := card_size.y * L.MAT.y / L.UNIT.y * 0.5
	base_shift = Vector2.ZERO
	var lower := point(L.base(0)).y
	var upper := point(L.base(1)).y
	# Project one row for each seat even on empty sites, so the board does
	# not jump when an army arrives. At steep angles the far row is squeezed
	# first. Move the battlefield and its orders just enough to fit the fan.
	var edge := viewport.y * 0.012
	var row_space := (ROW_PITCH + FAN_CLEARANCE) * card_size.y + half_mat
	field_y = clampf(point(L.field(1)).y, edge + half_mat + row_space, viewport.y - edge - half_mat - row_space)
	base_shift.x = maxf(field_y + row_space, maxf(lower, viewport.y * 0.92 - half_mat)) - lower
	base_shift.y = minf(field_y - row_space, maxf(upper, edge + half_mat)) - upper
	screen.board.shadow_plane.material.set_shader_parameter("light_ray", -screen.table.sun.global_basis.z)
	screen.board.stock_footprint = card_size
	if not blank_slot: blank_slot = Ink.make(screen.board, "slot", L.UNIT, {}, 2.0)
	# Preserve the parchment width while fitting both rugs to the prints.
	paper_scale = Vector2(1, span.x * L.SIZE.y / (span.y * L.SIZE.x))
	if not sheet:
		sheet = Ink.make_sheet(screen.board, "board", L.SIZE, {"paper":materials.paper}, 1.5)
		for cloth in [materials.cloth, materials.rival_cloth]:
			rugs.append(Ink.make(screen.board, "mat", L.MAT, {"cloth":cloth}, 3.25))
	_surface(screen, Vector3.ZERO, Vector2(56,34), materials.wood, 0)
	_surface(screen, origin, span, sheet.get_texture(), 1)
	var mat_size := span * L.MAT * paper_scale / L.SIZE
	rug_corners.clear()
	for seat in 2:
		var mat_center: Vector3 = screen.table._project(point(L.base(seat)), L.PAPER_Y + L.MAT_THICKNESS)
		mat_size.y = screen.board.stock_size(mat_center).y * L.MAT.y / L.UNIT.y
		_surface(screen, mat_center, mat_size, rugs[seat], 2)
		# Keep the visible fabric footprint in world space. A bounding screen
		# rectangle loses the taper between the near and far ends of the rug.
		var inset: Vector4 = RUG_INSETS[seat]
		var texel := mat_size / Vector2(2448,496)
		var start := -mat_size * 0.5 + Vector2(inset.x,inset.y) * texel
		var end := mat_size * 0.5 - Vector2(inset.z,inset.w) * texel
		var corners := PackedVector3Array()
		for v in [start, Vector2(end.x,start.y), end, Vector2(start.x,end.y)]:
			corners.append(mat_center + Vector3(v.x,0,v.y))
		rug_corners.append(corners)
	screen.card_height = L.UNIT.y * scale_factor
	for i in 5:
		var r := L.location(i)
		var size := card_size * (Vector2(2,1) if i < 3 else L.MAT / L.UNIT)
		if i >= 3: size.x = rect(r.get_center(), r.size * paper_scale).size.x
		var at := point(r.get_center())
		if i < 3: at.y = field_y
		screen.location_rects[i] = L.rect(at, size)

# Each layer receives the same sun, with independent texture relief and finish.
func _surface(screen, at: Vector3, size: Vector2, texture: Texture2D, kind: int) -> void:
	if not layers.has(texture):
		var surface := ShaderMaterial.new()
		surface.shader = preload("res://map/table_surface.gdshader")
		surface.set_shader_parameter("surface_art", texture)
		surface.set_shader_parameter("kind", kind)
		surface.set_shader_parameter("tint", Color("#cec3b8") if kind == 0 else Color("#c7bfae"))
		layers[texture] = surface
	var plane: MeshInstance3D = screen.table._plane(screen.board.root, at, size, layers[texture])
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if kind == 0: return
	# Reuse each surface's subdivided patch across refreshes. The surface
	# shader displaces only the free margins, leaving card contact heights intact.
	if not relief_meshes.has(texture) or relief_meshes[texture].size != size:
		var patch := PlaneMesh.new()
		patch.size = size
		patch.subdivide_width = 175 if kind == 1 else 95
		patch.subdivide_depth = 107 if kind == 1 else 79
		relief_meshes[texture] = patch
	plane.mesh = relief_meshes[texture]
	plane.extra_cull_margin = 0.24
	layers[texture].set_shader_parameter("span", size)
	if not shadows.has(texture):
		var shadow := ShaderMaterial.new()
		shadow.shader = preload("res://map/surface_shadow.gdshader")
		shadow.set_shader_parameter("cutout", texture)
		shadow.set_shader_parameter("paper", kind == 1)
		shadows[texture] = shadow
	var ink: ShaderMaterial = shadows[texture]
	var ray: Vector3 = -screen.table.sun.global_basis.z
	ink.set_shader_parameter("direction", Vector2(ray.x, ray.z) / maxf(-ray.y, 0.25))
	ink.set_shader_parameter("span", size)
	var receiver := Vector3(at.x, 0.002 if kind == 1 else L.PAPER_Y + 0.002, at.z)
	var shade: MeshInstance3D = screen.table._plane(screen.board.root, receiver, size + Vector2.ONE * 0.48, ink)
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _flat(screen, at: Vector3, size: Vector2, texture: Texture2D) -> void:
	if not inks.has(texture):
		var ink := StandardMaterial3D.new()
		ink.albedo_texture = texture
		ink.albedo_color = Color("#c7bfae")
		ink.roughness = 1
		ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		ink.alpha_scissor_threshold = 0.4
		inks[texture] = ink
	var plane: MeshInstance3D = screen.table._plane(screen.board.root, at, size, inks[texture])
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func card_rect(at: Vector2) -> Rect2:
	# A nominal input rectangle. MapBoard builds the actual mesh in world units.
	return L.rect(point(at), card_size)

func group_area(site: int, seat: int) -> Rect2:
	var at := point(L.army(seat, site, 0, 1))
	at.y = _army_y(seat, 0)
	return L.rect(at, Vector2(card_size.x * 3.5, card_size.y))

func _army_y(seat: int, index: int) -> float:
	var y := field_y + (1 if seat == 0 else -1) * card_size.y * ROW_PITCH
	# MapBoard anchors slots on paper before lifting each card. Project the
	# desired face centre back down so higher layers keep the same baseline.
	var ray := cam.project_ray_normal(Vector2(0, y))
	var eye := cam.global_position
	var at := eye + ray * ((L.layer(index) + L.TileStock.FACE_Y - eye.y) / ray.y)
	at.y = L.PAPER_Y
	return cam.unproject_position(at).y

func stack(site: int, depth: int) -> Rect2:
	if site >= 3: return card_rect(L.stack(site, depth))
	var corner: int = order_corners[site]
	var lane: int = order_corners[site + 1] if site < 2 else corner
	var slot := card_rect(L.stack(site, depth, corner, lane))
	slot.position.y += field_y - point(L.field(site)).y
	return slot

func stack_angle(site: int, depth: int) -> float:
	return L.stack_angle(site, depth, order_corners[site] if site < 3 else 1)

func flag(screen, site: int, seat: int, count: int) -> void:
	var key := seat
	var size := Vector2(50,76)
	if not flags.has(key):
		flags[key] = Ink.make(screen.board, "flag", size, {"seat":seat}, 2.0)
	var last := L.army(seat, site, count - 1, count)
	# With opposing formations a long fan crosses back toward this flag.
	var clearance := 4.0
	if site < 2 and order_corners[site] != order_corners[site + 1]:
		clearance += (1 if seat == 0 else -1) * maxf(0, screen.rules.state.board.stacks[site].size() - 5) * 14
	var pt := point(last + Vector2(98,clearance))
	pt.y += _army_y(seat,0) - point(last).y
	_flat(screen, screen.table._project(pt, L.PAPER_Y + 0.002), span * size / L.SIZE, flags[key])

func base(screen, seat: int) -> void:
	var player: Dictionary = screen.rules.state.players[seat]
	for fresh in [false, true]:
		if fresh and not screen.rules.at(seat, seat + 3).is_empty(): continue
		if not fresh and not player.recover.is_empty(): continue
		var at := L.pile(seat, fresh)
		var center: Vector3 = screen.table._project(point(at), L.PAPER_Y)
		center.y += 0.002
		_flat(screen, center, screen.board.stock_size(center), blank_slot)
		var zone := Control.new()
		screen._at_rect(screen.content, zone, card_rect(at))
		zone.tooltip_text = "Fresh units" if fresh else "Defeated units"
		zone.accessibility_name = zone.tooltip_text
		zone.mouse_filter = Control.MOUSE_FILTER_PASS
	# Equal offsets from the two screen edges, independent of camera perspective.
	var viewport: Vector2 = screen.rendered_size
	var unit := minf(viewport.x / L.SIZE.x, viewport.y / L.SIZE.y)
	var bowl_center := Vector2(viewport.x * 0.5 + 535 * unit, viewport.y * (740.0 if seat == 0 else 160.0) / L.SIZE.y)
	var bowl_rect := L.rect(bowl_center, Vector2.ONE * 98 * unit)
	bowl_areas[seat] = bowl_rect
	var plane: Dictionary = screen.board.plane_rect(bowl_rect, L.PAPER_Y)
	var bowl := Bowl.make(plane.span.x, player.water)
	screen.board.root.add_child(bowl)
	bowl.position = plane.origin
	bowls[seat] = bowl
	# A small count on the lip stays exact even above the physical token cap.
	var badge: Button = screen._plate_button(screen.content, str(player.water), bowl_rect, screen._holdings.bind(seat))
	badge.tooltip_text = "Water / Holdings"
	badge.accessibility_name = "Water and holdings"
	badge.flat = true
	for state in ["normal","hover","pressed","hover_pressed","focus","disabled"]:
		badge.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	badge.add_theme_font_size_override("font_size", clampi(roundi(19 * unit), 14, 23))
	badge.add_theme_color_override("font_outline_color", Color("#241308"))
	badge.add_theme_constant_override("outline_size", 6)
	var padding := StyleBoxEmpty.new()
	padding.content_margin_top = bowl_rect.size.y * 0.64
	for state in ["normal","hover","pressed","hover_pressed"]:
		badge.add_theme_stylebox_override(state, padding)
	screen.base_badges[seat] = badge
	if screen.rules.state.phase in ["shop","draft"]:
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	latest_support.erase(seat)
	for i in player.support.size():
		var card: Dictionary = screen.rules.state.cards[player.support[i]]
		var area := card_rect(L.support(seat,i,player.support.size()))
		var mesh = screen.board.place_card(area,card.art,L.CONTACT_Y + L.MAT_THICKNESS)
		latest_support[seat] = {"mesh":mesh,"rect":area,"height":mesh.position.y}
		var hit = screen._physical_hit(screen.content, area, mesh, func(): pass)
		hit.accessibility_name = card.name
		screen.hover_preview.register(hit, mesh, screen.UNIT_RATIO)
		screen._hover_card(hit, mesh)
		screen._location_receiver(hit, seat+3)

func slots(site: int, seat: int, count: int, ready: int) -> Array:
	var result := []
	for i in count:
		var at := L.army(seat,site,i,count) if site < 3 else L.pile(seat, i < ready)
		if site >= 3:
			var layer := i if i < ready else i - ready
			at += Vector2(1.4, -2.8 if seat == 0 else 2.8) * layer
		var slot := card_rect(at)
		if site < 3:
			slot.position.y = _army_y(seat, i) - card_size.y * 0.5
		result.append(slot)
	return result
