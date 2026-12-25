extends RefCounted
## Desktop market presentation. Rebuild from the authoritative offers after each
## action. Keep only the previous stage and draw origin across screen rebuilds.
const Tray = preload("res://map/merchant_tray.gd")
const Bowl = preload("res://map/water_bowl.gd")
const Motion = preload("res://game_motion.gd")
const Hand = preload("res://map/hand_motion.gd")
const RATIO := preload("res://card_shape.gd").PRINT_RATIO
const Stock = preload("res://map/tile_stock.gd")
const Layout = preload("res://map_lab/layout.gd")
const FLOOR := 0.29
const FOLD_DISTANCE := 272.0
const DECK_Y := -102.0
const SHEET_STEP := Stock.CARD_THICKNESS + 0.001
# Layout units follow the printed board height. The bottom row needs five
# prints, four gutters and just enough end space for the bell and rolled rim.
const PRINT_H := 154.0
const PRINT_W := PRINT_H * RATIO
const PITCH := PRINT_W + 18.0
const BELL_SPACE := 94.0
const ROW_W := PRINT_W + 4.0 * PITCH
const TRAY_W := ROW_W + BELL_SPACE + 96.0
const BELL_AT := Vector2(ROW_W * 0.5 + 6.0,106)
var stacks: Array[Array] = []
var well_height: float
var deck_heights := {}
var deck_tops := {}
var deck_sheets := {}
var tray_shadow: ShaderMaterial
static var gem_mesh: ArrayMesh
var group: Node3D
var controls: Control
var open := false
var folded := false
var deck_pose := Transform3D.IDENTITY
var dealt_poses: Array[Transform3D] = []
var first_new := -1
var unit := 1.0
var center := Vector2.ZERO
var gear_area := Rect2()
var latest_gear := {}
var slide: Tween
var bell: Node3D
var returning := false
var tray_offset := 0.0
var timing: Dictionary

func reset_motion() -> void:
	if slide and slide.is_valid(): slide.kill()
	open = false
	folded = false
	returning = false
	first_new = -1
	dealt_poses.clear()

func _seconds(key: String) -> float:
	return timing[key] / 1000.0

func _rect(x: float, y: float, w: float, h: float) -> Rect2:
	return Rect2(center + Vector2(x-w/2, y-h/2)*unit, Vector2(w,h)*unit)

func _plate(s, words: String, area: Rect2, click := Callable()) -> Control:
	var tag: Control
	if click.is_valid():
		tag = s.button(controls, words, click)
		tag.focus_mode = Control.FOCUS_NONE
	else:
		tag = s.label(controls, words, 15)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._at_rect(controls, tag, area)
	tag.add_theme_font_size_override("font_size", maxi(11,roundi(15*unit)))
	tag.add_theme_color_override("font_color",Color("#ffdfa4"))
	tag.add_theme_stylebox_override("normal",s._style(Color("#302015f7"),Color("#d5a457"),3))
	return tag

func _metal(tint: Color, roughness: float) -> StandardMaterial3D:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = tint
	metal.metallic = 0.72
	metal.roughness = roughness
	return metal

func _part(parent: Node3D, shape: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = material
	part.position = at
	parent.add_child(part)
	return part

func _disk(parent: Node3D, radius: float, height: float, at: Vector3, material: Material) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.bottom_radius = radius
	shape.top_radius = radius
	shape.height = height
	return _part(parent,shape,at,material)

func _clear_button(button: Button) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.flat = true
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state,empty)

