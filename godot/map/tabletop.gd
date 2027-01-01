extends RefCounted

# The tabletop only supplies geometry and scenery. MapScreen owns all input,
# the inspector, the AI, game commands, transitions and the physical cards.
const Bowl = preload("res://map/water_bowl.gd")
const Hud = preload("res://game_hud_style.gd")
const L = preload("res://map_lab/layout.gd")
const Ink = preload("res://map_lab/printing.gd")
const Surfaces = preload("res://map_lab/surfaces.gd")
var materials := Surfaces.new()
var walnut := preload("res://map/walnut_planks.gd").new()
var cam: Camera3D
var origin: Vector3
var span: Vector2
var card_size: Vector2
var gear_areas := {}
var latest_gear := {}
var sheet: SubViewport
const Standard = preload("res://map/army_standard.gd")
# Only the motion clock survives a board redraw. Meshes follow the board lifetime.
var flags := {}
var bowls := {}
var bowl_areas := {}
# Retain bowl-local positions across board resets and isolated F6 sessions.
var _water_piles := {}
var latest_support := {}
var support_rows := [[], []]
var order_corners := [1, 1, 1]
var _order_board := 0
var _order_round := -1
var rugs: Array[Texture2D] = []
var cloth_prints: Array[SubViewport] = []
# Median alpha insets of the two cloth prints (left, top, right, bottom).
const RUG_INSETS := [Vector4(31,28,46,27), Vector4(19,12,12,15)]
const RELIEF := [preload("res://art/map/table/walnut-relief.png"),
	preload("res://art/map/table/parchment-relief.png"),
	preload("res://art/map/table/blue-mat-relief.png"),
	preload("res://art/map/table/red-mat-relief.png")]
var print_areas: Array[Rect2] = []
var bell_ink := Vector2(1500,450)
var rug_corners: Array[PackedVector3Array] = []
var rug_rects: Array[Rect2] = []
var base_shift := Vector2.ZERO
var field_y := 0.0
# An eight-degree fan extends about 0.045 card heights past a square slot.
# Keep a narrow strip of parchment on both sides of that outermost corner.
const ROW_PITCH := 1.12
const FAN_CLEARANCE := 0.62
var layers := {}
var shadows := {}
var surface_meshes := {}
var inks := {}

func _init():
	materials.restore()

func point(at: Vector2) -> Vector2:
	var v := span * (at / L.SIZE - Vector2.ONE * 0.5)
	var pixel := cam.unproject_position(origin + Vector3(v.x, 0, v.y))
	# Keep supports, piles and orders with their rug as the camera moves.
	for seat in 2:
		if absf(at.y - L.base(seat).y) < L.UNIT.y * 0.5:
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

