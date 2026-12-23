extends RefCounted

# The tabletop only supplies geometry and scenery. MapScreen owns all input,
# the inspector, the AI, game commands, transitions and the physical cards.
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
var surface: Texture2D
var flags := {}
var wood := StandardMaterial3D.new()
var inks := {}

func _init():
	materials.restore()

func point(at: Vector2) -> Vector2:
	var v := span * (at / L.SIZE - Vector2.ONE * 0.5)
	return cam.unproject_position(origin + Vector3(v.x, 0, v.y))

func rect(at: Vector2, extent: Vector2) -> Rect2:
	# Measure each axis through the center. A projected diagonal changes width
	# depending on which side of the board the rectangle is on.
	var across := Vector2(extent.x * 0.5, 0)
	var along := Vector2(0, extent.y * 0.5)
	var width := point(at + across).x - point(at - across).x
	var height := point(at + along).y - point(at - along).y
	return L.rect(point(at), Vector2(width, height))

func begin(screen) -> void:
	cam = screen.table.cam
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
	card_size = L.UNIT * scale_factor
	screen.board.stock_span = L.UNIT * (span.x / L.SIZE.x)
	screen.board.stock_footprint = card_size
	if not blank_slot: blank_slot = Ink.make(screen.board, "slot", L.UNIT, {}, 2.0)
	if not surface:
		surface = Ink.make(screen.board, "board", L.SIZE, {"paper":materials.paper, "mats":[materials.cloth, materials.rival_cloth]}, 1.5)
	wood.albedo_texture = materials.wood
	wood.albedo_color = Color("#cec3b8")
	wood.uv1_scale = Vector3(5,3,1)
	wood.roughness = 1
	screen.table._plane(screen.board.root, Vector3.ZERO, Vector2(56,34), wood)
	_flat(screen, origin, span, surface)
	screen.card_height = card_size.y
	for i in 5:
		var r := L.location(i)
		screen.location_rects[i] = rect(r.get_center(), r.size)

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
	return L.rect(point(L.army(seat, site, 0, 1)), Vector2(card_size.x * 3.5, card_size.y))

func stack(site: int, depth: int) -> Rect2:
	return card_rect(L.stack(site, depth))

func highlight_order(screen, mesh: MeshInstance3D) -> void:
	# Fit the rim to the actual top card, including its perspective and depth.
	var quad: PackedVector2Array = screen.table._face_quad(mesh.global_transform)
	var edge := Line2D.new()
	edge.points = quad
	edge.closed = true
	edge.antialiased = true
	edge.width = 2.5
	edge.default_color = Hud.BRASS
	screen.content.add_child(edge)

func flag(screen, site: int, seat: int, count: int) -> void:
	var key := seat
	var size := Vector2(50,76)
	if not flags.has(key):
		flags[key] = Ink.make(screen.board, "flag", size, {"seat":seat}, 2.0)
	var last := L.army(seat, site, count - 1, count)
	var pt := point(last + Vector2(83,4))
	_flat(screen, screen.table._project(pt, L.PAPER_Y + 0.002), span * size / L.SIZE, flags[key])

func base(screen, seat: int) -> void:
	var player: Dictionary = screen.rules.state.players[seat]
	for fresh in [false, true]:
		if fresh and not screen.rules.at(seat, seat + 3).is_empty(): continue
		if not fresh and not player.recover.is_empty(): continue
		var at := L.pile(seat, fresh)
		var center: Vector3 = screen.table._project(point(at), L.PAPER_Y)
		center.y += 0.002
		_flat(screen, center, screen.board.stock_span, blank_slot)
		var zone := Control.new()
		screen._at_rect(screen.content, zone, card_rect(at))
		zone.tooltip_text = "Fresh units" if fresh else "Defeated units"
		zone.accessibility_name = zone.tooltip_text
		zone.mouse_filter = Control.MOUSE_FILTER_PASS
	var home := L.base(seat)
	var water := rect(home + Vector2(-204, 0), Vector2(106, 55))
	var badge: Button = screen._plate_button(screen.content, str(player.water), water, screen._location_click.bind(seat+3))
	badge.flat = true
	badge.tooltip_text = "Water"
	badge.accessibility_name = "Water"
	Hud.icon(badge, "water")
	badge.add_theme_constant_override("icon_max_width", 22)
	badge.add_theme_font_size_override("font_size", 20)
	screen.base_badges[seat] = badge
	screen._location_receiver(badge, seat+3)
	var holdings: Button = screen._plate_button(screen.content, "", rect(home + Vector2(-119, 0), Vector2(56, 55)), screen._holdings.bind(seat))
	holdings.flat = true
	holdings.tooltip_text = "Holdings"
	holdings.accessibility_name = "Holdings"
	Hud.icon(holdings, "holdings")
	holdings.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	holdings.add_theme_constant_override("icon_max_width", 23)
	screen._location_receiver(holdings, seat+3)
	for i in player.support.size():
		var card: Dictionary = screen.rules.state.cards[player.support[i]]
		var area := card_rect(L.support(seat,i,player.support.size()))
		var mesh = screen.board.place_card(area,card.art,L.CONTACT_Y)
		var hit = screen._physical_hit(screen.content, area, mesh, screen._open_inspector.bind(card.name,card.text,card.art,mesh))
		hit.accessibility_name = card.name
		hit.tooltip_text = card.name
		screen._hover_card(hit, mesh)
		screen._location_receiver(hit, seat+3)

func slots(site: int, seat: int, count: int, ready: int) -> Array:
	var result := []
	for i in count:
		var at := L.army(seat,site,i,count) if site < 3 else L.pile(seat, i < ready)
		result.append(card_rect(at))
	return result