func _gear_slot(s, count: int, seat := 0) -> void:
	var bowl: Rect2 = s.tabletop.bowl_areas[seat]
	var rug: Rect2 = s.location_rects[3+seat]
	var gap := bowl.position.x - rug.end.x
	var width := clampf(gap - 16.0*unit,40.0*unit,76.0*unit)
	var area := Layout.rect(Vector2(rug.end.x+gap*0.5,bowl.get_center().y),Vector2(width,width/RATIO))
	latest_gear.erase(seat)
	if count > 0:
		for i in mini(count,5):
			var card: MeshInstance3D = s.board.place_card(area,"oasis-back",Layout.layer(i))
			card.rotation.y = sin(i*1.8)*0.04
			latest_gear[seat] = {"mesh":card,"rect":area,"height":card.position.y}
	if seat != 0: return
	gear_area = area
	if count == 0:
		var slot: Dictionary = s.board.plane_rect(gear_area,Layout.PAPER_Y+0.002)
		s.tabletop._flat(s,slot.origin,slot.span,s.tabletop.blank_slot)
		var stamp := ShaderMaterial.new()
		stamp.shader = preload("res://map/gear_emblem.gdshader")
		stamp.set_shader_parameter("source",preload("res://art/Heirloom Blade.webp"))
		var icon = s.table._plane(s.board.root,slot.origin+Vector3.UP*0.003,Vector2.ONE*slot.span.x*0.63,stamp)
		icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hit: Button = s._hit(s.content,gear_area,s._holdings.bind(0))
	_clear_button(hit)
	hit.name = "GearSlot"
	hit.accessibility_name = "Gear, %d cards. Inspect holdings" % count

func _bell(s, where: Vector2) -> Node3D:
	var root := Node3D.new()
	group.add_child(root)
	root.name = "ServiceBell"
	root.position = s.table._project(where,well_height)
	var edge: Vector3 = s.table._project(where+Vector2(40*unit,0),well_height)
	root.scale = Vector3.ONE * root.position.distance_to(edge)
	var burnished := _metal(Color("#dfab58"),0.31)
	var tarnish := _metal(Color("#533720"),0.48)
	var dark := _metal(Color("#2c2520"),0.44)
	_disk(root,1.0,0.115,Vector3.UP*0.06,dark)
	_disk(root,0.97,0.04,Vector3.UP*0.13,burnished)
	_disk(root,0.94,0.10,Vector3.UP*0.19,tarnish)
	_disk(root,0.89,0.11,Vector3.UP*0.27,dark)
	var dome := SphereMesh.new()
	dome.radius = 0.81
	dome.height = 0.85
	dome.is_hemisphere = true
	var shell := _metal(Color("#ecc47d"),0.32)
	shell.albedo_texture = Tray.BRASS
	_part(root,dome,Vector3.UP*0.34,shell)
	_disk(root,0.85,0.055,Vector3.UP*0.35,burnished)
	_disk(root,0.21,0.055,Vector3.UP*1.19,tarnish)
	_disk(root,0.08,0.22,Vector3.UP*1.29,dark)
	_disk(root,0.245,0.07,Vector3.UP*1.39,tarnish)
	var button := SphereMesh.new()
	button.radius = 0.24
	button.height = 0.15
	_part(root,button,Vector3.UP*1.435,burnished)
	return root

func _deck_inlay(s, cost: int) -> StandardMaterial3D:
	# Seat the same water stones used in the players' bowls in brass bezels.
	if not gem_mesh:
		gem_mesh = Bowl._lathe(Bowl.GEM, 40)
		var glass := ShaderMaterial.new()
		glass.shader = preload("res://map/water_glass.gdshader")
		gem_mesh.surface_set_material(0, glass)
	var rim := _metal(Color("#d79d51"),0.31)
	var patina := _metal(Color("#422712"),0.49)
	var p := _rect((cost-2)*210,-7,0,0).position
	var origin: Vector3 = s.table._project(p,well_height)
	var radius: float = origin.distance_to(s.table._project(p+Vector2(10.5*unit,0),well_height))
	for i in cost:
		var socket := Node3D.new()
		group.add_child(socket)
		socket.name = "Inlay%d_%d" % [cost,i]
		socket.position = origin + Vector3.RIGHT * (float(i) - (cost-1)*0.5) * radius*2.55
		socket.scale = Vector3.ONE * radius
		_disk(socket,1.18,0.12,Vector3.UP*0.04,patina)
		_disk(socket,1.09,0.13,Vector3.UP*0.13,rim)
		_disk(socket,0.98,0.14,Vector3.UP*0.17,patina)
		var gem := MeshInstance3D.new()
		gem.mesh = gem_mesh
		gem.scale = Vector3.ONE*9.2
		gem.position.y = 0.02
		socket.add_child(gem)
	return rim

func _deck_rect(cost: int) -> Rect2:
	return _rect((cost-2)*210,DECK_Y,PRINT_W,PRINT_H)

func _print_scale(s, center_at: Vector3) -> Vector3:
	var span: Vector2 = s.board.stock_size(center_at) / Layout.Stock.FACE_SIZE
	return Vector3(span.x,1.0,span.y)