func begin(screen, board_scale := 1.0, side_inset := 0.0) -> void:
	for site in flags.keys():
		if flags[site].board != screen.rules.state.board.get_instance_id() or _flag_seat(screen,site) != flags[site].seat:
			flags.erase(site)
	bowls.clear()
	bowl_areas.clear()
	cam = screen.table.cam
	# Choose the free corners during planning. Mobilizing or taking a
	# neighboring field later must not redirect an already dealt fan.
	var state = screen.rules.state
	if state.phase == "planning" or state.round_number != _order_round or state.board.get_instance_id() != _order_board:
		_order_board = state.board.get_instance_id()
		_order_round = state.round_number
		for site in 3:
			var owner: int = screen.rules.control(site)
			if owner < 0 and site > 0: order_corners[site] = order_corners[site - 1]
			else: order_corners[site] = -1 if owner == 0 else 1
	var viewport: Vector2 = screen.rendered_size
	# Reproject the fitted frame through the new lens, keeping the stock,
	# rug anchors, ink and hit areas together when the camera pulls back.
	var frame := viewport * board_scale
	var scale_factor := minf(frame.x * 1.01 / L.SIZE.x, frame.y / (L.SIZE.y - 48.0))
	var center := viewport * 0.5
	var inset_y := (viewport.y-frame.y)*.5
	var top: Vector3 = screen.table._project(Vector2(center.x, inset_y), L.PAPER_Y)
	var bottom: Vector3 = screen.table._project(Vector2(center.x, viewport.y-inset_y), L.PAPER_Y)
	var plane: Dictionary = screen.board.plane_rect(L.rect(center, L.SIZE * scale_factor), L.PAPER_Y)
	origin = (top + bottom) * 0.5
	span = Vector2(plane.span.x*(1.-2.*side_inset), (bottom.z - top.z) * L.SIZE.y / (L.SIZE.y - 48.0))
	# Measure the stock once at the centre of the table for screen spacing.
	var across := Vector3.RIGHT * L.WORLD_CARD.x * 0.5
	var along := Vector3.BACK * L.WORLD_CARD.y * 0.5
	var axis: Vector3 = screen.table._project(center, L.PAPER_Y)
	card_size = Vector2(cam.unproject_position(axis+across).x - cam.unproject_position(axis-across).x,
		cam.unproject_position(axis+along).y - cam.unproject_position(axis-along).y)
	var height := L.PAPER_Y + L.MAT_THICKNESS
	var half := across * L.MAT.x / L.UNIT.x
	var half_depth := along * L.MAT.y / L.UNIT.y
	var near_center: Vector3 = screen.table._project(Vector2(center.x, inset_y + frame.y * 0.88),height)
	var half_mat := (cam.unproject_position(near_center+half_depth).y - cam.unproject_position(near_center-half_depth).y) * 0.5
	base_shift = Vector2.ZERO
	var lower := point(L.base(0)).y
	var upper := point(L.base(1)).y
	# Mirror the centers, reserving space for a complete fan on both sides.
	var row_space := (ROW_PITCH + FAN_CLEARANCE) * card_size.y + half_mat
	field_y = center.y
	var edge := inset_y + clampf(frame.y*.5 - row_space - half_mat, frame.y * 0.012, frame.y * 0.045)
	base_shift.x = viewport.y - edge - half_mat - lower
	base_shift.y = edge + half_mat - upper
	screen.board.stock_footprint = card_size
	if not sheet:
		sheet = Ink.make_sheet(screen.board, "board", L.SIZE, {"paper":materials.paper}, 1.5)
		for cloth in [materials.cloth, materials.rival_cloth]:
			var rival: bool = cloth == materials.rival_cloth
			var cloth_print := Ink.make_sheet(screen.board, "mat", L.MAT, {"cloth":cloth,"rival":rival,"inset":RUG_INSETS[int(rival)]}, 3.0)
			cloth_prints.append(cloth_print)
			rugs.append(cloth_print.get_texture())
	_surface(screen, Vector3.ZERO, Vector2(56,34), materials.wood, 0)
	_surface(screen, origin, span, sheet.get_texture(), 1)
	rug_corners.clear()
	rug_rects.clear()
	for seat in 2:
		var anchor := point(L.base(seat))
		var middle: Vector3 = screen.table._project(anchor, height)
		var mid_y := (cam.unproject_position(middle-half_depth).y + cam.unproject_position(middle+half_depth).y) * 0.5
		middle = screen.table._project(anchor + Vector2.DOWN * (anchor.y - mid_y),height)
		var north := middle - half_depth
		var south := middle + half_depth
		rug_corners.append(PackedVector3Array([north-half,north+half,south+half,south-half]))
		var width := cam.unproject_position(middle + half).x - cam.unproject_position(middle - half).x
		var depth := cam.unproject_position(south).y - cam.unproject_position(north).y
		rug_rects.append(L.rect(anchor, Vector2(width, depth)))
		screen.location_rects[seat + 3] = rug_rects[seat]
		var inset: Vector4 = RUG_INSETS[seat]
		var pixels := Vector2(3072,622)
		var leading := Vector2(inset.x,inset.y)
		var trailing := Vector2(inset.z,inset.w)
		var texel := Vector2(half.x * 2.0,south.z - north.z) / (pixels - leading - trailing)
		var shift := (trailing - leading) * texel * 0.5
		_surface(screen,middle + Vector3(shift.x,0,shift.y),texel * pixels,rugs[seat],2)
	screen.card_height = L.UNIT.y * scale_factor
	for i in 3:
		var at := point(L.field(i))
		at.y = field_y
		screen.location_rects[i] = L.rect(at, card_size * Vector2(2,1))
	print_areas.clear()
	for i in 5:
		var pos: Vector3
		var extent: Vector2
		if i < 3:
			pos = screen.table._project(screen.location_rects[i].get_center(),L.PAPER_Y)
			extent = L.WORLD_CARD * Vector2(2,1)
		else:
			var corners := rug_corners[i-3]
			pos = (corners[0]+corners[2])*0.5
			extent = Vector2(half.x*2,half_depth.z*2)
		var uv := Vector2(pos.x-origin.x,pos.z-origin.z) / span + Vector2.ONE*.5
		var padding := Vector2(16,9) if i >= 3 else Vector2(8,8)
		print_areas.append(L.rect(uv*L.SIZE,extent.abs()/span*L.SIZE + 2*padding))
	# Match TableBell's resting foot, independent of transient camera moves.
	var bell_anchor := Vector2(point(Vector2(1500,450)).x,field_y)
	var foot: Vector3 = screen.table._project(bell_anchor,L.PAPER_Y)
	bell_ink = (Vector2(foot.x-origin.x,foot.z-origin.z)/span + Vector2.ONE*.5)*L.SIZE
	apply_finishes(screen)

func apply_finishes(screen) -> void:
	for bowl in bowls.values():
		if is_instance_valid(bowl): bowl.apply_finish(screen.hover_preview.tuning.finishes)
	if not sheet or print_areas.size() != 5: return
	var values: Dictionary = screen.hover_preview.tuning.finishes
	sheet.get_child(0).set_map_layout(print_areas.duplicate(),Vector2(values.terrain_ink,values.route_ink),
		Vector3(values.route_width,values.route_spacing,values.route_wear),bell_ink)
	for seat in 2:
		var prefix: String = ["indigo_", "crimson_"][seat]
		cloth_prints[seat].get_child(0).set_stitches(values[prefix+"thread"],values[prefix+"corners"],values[prefix+"pigment"])
		for mat in [layers[rugs[seat]], shadows[rugs[seat]]]:
			mat.set_shader_parameter("cloth_phase",float(seat))
			mat.set_shader_parameter("cloth_thickness",values[prefix+"thickness"])
			mat.set_shader_parameter("cloth_ripple",values[prefix+"ripple"])
			mat.set_shader_parameter("cloth_corner",values[prefix+"lift"])
		layers[rugs[seat]].set_shader_parameter("stitch_height",values[prefix+"emboss"])
		shadows[rugs[seat]].set_shader_parameter("shadow_strength",values[prefix+"shadow"])
	for material in layers.values():
		var kind: int = material.get_shader_parameter("kind")
		var group: String = ["wood","paper","rug"][kind]
		for key in ["relief","height","sheen"]:
			material.set_shader_parameter(key+"_strength",values[group+"_"+key])
		if kind == 0:
			material.set_shader_parameter("grain_scale",values.wood_scale)
			material.set_shader_parameter("wood_brightness",values.wood_brightness)
		elif kind == 2:
			var prefix := "indigo_" if material == layers[rugs[0]] else "crimson_"
			material.set_shader_parameter("sheen_strength",values.rug_sheen*values[prefix+"sheen"])
	if walnut.apply(values):
		screen.lighting.effects.table_changed(screen)

# The board rebuilds its nodes on redraw. Keep one mesh per layer across
# redraws, replacing it only when the projected table dimensions change.
func _surface_plane(parent: Node3D, at: Vector3, size: Vector2, mat: ShaderMaterial, kind := 0) -> void:
	var patch: PlaneMesh = surface_meshes.get(mat)
	if not patch or patch.size != size:
		patch = PlaneMesh.new()
		patch.size = size
		if kind != 0:
			patch.subdivide_width = 175 if kind == 1 else 255
			patch.subdivide_depth = 107 if kind == 1 else 79
		surface_meshes[mat] = patch
	var plane := MeshInstance3D.new()
	plane.mesh = patch
	plane.material_override = mat
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if kind != 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if kind != 0: plane.extra_cull_margin = 1.5 if kind == 1 else 0.24
	plane.position = at
	parent.add_child(plane)
	if kind == 0 and mat == layers.get(materials.wood): walnut.attach(plane)

func set_battle_shade(strength: float) -> void:
	for texture in layers:
		layers[texture].set_shader_parameter("surroundings_dim",strength)
	walnut.set_battle_shade(strength)