func _fit_stack(s, sheets: Array) -> void:
	# Keep the stack aligned while its top travels to a different camera depth.
	var top: MeshInstance3D = sheets.back()
	if top.get_parent() != group: return
	var scale := _print_scale(s,top.global_position)
	for sheet in sheets:
		sheet.scale = scale

func _stack_base(s, rect: Rect2) -> Transform3D:
	var rest := well_height + Stock.CARD_THICKNESS - Stock.FACE_Y + 0.002
	var origin: Vector3 = s.table._project(rect.get_center(),rest)
	return Transform3D(Basis.from_scale(_print_scale(s,origin)),origin)

func _stack(s, rect: Rect2, art: String, layers: int) -> MeshInstance3D:
	var top: MeshInstance3D
	var base := _stack_base(s,rect)
	var sheets := []
	for i in layers:
		var height := base.origin.y + i*SHEET_STEP
		var sheet: MeshInstance3D = s.board.place_card(rect,art,height,Color.WHITE,Vector2.ZERO,group)
		sheet.transform = base.translated(Vector3.UP * (i*SHEET_STEP))
		sheets.append(sheet)
		if i < layers-1: sheet.rotation.y = sin(float(i)*1.63)*0.012
		var contact := sheet.get_node("ContactShadow")
		if i == 0 or i == layers-1:
			contact.material_override = tray_shadow
		else:
			contact.hide()
		top = sheet
	if top:
		stacks.append(sheets)
		_fit_stack(s,sheets)
	return top

func _deck_hover(draw: Button, bezel: StandardMaterial3D, top: MeshInstance3D, raised: bool) -> void:
	if draw.disabled or not is_instance_valid(top): return
	bezel.albedo_color = Color("#ffd98a") if raised else Color("#d79d51")
	if Motion.skip_visuals(): return
	var old: Tween = draw.get_meta("lift") if draw.has_meta("lift") else null
	if old and old.is_valid(): old.kill()
	var tween := draw.create_tween()
	draw.set_meta("lift",tween)
	tween.tween_property(top,"position:y",top.get_meta("deck_height") + (0.083 if raised else 0.0),0.13).set_trans(Tween.TRANS_SINE)

func build(s) -> void:
	# A fast purchase can redraw the market halfway through the pickup slide.
	var return_from := tray_offset
	timing = s.hover_preview.tuning.shop
	var state = s.rules.state
	var m = state.market
	var local: bool = state.active == 0
	var special: bool = not m.fence_offers.is_empty()
	var ready: bool = m.ready()
	var entering := not open
	var retract := ready and not folded and open
	open = true
	folded = ready
	var viewport: Vector2 = s.rendered_size
	unit = s.board.stock_footprint.y / PRINT_H
	stacks.clear()
	# Build every stage in the same expanded tray coordinates. Changing the
	# projection point resized the shell and all its cards on the last draw.
	center = Vector2(viewport.x*0.5, 274*unit)
	s.dock_rect = Rect2(Vector2.ZERO,viewport)
	group = Node3D.new()
	s.board.root.add_child(group)
	controls = Control.new()
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._at_rect(s.content,controls,s.dock_rect)
	_offset(s,0.0)
	var area := _rect(0,0,TRAY_W,442)
	var plane: Dictionary = s.board.plane_rect(area,FLOOR)
	well_height = FLOOR + Tray.FLOOR_Y * minf(plane.span.x / 10.0, plane.span.y / 4.8)
	tray_shadow = s.board.shadow_plane.material.duplicate()
	tray_shadow.set_shader_parameter("paper_y",well_height)
	tray_shadow.set_shader_parameter("rest_y",well_height+Stock.CARD_THICKNESS-Stock.FACE_Y)
	tray_shadow.set_shader_parameter("mat_thickness",0.0)
	deck_heights.clear()
	deck_tops.clear()
	deck_sheets.clear()
	var tray := Tray.make(plane.span.x,plane.span.y)
	group.add_child(tray)
	tray.position = plane.origin
	_add_shadow(s, tray, plane.span)
	var stop := Control.new()
	if folded: area.position.y -= FOLD_DISTANCE * unit
	s._at_rect(controls,stop,area)
	if not m.workshop and not special:
		for cost in range(1,4):
			var spot := _deck_rect(cost)
			var count: int = m.unit_decks[cost-1].size()
			var top := _stack(s,spot,"oasis-back",mini(13,ceili(count*0.5)))
			deck_sheets[cost] = stacks.back() if top else []
			deck_heights[cost] = top.position.y+Stock.FACE_Y if top else well_height
			if top: deck_tops[cost] = top
			var bezel := _deck_inlay(s,cost)
			if ready: continue
			var draw := Button.new()
			draw.name = "Draw%d" % cost
			_clear_button(draw)
			draw.disabled = not local or not m.can_draw(cost)
			draw.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			draw.accessibility_name = "%d Water units, %d remaining" % [cost,count]
			draw.pressed.connect(s._draw_units.bind(cost))
			# Include the projected top and stack thickness, never the price gems.
			var bounds := spot
			if top:
				for corner in s.table._face_quad(top.global_transform):
					bounds = bounds.expand(corner)
			s._at_rect(controls,draw,bounds)
			if top:
				if not draw.disabled: s.SelectionFX.new().attach(s,top,draw)
				top.set_meta("deck_height",top.position.y)
				draw.mouse_entered.connect(_deck_hover.bind(draw,bezel,top,true))
				draw.mouse_exited.connect(_deck_hover.bind(draw,bezel,top,false))
	var offers: Array = s.rules.shop_offers()
	var start: int = 0 if special else m.hand.size()
	var count: int = offers.size()-start
	for i in count:
		var slot: int = i if special or i < count-1 else 4
		var x: float = (slot - ((count-1)*0.5 if special else 2.0))*PITCH - BELL_SPACE*0.5
		var rect := _rect(x,106,PRINT_W,PRINT_H)
		var index := start+i
		var private_offer: bool = special and not local
		var art: String = "oasis-back" if private_offer else state.cards[offers[index]].art
		var mesh := _stack(s,rect,art,7 if not special and slot == 4 else 1)
		if not local:
			s.shop_sources[index] = {"rect":rect,"mesh":mesh,"hidden":private_offer}
		if local:
			var face: PackedVector2Array = s.table._face_quad(mesh.global_transform)
			var bounds := Rect2(face[0],Vector2.ZERO)
			for corner in face: bounds = bounds.expand(corner)
			_offer(s,mesh,index,bounds,false)
	if not special and not m.workshop:
		_hand(s, m.hand, local)
	if local:
		bell = _bell(s,_rect(BELL_AT.x,BELL_AT.y,0,0).position)
		var action: Callable = s._skip_fence if special else s._finish_order
		var ring := Button.new()
		_clear_button(ring)
		ring.name = "MerchantBell"
		ring.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		ring.accessibility_name = "Pass offer" if special else "Finish Shop"
		ring.pressed.connect(action)
		var bell_pixel: Vector2 = s.table.cam.unproject_position(bell.global_position)
		s._at_rect(controls,ring,Layout.rect(bell_pixel - Vector2(0,3*unit),Vector2(90,98)*unit))
		_gear_slot(s,state.players[0].gear.size())
	else:
		_gear_slot(s,state.players[1].gear.size(),1)

	if not Motion.skip_visuals() and (entering or retract):
		_offset(s, -540.0 if entering else FOLD_DISTANCE)
		_move(s,0,_seconds("tray_enter") if entering else _seconds("retract"),0.0 if entering else _seconds("deal"))
	elif returning and not Motion.skip_visuals():
		_offset(s,return_from)
		_move(s,0,0.27)
	# A new render destroys its old controls. Bind the guard to this render too.
	if not Motion.skip_visuals() and (entering or retract or first_new >= 0 or returning):
		var guard := Control.new()
		s._at_rect(s.content,guard,s.dock_rect)
		var duration := _seconds("tray_enter") if entering else (_seconds("deal") + maxf(_seconds("deal_stagger"),_seconds("retract") if retract else 0.0))
		if returning: duration = 0.27
		var settle := guard.create_tween()
		settle.tween_interval(duration)
		settle.tween_callback(guard.queue_free)
	returning = false
	first_new = -1
	dealt_poses.clear()