# Each layer receives the same sun, with independent texture relief and finish.
func _surface(screen, at: Vector3, size: Vector2, texture: Texture2D, kind: int) -> void:
	var source: Texture2D = materials.wood
	if kind == 1: source = materials.paper
	if kind == 2: source = materials.cloth if texture == rugs[0] else materials.rival_cloth
	# Legacy dropped art still needs the white key from the print viewport.
	if source is ImageTexture: source = texture
	if not layers.has(texture):
		var surface := ShaderMaterial.new()
		surface.shader = preload("res://map/table_surface.gdshader")
		# Keep the fractional edge pass ordered behind all cards and effects.
		surface.render_priority = -110+kind*4
		surface.set_shader_parameter("surface_art", texture)
		surface.set_shader_parameter("outline",source)
		surface.set_shader_parameter("kind", kind)
		var index := 3 if kind == 2 and texture == rugs[1] else kind
		surface.set_shader_parameter("relief_map",RELIEF[index])
		surface.set_shader_parameter("tint",[Color("#b8aca3"),Color("#d1d0cc"),Color("#cfcdca")][kind])
		layers[texture] = surface
	_surface_plane(screen.board.root, at, size, layers[texture], kind)
	layers[texture].set_shader_parameter("span", size)
	if kind == 0: return
	if not shadows.has(texture):
		var shadow := ShaderMaterial.new()
		shadow.shader = preload("res://map/surface_shadow.gdshader")
		shadow.render_priority = -111+kind*4
		shadow.set_shader_parameter("cutout", source)
		shadow.set_shader_parameter("paper", kind == 1)
		shadows[texture] = shadow
	var ink: ShaderMaterial = shadows[texture]
	var ray: Vector3 = -screen.table.sun.global_basis.z
	ink.set_shader_parameter("direction", Vector2(ray.x, ray.z) / maxf(-ray.y, 0.25))
	ink.set_shader_parameter("span", size)
	var receiver := Vector3(at.x, 0.002 if kind == 1 else L.PAPER_Y + 0.002, at.z)
	_surface_plane(screen.board.root, receiver, size + Vector2.ONE * 0.48, ink)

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
	for seat in 2:
		if absf(at.y - L.base(seat).y) < L.UNIT.y * 0.5:
			return rug_slot(seat, at, L.UNIT)
	return L.rect(point(at), card_size)

func rug_slot(seat: int, at: Vector2, size: Vector2) -> Rect2:
	var rug := rug_rects[seat]
	var scale := rug.size / L.MAT
	return L.rect(rug.get_center() + (at - L.base(seat)) * scale, size * scale)

func turn_defeated(_screen, mesh: MeshInstance3D, _slot: Rect2) -> void:
	# A quarter turn changes only orientation, never the size of the stock.
	mesh.rotation.y = PI * 0.5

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

func stack(site: int, index: int) -> Rect2:
	if site >= 3: return card_rect(L.stack(site, index))
	var corner: int = order_corners[site]
	var lane: int = order_corners[site + 1] if site < 2 else corner
	var slot := card_rect(L.stack(site, index, corner, lane))
	slot.position.y += field_y - point(L.field(site)).y
	return slot

func stack_angle(site: int, index: int) -> float:
	return L.stack_angle(site, index, order_corners[site] if site < 3 else 1)

func _flag_seat(screen, site: int) -> int:
	# Until combat commits, a contested site still displays its defender.
	var state = screen.rules.state
	if state.phase in ["formation","battle"] and state.battle.get("at",-1)==site:
		var defender: int = 1-state.battle.attacker
		return defender if not screen.rules.at(defender,site).is_empty() else -1
	return screen.rules.control(site)

func flag(screen, site: int) -> void:
	var seat := _flag_seat(screen,site)
	if seat < 0: return
	if not flags.has(site):
		flags[site] = {"board":screen.rules.state.board.get_instance_id(),"seat":seat,"elapsed":0.0}
	_marker(screen,site,flags[site],"Standard%d" % site)

func _marker(screen, site: int, timing: Dictionary, label: String) -> Standard:
	var marker := Standard.new()
	marker.name = label
	screen.board.root.add_child(marker)
	marker.place(screen.field_cards[site].mesh,timing,screen.hover_preview.tuning,screen.hover_preview.view.wind,cam)
	return marker