func _add_shadow(s, tray: Node3D, span: Vector2) -> void:
	var shadow := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = span + Vector2.ONE*1.6
	shadow.mesh = plane
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://map/tray_contact.gdshader")
	mat.set_shader_parameter("span",span)
	var ray: Vector3 = -s.table.sun.global_basis.z
	mat.set_shader_parameter("light_dir",Vector2(ray.x,ray.z)/maxf(0.25,-ray.y))
	shadow.material_override = mat
	tray.add_child(shadow)
	shadow.position.y = 0.031-tray.position.y

func _offer(s,mesh: MeshInstance3D,index:int,rect:Rect2,fan:bool) -> void:
	var card: Dictionary = s.rules.state.cards[s.rules.shop_offers()[index]]
	s.shop_sources[index] = {"rect":rect,"mesh":mesh,"height":mesh.position.y}
	var hit = s._physical_hit(s.content if fan else controls,rect,mesh,func(): pass)
	hit.accessibility_name = card.name

	if fan:
		s.hand_meshes[0].append({"rect":rect,"mesh":mesh})
		Hand.bind_card(hit,mesh,index)
	else:
		mesh.set_meta("tray_slot",mesh.transform)
		s.hover_preview.register(hit,mesh,RATIO,card.art)
	if s.rules.can_start_purchase(0,index):
		s._drag(hit,{"kind":"purchase","index":index},mesh)

func _hand(s,names:Array,local:bool) -> void:
	if names.is_empty(): return
	var h: float = s.card_height * s.Tabletop.L.HAND_SCALE
	var size := Vector2(h*RATIO,h)
	var fan := Hand.fan_layout(names.size(),size.x)
	var anchor: Vector2 = s.Tabletop.L.hand_center(s.rendered_size,h)
	if not local: anchor.y = center.y + 386*unit
	for i in names.size():
		var rect: Rect2 = Rect2(anchor+fan.centers[i]-size*0.5,size)
		var face: String = s.rules.state.cards[names[i]].art if local else "oasis-back"
		var mesh: MeshInstance3D = s.board.place_card(rect,face,0.44+i*0.044)
		mesh.rotation.y = -fan.angles[i]
		if local: _offer(s,mesh,i,rect,true)
		else:
			s.hand_meshes[1].append({"rect":rect,"mesh":mesh})
			s.shop_sources[i] = {"rect":rect,"mesh":mesh,"hidden":true}
		if first_new < 0 or Motion.skip_visuals(): continue
		var finish := mesh.global_transform
		if i >= first_new:
			flight(mesh.create_tween(),mesh,deck_pose,finish,true,_seconds("deal_stagger")*(i-first_new),local)
	if first_new > 0 and not dealt_poses.is_empty() and not Motion.skip_visuals():
		Hand.reflow(group.create_tween().set_parallel(true),s.hand_meshes[s.rules.state.active],dealt_poses,_seconds("deal"))

func flight(tween:Tween,mesh:MeshInstance3D,from:Transform3D,to:Transform3D,dealing:bool,delay:=0.0,flip:=true,seconds:=-1.0) -> void:
	var duration := seconds if seconds > 0 else _seconds("deal" if dealing else "purchase_flip")
	preload("res://map/card_flight.gd").play(tween,mesh,from,to,duration,0.94,flip,dealing,delay)

func prepare_draw(s,cost:int) -> void:
	first_new = s.rules.state.market.hand.size()
	dealt_poses.clear()
	for entry in s.hand_meshes[s.rules.state.active]:
		dealt_poses.append(entry.mesh.global_transform)
	var top: MeshInstance3D = deck_tops[cost]
	deck_pose = top.global_transform
	deck_pose.origin.y += Stock.CARD_THICKNESS

func _offset(s,amount:float) -> void:
	tray_offset = amount
	var pixel_delta := Vector2(0,amount*unit)
	var target := center + pixel_delta
	if folded: target.y -= FOLD_DISTANCE * unit
	group.position = s.table._project(target,FLOOR)-s.table._project(center,FLOOR)
	for sheets in stacks: _fit_stack(s,sheets)
	controls.position = pixel_delta

func _move(s,amount:float,seconds:float,delay:=0.0,ease:=Tween.EASE_OUT) -> Tween:
	if slide and slide.is_valid(): slide.kill()
	slide = group.create_tween()
	slide.tween_method(func(v): _offset(s,v),tray_offset,amount,seconds).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(ease)
	return slide