func base(screen, seat: int) -> void:
	var player: Dictionary = screen.rules.state.players[seat]
	_gear_slot(screen,seat,player.gear.size())
	for fresh in [false, true]:
		if fresh and not screen.rules.at(seat, seat + 3).is_empty(): continue
		if not fresh and not player.recover.is_empty(): continue
		var at := L.pile(seat, fresh)
		var zone := Control.new()
		var area := rug_slot(seat, at, L.UNIT if fresh else Vector2(L.UNIT.y, L.UNIT.x))
		screen._at_rect(screen.content, zone, area)
		zone.tooltip_text = "Ready units" if fresh else "Defeated units"
		zone.accessibility_name = zone.tooltip_text
		zone.mouse_filter = Control.MOUSE_FILTER_PASS
	var viewport: Vector2 = screen.rendered_size
	var unit := minf(viewport.x / L.SIZE.x, viewport.y / L.SIZE.y)
	var cfg: Dictionary = screen.hover_preview.tuning.opening
	# Respect the right hem, and leave room for the farthest order corner.
	var max_diameter := minf(149.0*rug_rects[seat].size.x/L.MAT.x, rug_rects[seat].size.y*0.95)
	var diameter := minf(cfg.bowl_size * unit,max_diameter)
	var bowl_size := Vector2.ONE * diameter * L.MAT / rug_rects[seat].size
	var bowl_rect := rug_slot(seat, Vector2(L.BOWL_X,L.base(seat).y), bowl_size)
	bowl_areas[seat] = bowl_rect
	var plane: Dictionary = screen.board.plane_rect(bowl_rect, L.PAPER_Y + L.MAT_THICKNESS)
	var id: int = screen.rules.state.get_instance_id()
	for key in _water_piles.keys():
		if not _water_piles[key].owner.get_ref(): _water_piles.erase(key)
	if not _water_piles.has(id):
		_water_piles[id] = {"owner":weakref(screen.rules.state)}
	var stored: Dictionary = _water_piles[id]
	var first := not stored.has(seat)
	if first: stored[seat] = Bowl.Pile.new(cfg,seat+1)
	var bowl := Bowl.make(plane.span.x, stored[seat])
	bowl.apply_finish(screen.hover_preview.tuning.finishes)
	bowl.display(player.water,not first and not preload("res://game_motion.gd").skip_visuals())
	screen.board.root.add_child(bowl)
	bowl.position = plane.origin
	bowls[seat] = bowl
	# A small count below the lip stays exact even above the physical token cap.
	var badge: Button = screen._plate_button(screen.content, str(player.water), bowl_rect, Callable(bowl,"shake"))
	badge.accessibility_name = "Shake water bowl"
	badge.flat = true
	for state in ["normal","hover","pressed","hover_pressed","focus","disabled"]:
		badge.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	badge.add_theme_font_size_override("font_size", clampi(roundi(19 * unit), 14, 23))
	badge.add_theme_color_override("font_outline_color", Color("#241308"))
	badge.add_theme_constant_override("outline_size", 6)
	var padding := StyleBoxEmpty.new()
	padding.content_margin_top = bowl_rect.size.y * (.86 if seat == 0 else .75)
	for state in ["normal","hover","pressed","hover_pressed"]:
		badge.add_theme_stylebox_override(state, padding)
	screen.base_badges[seat] = badge
	if screen.rules.state.phase in ["shop","draft"]:
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		bowl.bind_drag(badge)
	latest_support.erase(seat)
	support_rows[seat].clear()
	for i in player.support.size():
		var card: Dictionary = screen.rules.state.cards[player.support[i]]
		var area := card_rect(L.support(seat,i,player.support.size()))
		var mesh = screen.board.place_card(area,card.art,L.CONTACT_Y + L.MAT_THICKNESS)
		L.TileStock.expose(mesh,card.art,seat*16+player.support.slice(0,i).count(player.support[i]))
		latest_support[seat] = {"mesh":mesh,"rect":area,"height":mesh.position.y}
		support_rows[seat].append(latest_support[seat])
		var hit = screen._physical_hit(screen.content, area, mesh, func(): pass)
		hit.accessibility_name = card.name
		screen.hover_preview.register(hit, mesh, screen.UNIT_RATIO)
		screen._hover_card(hit, mesh)
		if seat == 0 and screen.choice.is_empty() and (screen.rules.can_reorder_supports(seat) or screen.rules.can_sell_support(i,card.name)):
			screen._drag(hit, {"kind":"support","index":i,"title":card.name}, mesh, 3)
		else:
			screen._location_receiver(hit, seat+3)

func _gear_slot(screen, seat: int, count: int) -> void:
	var area := card_rect(Vector2(L.GEAR_X,L.base(seat).y))
	gear_areas[seat] = area
	latest_gear.erase(seat)
	for i in mini(count,5):
		var card: MeshInstance3D = screen.board.place_card(area,screen.CardBacks.EQUIPMENT,L.layer(i) + L.MAT_THICKNESS)
		card.rotation.y = sin(i*1.8)*0.025
		latest_gear[seat] = {"mesh":card,"rect":area,"height":card.position.y}
	if seat != 0 or (count == 0 and screen.rules.state.phase != "shop"): return
	var hit: Button = screen._hit(screen.content,area,screen._holdings.bind(seat))
	hit.self_modulate = Color.TRANSPARENT
	hit.name = "GearSlot"
	hit.accessibility_name = "Gear, %d cards. Inspect holdings" % count
	screen._location_receiver(hit,seat+3)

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