func start_purchase(s, card: MeshInstance3D, index:int) -> void:
	returning = true
	var kind: String = s.rules.state.cards[s.rules.shop_offers()[index]].kind
	if card.get_parent()==group: card.reparent(s.board.root)
	Hand.retract(s,card)
	if card.has_meta("tray_slot"):
		_move(s,-370,_seconds("tray_drag_ms"),0.0,Tween.EASE_IN_OUT)
	else:
		_move(s,-370,_seconds("drag_clear"))
	var location: int = s.rules.state.order.at if kind=="unit" else 3
	var quad: PackedVector2Array = s._order_target_quad(location)
	if kind == "gear":
		var r := gear_area
		quad = PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])
	var guide := preload("res://map/order_guide.gd").new()
	s.add_child(guide)
	guide.setup(s,location,quad,false)
	s.drag_guides[location] = guide
	s._receive_guides({"kind":"purchase","index":index})

func cancel(s,card:MeshInstance3D,motion:Tween) -> void:
	returning = false
	var duration := 0.20
	if card.has_meta("tray_slot"):
		# Rejoin the tray only after landing. During the flight the table
		# interpolates in world space while the tray slides in underneath.
		duration = minf(duration,float(Hand.Feel.values.return_ms)*0.001)
		var owner := group
		var dock := func():
			if not is_instance_valid(owner) or not is_instance_valid(card): return
			if card.get_parent() != owner: card.reparent(owner)
			card.transform = card.get_meta("tray_slot")
		if motion and motion.is_valid(): motion.finished.connect(dock,CONNECT_ONE_SHOT)
		else: dock.call()
	_move(s,0,duration)
	s.hover_preview.suspend_until_motion()
	Hand.restore(s,card,motion)

func hand_costs(s) -> Array:
	var costs := []
	for title in s.rules.state.market.hand:
		costs.append(int(s.rules.state.cards[title].cost))
	return costs

# The rules own deck order. These sheets only show the insertion, including
# when several cards in a row belong to the same (possibly empty) deck.
func _bottom_cards(s, entries: Array, costs: Array, flip: bool, seconds: float, stagger: float) -> void:
	if entries.is_empty(): return
	var motion := group.create_tween().set_parallel(true)
	for cost in deck_sheets:
		var lift := SHEET_STEP * costs.count(cost)
		if lift <= 0: continue
		for sheet in deck_sheets[cost]:
			motion.tween_property(sheet,"position:y",sheet.position.y + lift,seconds * 0.5).set_trans(Tween.TRANS_SINE)
	var remaining := costs.duplicate()
	for i in entries.size():
		var mesh: MeshInstance3D = entries[i].mesh
		s.table._stop_card_motion(mesh)
		var cost: int = costs[i]
		remaining.erase(cost)
		var base := _stack_base(s,_deck_rect(cost))
		var end := base.origin + Vector3.UP * SHEET_STEP * remaining.count(cost)
		if flip: end.y += 2.0 * Stock.FACE_Y - Stock.CARD_THICKNESS
		var lip := Transform3D(base.basis,end + base.basis.z * Layout.Stock.FACE_SIZE.y * 0.28)
		var delay := i * stagger
		flight(motion,mesh,mesh.global_transform,lip,false,delay,flip,seconds * 0.78)
		motion.tween_property(mesh,"global_position",end,seconds * 0.22).from(lip.origin).set_delay(delay + seconds * 0.78).set_trans(Tween.TRANS_SINE)
	await motion.finished
	for entry in entries:
		if is_instance_valid(entry.mesh) and entry.mesh.get_parent() != group:
			entry.mesh.reparent(group)

func leave(s, seat := 0, costs := []) -> void:
	if Motion.skip_visuals(): return
	var blocker = s._block_motion_input()
	if is_instance_valid(bell):
		var ring := bell.create_tween()
		ring.tween_property(bell,"rotation:z",0.28,0.06)
		ring.tween_property(bell,"rotation:z",-0.12,0.10)
		ring.tween_property(bell,"rotation:z",0.0,0.10)
	var entries: Array = s.hand_meshes[seat]
	if seat == 0: costs = hand_costs(s)
	if not entries.is_empty() and entries.size() == costs.size():
		Hand.stop(s)
		s.hover_preview.suspend_until_motion()
		if folded: await _move(s,FOLD_DISTANCE,_seconds("drag_clear")).finished
		if is_instance_valid(group):
			await _bottom_cards(s,entries,costs,seat == 0,_seconds("deck_return"),_seconds("return_stagger"))
	await _move(s,-560.0,_seconds("tray_exit")).finished
	blocker.queue_free()

func finish_sale(s, card: MeshInstance3D, cost: int) -> void:
	if Motion.skip_visuals(): return
	var blocker = s._block_motion_input()
	if slide and slide.is_valid() and slide.is_running(): await slide.finished
	await _bottom_cards(s,[{"mesh":card}],[cost],false,0.27,0.0)
	if folded: await _move(s,0,0.21).finished
	blocker.queue_free()

func start_sale(s,id:int) -> void:
	var cost: int = s.rules.sale_cost(id)
	if cost == 0: return
	if folded: _move(s,FOLD_DISTANCE,0.20)
	var area := _deck_rect(cost)
	var quad := PackedVector2Array([area.position,Vector2(area.end.x,area.position.y),area.end,Vector2(area.position.x,area.end.y)])
	# Stack depth shifts the top card in perspective. Project its final pose
	# before the sale tray finishes unfolding so the glow and drop agree.
	if deck_tops.has(cost):
		var pose: Transform3D = deck_tops[cost].transform
		pose.basis = Basis.from_scale(_print_scale(s,pose.origin))
		quad = s.table._face_quad(pose)
	var guide := preload("res://map/order_guide.gd").new()
	s.add_child(guide)
	guide.setup(s,3,quad,false,deck_heights[cost]+0.008)
	s.drag_guides[3] = guide
	s._receive_guides({"kind":"sale","id":id},area,cost)

func draft(s) -> void:
	var viewport: Vector2 = s.rendered_size
	var state = s.rules.state
	var columns := 2 if viewport.x < viewport.y else 4
	var rows := 2 if columns == 2 else 1
	var h: float = minf((viewport.y-136)/(rows+0.38),viewport.x/(columns*0.80+0.55) * (0.88 if s.on_map else 1.0))
	var size := Vector2(h*RATIO,h)
	var mid := viewport*0.5 + Vector2(0,12)
	var bounds := Rect2(Vector2.ZERO,Vector2(h*(columns*0.80+0.42),h*(rows+0.43)))
	bounds.position = mid-bounds.size*0.5
	group = Node3D.new()
	s.board.root.add_child(group)
	var plane: Dictionary = s.board.plane_rect(bounds,0.29)
	var tray := Tray.make(plane.span.x,plane.span.y)
	group.add_child(tray)
	tray.position = plane.origin
	_add_shadow(s,tray,plane.span)
	controls = Control.new()
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._at_rect(s.content,controls,Rect2(Vector2.ZERO,viewport))
	var stop := Control.new()
	s._at_rect(controls,stop,bounds)
	var ready: bool = state.active == 0
	var message := "Choose a starting unit" if ready else "Opponent choosing"
	unit = clampf(viewport.y/800.0,0.8,1.3)
	var width := minf(viewport.x-14,410*unit)
	_plate(s,"%s   ·   %d / 4" % [message,5-state.draft.size()],Rect2(mid.x-width/2,bounds.position.y-25,width,34))
	_plate(s,"Two free units each   ·   Start with 2 Water",Rect2(mid.x-width/2,bounds.end.y-10,width,34))
	for i in state.draft.size():
		var art: String = state.cards[state.draft[i]].art
		var row := int(i/columns)
		var n := mini(columns,state.draft.size()-row*columns)
		var offset := Vector2((i%columns-(n-1)*0.5)*h*0.80,(row-(ceili(float(state.draft.size())/columns)-1)*0.5)*h*1.04)
		var rect := Rect2(mid+offset-size/2,size)
		var card = s.board.place_card(rect,art,0.41)
		var pick = s._physical_hit(controls,rect,card,s._draft_pick.bind(i) if ready else func(): pass)
		pick.name = "Draft%d" % i
		pick.accessibility_name = state.draft[i]
		pick.disabled = not ready
		if ready and s.on_map: s.SelectionFX.new().attach(s,card,pick)
		s._hover_card(pick,card)
