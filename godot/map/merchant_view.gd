extends RefCounted
## Desktop market presentation. Rebuild from the authoritative offers after each
## action. Keep only the previous stage and draw origin across screen rebuilds.
const Tray = preload("res://map/merchant_tray.gd")
const Coin = preload("res://map/water_coin.gd")
const Motion = preload("res://game_motion.gd")
const Hand = preload("res://map/hand_motion.gd")
const RATIO := preload("res://card_shape.gd").PRINT_RATIO
const Stock = preload("res://map/tile_stock.gd")
const Layout = preload("res://map_lab/layout.gd")
const CardBacks = preload("res://map/card_backs.gd")
const Flight = preload("res://map/card_flight.gd")
const FLOOR := 0.29
const FOLD_DISTANCE := 272.0
const DECK_Y := -102.0
const SHEET_STEP := Stock.CARD_THICKNESS + 0.001
# Layout units follow the printed board height. The public row sits between
# the shared stock and the separate Harvester supply.
const PRINT_H := 154.0
const PRINT_W := PRINT_H * RATIO
const PITCH := PRINT_W + 18.0
const ROW_W := PRINT_W + 5.0 * PITCH
const TRAY_W := ROW_W + 96.0
const SHARED_STOCK := 4
const HARVESTER_SUPPLY := 5
var tray_corners := PackedVector3Array()
var tray_floor := FLOOR
var stacks: Array[Array] = []
var well_height: float
var deck_heights := {}
var deck_tops := {}
var deck_sheets := {}
var tray_shadow: ShaderMaterial
var group: Node3D
var controls: Control
var open := false
var folded := false
var deck_pose := Transform3D.IDENTITY
var dealt_poses: Array[Transform3D] = []
var first_new := -1
var unit := 1.0
var horizontal_unit := 1.0
var center := Vector2.ZERO
# Inward from the tray's edge. Keep this through leave(), when the rules
# can already have handed the turn to the next player.
var inward := 1.0
var slide: Tween
var _deal_guard: Control
var returning := false
var tray_offset := 0.0
var timing: Dictionary
var _opening: Dictionary = {}
var _draft_row := []
var _lip_origin := Vector3.ZERO
var _lip_span := Vector3.ZERO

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
	var pitch := Vector2(horizontal_unit,unit)
	return Rect2(center + Vector2(x-w/2, y*inward-h/2)*pitch, Vector2(w,h)*pitch)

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
	var bezel := _part(parent,shape,at,material)
	bezel.layers |= preload("res://map/cursor_lamp.gd").BRASS
	return bezel

func _clear_button(button: Button) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.flat = true
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state,empty)

func _deck_inlay(s, cost: int) -> ShaderMaterial:
	# Use the same double-sided medallions in each deck price bezel.
	var rim := Tray.Brass.hardware(Color("#d79d51"),0.31)
	var patina := Tray.Brass.hardware(Color("#422712"),0.49)
	var p := _rect((cost-2)*210,-12,0,0).position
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
		var coin := Coin.make(cost * 3 + i)
		coin.scale = Vector3(9.2,5.0,9.2)
		coin.position.y = .29
		socket.add_child(coin)
	return rim

func _row_rect(slot: int) -> Rect2:
	return _rect((slot - 2.5)*PITCH,106,PRINT_W,PRINT_H)

func _deck_rect(cost: int) -> Rect2:
	if cost == SHARED_STOCK: return _row_rect(0)
	if cost == HARVESTER_SUPPLY: return _row_rect(5)
	return _rect((cost-2)*210,DECK_Y,PRINT_W,PRINT_H)

func _stack_base(s, rect: Rect2) -> Transform3D:
	var rest := well_height + Stock.CARD_THICKNESS - Stock.FACE_Y + 0.002
	var origin: Vector3 = s.table._project(rect.get_center(),rest)
	return Transform3D(Basis.from_scale(s.board.stock_scale()),origin)

func _stack(s, rect: Rect2, art: String, layers: int, top_art := "") -> MeshInstance3D:
	var top: MeshInstance3D
	var base := _stack_base(s,rect)
	var sheets := []
	for i in layers:
		var height := base.origin.y + i*SHEET_STEP
		var print_path := top_art if i == layers - 1 and not top_art.is_empty() else art
		var sheet: MeshInstance3D = s.board.place_card(rect,print_path,height,Color.WHITE,Vector2.ZERO,group)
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
	return top

func _stock_deck(s, deck: int, count: int) -> MeshInstance3D:
	# Expose only the visible top category. Lower edges must not describe
	# the order of gear and supports in the hidden stock.
	var art := CardBacks.SUPPORT if deck == SHARED_STOCK else CardBacks.UNIT
	var top_art := art
	if deck == SHARED_STOCK and count > 0:
		var state = s.rules.state
		top_art = CardBacks.category(state.cards[state.market.stock.front()])
	var top := _stack(s,_deck_rect(deck),art,mini(13,ceili(count*0.5)),top_art)
	deck_sheets[deck] = stacks.back() if top else []
	deck_heights[deck] = top.position.y+Stock.FACE_Y if top else well_height
	if top: deck_tops[deck] = top
	return top

func _deck_hover(draw: Button, bezel: ShaderMaterial, top: MeshInstance3D, raised: bool) -> void:
	if draw.disabled or not is_instance_valid(top): return
	bezel.set_shader_parameter("tint", Color("#ffd98a") if raised else Color("#d79d51"))
	if Motion.skip_visuals(): return
	var old: Tween = draw.get_meta("lift") if draw.has_meta("lift") else null
	if old and old.is_valid(): old.kill()
	var tween := draw.create_tween()
	draw.set_meta("lift",tween)
	tween.tween_property(top,"position:y",top.get_meta("deck_height") + (0.083 if raised else 0.0),0.13).set_trans(Tween.TRANS_SINE)

func _market_tray(s, area: Rect2) -> void:
	var plane: Dictionary = s.board.plane_rect(area,tray_floor)
	tray_corners.clear()
	var tray_unit := Tray.unit_scale(plane.span.x,plane.span.y)
	var rim_height: float = Tray.PROFILE[10].y * tray_unit + 0.006
	for point in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]:
		var delta: Vector2 = (point - Vector2.ONE * 0.5) * plane.span
		tray_corners.append(plane.origin + Vector3(delta.x,rim_height,delta.y))
	well_height = tray_floor + Tray.FLOOR_Y * tray_unit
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

func _safe_floor(s) -> float:
	# Project the entire shell, stacks and controls onto one raised plane.
	# Reserve room for live F6 resizing without moving a tray mid-deal.
	var height: float = s.board.standard_clearance()
	var size_limit := float(s.hover_preview.tuning.STANDARD_OPTIONS.standard_size[2])
	for site in 3:
		var marker = s.board.root.get_node_or_null("Standard%d" % site)
		if marker and marker.is_visible_in_tree():
			height = maxf(height,marker.global_position.y + marker.holder.mesh.get_aabb().end.y * size_limit)
	return maxf(FLOOR,height + 0.04)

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
	tray_floor = maxf(FLOOR if entering else tray_floor,_safe_floor(s))
	var retract := ready and not folded and open
	open = true
	folded = ready
	var viewport: Vector2 = s.rendered_size
	# Pitch follows the unforeshortened width. At a steep camera angle,
	# deriving horizontal spacing from the shorter projected height overlaps prints.
	unit = s.board.stock_footprint.x / PRINT_W
	stacks.clear()
	# Build every stage in the same expanded tray coordinates. Changing the
	# projection point resized the shell and all its cards on the last draw.
	inward = 1.0 if local else -1.0
	# At the near edge the raised gems project toward the camera. Give
	# them one bezel radius of clearance when only the public row remains.
	center = Vector2(viewport.x*0.5, 270*unit if local else viewport.y - 261*unit)
	# A high tray at near-seat pitch magnifies the leading edge of each
	# physical card. Keep vertical travel fixed and widen only if needed.
	var row: Vector3 = s.table._project(center + Vector2.DOWN*106*unit*inward,tray_floor)
	var near_edge := row + Vector3.BACK * Layout.WORLD_CARD.y * 0.5 + Vector3.UP * (13 * SHEET_STEP)
	var cam: Camera3D = s.table.cam
	var projected := cam.unproject_position(near_edge + Vector3.RIGHT * Layout.WORLD_CARD.x).x - center.x
	horizontal_unit = maxf(unit,projected * 1.08 / PITCH)
	s.dock_rect = Rect2(Vector2.ZERO,viewport)
	group = Node3D.new()
	s.board.root.add_child(group)
	controls = Control.new()
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._at_rect(s.content,controls,s.dock_rect)
	_offset(s,0.0)
	var area := _rect(0,0,TRAY_W,442)
	_market_tray(s,area)
	var stop := Control.new()
	if folded: area.position.y -= inward * FOLD_DISTANCE * unit
	s._at_rect(controls,stop,area)
	if not m.workshop and not special:
		for cost in range(1,4):
			var spot := _deck_rect(cost)
			var count: int = m.unit_decks[cost-1].size()
			var top := _stock_deck(s,cost,count)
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
	if not special: _stock_deck(s,SHARED_STOCK,m.stock.size())
	var start: int = 0 if special else m.hand.size()
	var count: int = offers.size()-start
	var public_row: Array[MeshInstance3D] = []
	for i in count:
		var harvester := not special and i == count - 1
		var rect := _deck_rect(HARVESTER_SUPPLY) if harvester else _row_rect(i+1)
		if special: rect = _rect((i - (count-1)*0.5)*PITCH,106,PRINT_W,PRINT_H)
		var index := start+i
		var private_offer: bool = special and not local
		var art: String = "oasis-back" if private_offer else state.cards[offers[index]].art
		var mesh := _stack(s,rect,art,7 if harvester else 1)
		if not private_offer: Stock.expose(mesh,art,offers.slice(start,index).count(offers[index]))
		if harvester: deck_sheets[HARVESTER_SUPPLY] = stacks.back()
		elif not special: public_row.append(mesh)
		if not local:
			s.shop_sources[index] = {"rect":rect,"mesh":mesh,"hidden":private_offer}
		if local:
			var face: PackedVector2Array = s.table._face_quad(mesh.global_transform)
			var bounds := Rect2(face[0],Vector2.ZERO)
			for corner in face: bounds = bounds.expand(corner)
			_offer(s,mesh,index,bounds,false)
	if not special and not m.workshop:
		_hand(s, m.hand, local)

	var row_time := 0.0
	if entering and not Motion.skip_visuals() and not public_row.is_empty():
		row_time = _deal_public_row(s,public_row,start)
	if not Motion.skip_visuals() and (entering or retract):
		_offset(s, -540.0 if entering else FOLD_DISTANCE)
		_move(s,0,_seconds("tray_enter") if entering else _seconds("retract"),0.0 if entering else _seconds("deal"))
	elif returning and not Motion.skip_visuals():
		_offset(s,return_from)
		_return_tray(s)
	# A new render destroys its old controls. Bind the guard to this render too.
	_deal_guard = null
	if not Motion.skip_visuals() and (entering or retract or first_new >= 0 or returning):
		var guard := Control.new()
		_deal_guard = guard
		s._at_rect(s.content,guard,s.dock_rect)
		var duration := _seconds("tray_enter") if entering else (_seconds("deal") + maxf(_seconds("deal_stagger"),_seconds("retract") if retract else 0.0))
		if returning: duration = _seconds("tray_return_ms")
		var settle := guard.create_tween()
		settle.tween_interval(maxf(duration,row_time))
		settle.tween_callback(guard.queue_free)
	returning = false
	first_new = -1
	dealt_poses.clear()

# Deal in tray space so a moving platter carries the cards with it. The
# rightmost offer leaves first, high enough to pass over the closer prints.
static func _public_pose(origin: Vector3, goal: Transform3D, t: float) -> Transform3D:
	var pose := goal
	var spread := smoothstep(0.0,0.72,t)
	var land := smoothstep(0.63,1.0,t)
	pose.origin = origin.lerp(goal.origin,spread)
	var turn := smoothstep(0.51,0.95,t)
	var rise := goal.basis.x.length() * Layout.Stock.FACE_SIZE.x * 0.54
	pose.origin.y = lerpf(origin.y,goal.origin.y,land) + rise * sin(PI * turn)
	return Flight.turned(pose,1.0-turn,goal.origin.y)

func _deal_public_row(s, cards: Array[MeshInstance3D], first: int) -> float:
	var seconds := _seconds("deal")
	if seconds <= 0.0: return 0.0
	var stagger := _seconds("deal_stagger")
	var span := seconds + (cards.size()-1)*stagger
	var wait := maxf(0.0,_seconds("tray_enter") - span)
	var source := _stack_base(s,_deck_rect(SHARED_STOCK))
	source.origin.y += Stock.BACK_OFFSET
	var offers: Array = s.rules.shop_offers()
	var layers: int = deck_sheets[SHARED_STOCK].size()
	var motion := group.create_tween().set_parallel()
	for i in cards.size():
		var mesh := cards[i]
		var offer := {"mesh":mesh,"art":s.rules.state.cards[offers[first+i]].art,"index":offers.slice(first,first+i).count(offers[first+i])}
		var goal := mesh.transform
		var origin := source.origin + Vector3.UP * (layers+i) * SHEET_STEP
		var delay := wait + (cards.size()-1-i)*stagger
		var update := func(t: float):
			_expose_offer(offer,t >= 0.73)
			mesh.transform = _public_pose(origin,goal,t)
		update.call(0.0)
		motion.tween_method(update,0.0,1.0,seconds).set_delay(delay)
	return wait + span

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

func _hand(s,names:Array,local:bool,drafting := false) -> void:
	if names.is_empty(): return
	# Rival backs sit beside the tray over our mat. This keeps both
	# the far mat and forward purchase sites visible during the buy step.
	var h: float = s.card_height * s.Tabletop.L.HAND_SCALE if local else s.board.stock_footprint.y
	var size := Vector2(h*RATIO,h)
	var fan := Hand.fan_layout(names.size(),size.x)
	var anchor: Vector2 = s.Tabletop.L.hand_center(s.rendered_size,h)
	if not local:
		# The near tray may need extra width at steep camera angles. Fit the
		# rival's spread into the remaining gutter without shrinking its cards.
		var gutter := center.x - TRAY_W*0.5*horizontal_unit
		anchor = Vector2(gutter*0.5,center.y + PRINT_H*unit)
		var travel := maxf(0.,anchor.x - PRINT_W*unit*0.7)
		var extent := absf(fan.centers[0].x)
		if extent > travel:
			for slot in names.size(): fan.centers[slot].x *= travel/extent
	var key := "hand_draft" if drafting else ("hand_shop_self" if local else "hand_shop_rival")
	anchor.y -= s.Tabletop.L.hand_offset(s.hover_preview.tuning.camera,key,h)
	for i in names.size():
		var rect: Rect2 = Rect2(anchor+fan.centers[i]-size*0.5,size)
		var face: String = s.rules.state.cards[names[i]].art if local else CardBacks.UNIT
		var mesh: MeshInstance3D = s.board.place_card(rect,face,0.44+i*Stock.FAN_STEP,Color.WHITE,Vector2.ZERO,null,false,local)
		var copy := names.slice(0,i).count(names[i]) if local else 0
		if local: Stock.expose(mesh,face,copy)
		if local: mesh.global_transform = s.board.hand_pose(mesh.global_transform,-fan.angles[i],anchor.y,i*Stock.FAN_STEP)
		else: mesh.rotation.y = -fan.angles[i]
		if drafting:
			# Both players pick from this same public hand. Only the human
			# can lift a card, and only on their own turn.
			s.shop_sources[i] = {"rect":rect,"mesh":mesh,"height":mesh.position.y}
			s.hand_meshes[0].append({"rect":rect,"mesh":mesh})
			var ready: bool = s.rules.state.active == 0
			var pick = s._physical_hit(controls,rect,mesh,s._draft_pick.bind(i) if ready else func(): pass)
			pick.name = "Draft%d" % i
			pick.accessibility_name = names[i]
			pick.disabled = not ready
			Hand.bind_card(pick,mesh,i)
			if ready:
				s._drag(pick,{"kind":"draft","index":i,"title":names[i]},mesh)
			else:
				pick.mouse_filter = Control.MOUSE_FILTER_IGNORE
			continue
		elif local: _offer(s,mesh,i,rect,true)
		else:
			s.hand_meshes[1].append({"rect":rect,"mesh":mesh})
			s.shop_sources[i] = {"rect":rect,"mesh":mesh,"hidden":true}
		if first_new < 0 or Motion.skip_visuals(): continue
		var finish := mesh.global_transform
		if i >= first_new:
			# Draw from separate layers. The top card goes to the top of
			# the fan, and the following print slides into place beneath.
			var from := deck_pose
			from.origin.y += SHEET_STEP*(i-first_new)
			var delay := _seconds("deal_stagger")*(names.size()-1-i)
			if not local:
				flight(mesh.create_tween(),mesh,from,finish,true,delay,false)
				continue
			from.origin.y += Stock.BACK_OFFSET
			var offer := {"mesh":mesh,"art":face,"index":copy}
			var update := func(t: float):
				_expose_offer(offer,t >= 0.36)
				mesh.global_transform = _draft_pose(from,finish,t)
			update.call(0.0)
			mesh.create_tween().tween_method(update,0.0,1.0,_seconds("deal")).set_delay(delay)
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
	deck_pose.origin.y += SHEET_STEP

func _offset(s,amount:float) -> void:
	tray_offset = amount
	var pixel_delta := Vector2(0,inward*amount*unit)
	var target := center + pixel_delta
	if folded: target.y -= inward * FOLD_DISTANCE * unit
	group.position = s.table._project(target,tray_floor)-s.table._project(center,tray_floor)
	controls.position = pixel_delta
	if s.drag_guides.has(s.DropReceiver.SALE):
		_sync_sale_guide(s)

func _sale_quad(s, offset: Vector3) -> PackedVector2Array:
	var quad := PackedVector2Array()
	for corner in tray_corners: quad.append(s.table.cam.unproject_position(corner + offset))
	return quad

func _sync_sale_guide(s) -> void:
	var guide = s.drag_guides[s.DropReceiver.SALE]
	guide.follow_tray(group.position,_sale_quad(s,group.position))
	if is_instance_valid(s.drop_surface): s.drop_surface.aim()

func _move(s,amount:float,seconds:float,delay:=0.0,ease:=Tween.EASE_IN_OUT) -> Tween:
	if slide and slide.is_valid(): slide.kill()
	slide = group.create_tween()
	slide.tween_method(func(v): _offset(s,v),tray_offset,amount,seconds).set_delay(delay).set_trans(Tween.TRANS_SINE).set_ease(ease)
	return slide

func _return_tray(s) -> void:
	_move(s,0,_seconds("tray_return_ms"),0.0,Tween.EASE_IN_OUT)

func start_purchase(s, card: MeshInstance3D, index:int) -> void:
	returning = true
	var kind: String = s.rules.state.cards[s.rules.shop_offers()[index]].kind
	if card.get_parent()==group: card.reparent(s.board.root)
	Hand.retract(s,card)
	if card.has_meta("tray_slot"):
		# A cancelled offer cannot land before its tray is underneath it.
		card.set_meta("return_floor_ms", timing.tray_return_ms)
	var duration := _seconds("tray_drag_ms" if card.has_meta("tray_slot") else "drag_clear")
	_move(s,s.board_access._strip_offset(s),duration)
	var location: int = s.rules.state.order.at if kind=="unit" else 3
	var quad: PackedVector2Array = s._order_target_quad(location)
	if kind == "gear":
		var r: Rect2 = s.tabletop.gear_areas[0]
		quad = PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])
	var guide := preload("res://map/order_guide.gd").new()
	s.add_child(guide)
	guide.setup(s,location,quad,false,Layout.PAPER_Y + Layout.MAT_THICKNESS + 0.006 if kind == "gear" else 0.0)
	s.drag_guides[location] = guide
	s._receive_guides({"kind":"purchase","index":index})

func cancel(s,card:MeshInstance3D,motion:Tween) -> void:
	if not returning:
		# A sale unfolds the cost decks, without picking up a shop card.
		_return_tray(s)
		s.hover_preview.suspend_until_motion()
		return
	returning = false
	if card.has_meta("tray_slot"):
		# Rejoin the tray only after landing. During the flight the table
		# interpolates in world space while the tray slides in underneath.
		var owner := group
		var dock := func():
			if not is_instance_valid(owner) or not is_instance_valid(card): return
			if card.get_parent() != owner: card.reparent(owner)
			card.transform = card.get_meta("tray_slot")
		if motion and motion.is_valid(): motion.finished.connect(dock,CONNECT_ONE_SHOT)
		else: dock.call()
	_return_tray(s)
	s.hover_preview.suspend_until_motion()
	Hand.restore(s,card,motion)

func hand_costs(s) -> Array:
	var costs := []
	for title in s.rules.state.market.hand:
		costs.append(int(s.rules.state.cards[title].cost))
	return costs

# The held card starts above the deck. Separate their footprints before
# changing height, then close the gap with the card already below the stack.
func _tuck_under(motion: Tween, card: MeshInstance3D, sheets: Array, base: Transform3D, seconds: float, deck: int) -> void:
	Stock.flatten(card)
	var supply := deck in [SHARED_STOCK,HARVESTER_SUPPLY]
	var flip := deck == SHARED_STOCK
	if flip: base.origin.y += Stock.BACK_OFFSET
	var start := card.global_transform
	var width := base.basis.x.length() * Layout.Stock.FACE_SIZE.x
	var side := Vector3.RIGHT if start.origin.x >= base.origin.x else Vector3.LEFT
	var offset := side * width * 0.54
	var clearance := SHEET_STEP * 3.0
	var stack_offset := -offset
	if supply:
		# The lower row has no sideways clearance. Lift the receiving stack
		# over the unit decks, keeping the incoming print over its own slot.
		offset = Vector3.ZERO
		stack_offset = Vector3.FORWARD * base.basis.z.length() * Layout.Stock.FACE_SIZE.y * 1.08
		for deck_height in deck_heights.values():
			clearance = maxf(clearance,deck_height - base.origin.y + SHEET_STEP * 3.0)
	var top: MeshInstance3D = sheets.back()
	var height := maxf(start.origin.y, top.global_position.y + clearance + SHEET_STEP)
	var rests: Array[Vector3] = []
	for sheet in sheets: rests.append(sheet.global_position)
	var insert := func(t: float):
		var separate := smoothstep(0.0,0.35,t)
		var lower := smoothstep(0.35,0.59,t)
		var slide_in := smoothstep(0.59,0.91,t)
		var settle := smoothstep(0.85,1.0,t)
		var pose := start.interpolate_with(base,separate)
		pose.origin += offset * (separate - slide_in)
		pose.origin.y = lerpf(lerpf(start.origin.y,height,separate),base.origin.y,lower)
		if flip:
			# Supports turn while the stock lifts away. Harvesters stay face up.
			var turn := smoothstep(0.04,0.40,t)
			pose.origin.y += sin(PI * turn) * pose.basis.x.length() * Layout.Stock.FACE_SIZE.x * 0.55
			pose = preload("res://map/card_flight.gd").turned(pose,turn,base.origin.y)
		card.global_transform = pose
		var rise := smoothstep(0.04,0.16,t) if supply else smoothstep(0.14,0.35,t)
		var lift := lerpf(clearance * rise,SHEET_STEP,settle)
		var stack_slide := smoothstep(0.12,0.35,t) if supply else separate
		var shift := Vector3.UP * lift + stack_offset * (stack_slide - slide_in)
		for i in sheets.size(): sheets[i].global_position = rests[i] + shift
	motion.tween_method(insert,0.0,1.0,seconds)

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
		Stock.flatten(mesh)
		s.table._stop_card_motion(mesh)
		var cost: int = costs[i]
		remaining.erase(cost)
		var base := _stack_base(s,_deck_rect(cost))
		var end := base.origin + Vector3.UP * SHEET_STEP * remaining.count(cost)
		if flip: end.y += Stock.BACK_OFFSET
		var lip := Transform3D(base.basis,end + base.basis.z * Layout.Stock.FACE_SIZE.y * 0.28 * inward)
		var delay := i * stagger
		flight(motion,mesh,mesh.global_transform,lip,false,delay,flip,seconds * 0.78)
		motion.tween_property(mesh,"global_position",end,seconds * 0.22).from(lip.origin).set_delay(delay + seconds * 0.78).set_trans(Tween.TRANS_SINE)
	await motion.finished
	for entry in entries:
		if is_instance_valid(entry.mesh) and entry.mesh.get_parent() != group:
			entry.mesh.reparent(group)

func can_finish(s) -> bool:
	if not open or s.rules.state.phase != "shop" or s.rules.state.active != 0: return false
	if s.resolving_motion or s.placing_order or returning or is_instance_valid(_deal_guard): return false
	if is_instance_valid(s.modal) or is_instance_valid(s.drag_mesh) or s.has_meta("returning_hand"): return false
	return not s.get_viewport().gui_is_dragging() and not (slide and slide.is_valid() and slide.is_running())

# The table bell passes a private offer before it can end the Shop itself.
func finish(s) -> void:
	if not can_finish(s): return
	if not s.rules.state.market.fence_offers.is_empty():
		s._skip_fence()
	else:
		await s._finish_order()

func leave(s, seat := 0, costs := []) -> void:
	if Motion.skip_visuals(): return
	var blocker = s._block_motion_input()
	var entries: Array = s.hand_meshes[seat]
	if seat == 0: costs = hand_costs(s)
	if not entries.is_empty() and entries.size() == costs.size():
		Hand.stop(s)
		s.hover_preview.suspend_until_motion()
		# The permanent bell also works after right-click hides a half-dealt tray.
		if folded or not is_zero_approx(tray_offset):
			await _move(s,FOLD_DISTANCE if folded else 0.0,_seconds("drag_clear")).finished
		if is_instance_valid(group):
			await _bottom_cards(s,entries,costs,seat == 0,_seconds("deck_return"),_seconds("return_stagger"))
	await _move(s,-560.0,_seconds("tray_exit")).finished
	blocker.queue_free()

func finish_sale(s, card: MeshInstance3D, cost: int) -> void:
	if Motion.skip_visuals(): return
	var blocker = s._block_motion_input()
	if slide and slide.is_valid() and slide.is_running(): await slide.finished
	var seconds := _seconds("deck_return")
	var sheets: Array = deck_sheets.get(cost,[])
	if sheets.is_empty():
		await _bottom_cards(s,[{"mesh":card}],[cost],cost == SHARED_STOCK,seconds,0.0)
	else:
		s.table._stop_card_motion(card)
		var motion := group.create_tween()
		_tuck_under(motion,card,sheets,_stack_base(s,_deck_rect(cost)),seconds,cost)
		await motion.finished
		card.reparent(group)
	if folded:
		_return_tray(s)
		await slide.finished
	blocker.queue_free()

func start_sale(s,payload:Dictionary) -> void:
	var cost: int
	if payload.kind == "support":
		cost = HARVESTER_SUPPLY if payload.title == s.rules.state.market.HARVESTER else SHARED_STOCK
	else:
		cost = s.rules.sale_cost(payload.id)
	if cost == 0: return
	if folded or not is_zero_approx(tray_offset):
		_move(s,FOLD_DISTANCE if folded else 0.0,_seconds("tray_drag_ms"),0.0,Tween.EASE_IN_OUT)
	var guide := preload("res://map/order_guide.gd").new()
	s.add_child(guide)
	guide.setup(s,s.DropReceiver.SALE,_sale_quad(s,Vector3.ZERO),false,tray_corners[0].y)
	s.drag_guides[s.DropReceiver.SALE] = guide
	_sync_sale_guide(s)
	s._receive_guides(payload,_deck_rect(cost),cost)

# Present the non-interactive stocked tray during the opening. The row and
# draft were already dealt by the match. Never draw from the rules on a seek.
func _opening_stock(s) -> void:
	tray_floor = FLOOR
	var state = s.rules.state
	var market = state.market
	stacks.clear()
	inward = 1.0
	unit = s.board.stock_footprint.x / PRINT_W
	horizontal_unit = unit
	center = Vector2(s.rendered_size.x*0.5,270*unit)
	group = Node3D.new()
	s.board.root.add_child(group)
	_market_tray(s,_rect(0,0,TRAY_W,442))
	# Use the projected brass lip, not the floor, to set the visible strip.
	var lip := (tray_corners[2] + tray_corners[3]) * 0.5
	_lip_origin = s.table._project(Vector2(center.x,0),lip.y) - lip
	_lip_span = s.table._project(Vector2(center.x,442*unit),lip.y) - lip - _lip_origin
	for cost in range(1,4):
		_stock_deck(s,cost,market.unit_decks[cost-1].size())
		_deck_inlay(s,cost)
	_stock_deck(s,SHARED_STOCK,market.stock.size())
	var supply := _stack(s,_deck_rect(HARVESTER_SUPPLY),state.cards[market.HARVESTER].art,7)
	Stock.expose(supply,state.cards[market.HARVESTER].art,0)
	var start := _stack_base(s,_deck_rect(SHARED_STOCK)).origin
	start.y += deck_sheets[SHARED_STOCK].size()*SHEET_STEP + Stock.BACK_OFFSET
	_draft_row.clear()
	for i in market.row.size():
		var slot := _stack(s,_row_rect(i+1),state.cards[market.row[i]].art,1)
		var copy: int = market.row.slice(0,i).count(market.row[i])
		Stock.expose(slot,state.cards[market.row[i]].art,copy)
		_draft_row.append({"mesh":slot,"goal":slot.transform,"origin":start+Vector3.UP*i*SHEET_STEP,
			"art":state.cards[market.row[i]].art,"index":copy})
	group.position = _draft_rest(s.hover_preview.tuning.opening)

func _draft_rest(cfg: Dictionary) -> Vector3:
	return _lip_origin + _lip_span * float(cfg.get("draft_lip",0.08))

func opening_setup(s) -> void:
	opening_clear()
	if not s.on_map or s.rules.state.phase != "draft" or not is_instance_valid(controls): return
	var source := _stack_base(s,_deck_rect(1))
	source.origin.y += deck_sheets[1].size()*SHEET_STEP + Stock.BACK_OFFSET
	var choices := []
	for i in s.rules.state.draft.size():
		var mesh: MeshInstance3D = s.shop_sources[i].mesh
		choices.append({"mesh":mesh,"goal":mesh.global_transform,"visible":mesh.visible,
			"art":s.rules.state.cards[s.rules.state.draft[i]].art,"index":s.rules.state.draft.slice(0,i).count(s.rules.state.draft[i])})
	# Use world-space travel so camera settling cannot move the tray.
	var depth: float = s.board.plane_rect(Rect2(Vector2.ZERO,s.rendered_size),FLOOR).span.y
	_opening = {"group":group,"row":_draft_row,"choices":choices,"source":source,
		"cfg":s.hover_preview.tuning.opening,
		"travel":depth*1.26,"board":s.board,"controls":controls,
		"show_controls":controls.visible}
	controls.hide()
	opening_sample(0.0,0.0,0.0,{})

# Match the hand plane before sliding under a neighbour. Keeping the old
# vertical arc until t=1 let the last print pass straight through the fan.
static func _draft_pose(from: Transform3D, goal: Transform3D, t: float) -> Transform3D:
	# Cross the busy flip zone briskly, leaving the final approach slow.
	var travel := 0.8*smoothstep(0.12,0.66,t) + 0.2*smoothstep(0.0,1.0,t)
	var pose := Flight.pose_at(from,goal,travel,0.94,true,true,1.0,0.26,0.28)
	var slide := smoothstep(0.39,0.54,travel)
	if slide <= 0.0: return pose
	var normal := goal.basis.y.normalized()
	var aligned := goal
	aligned.origin = Plane(normal,goal.origin).project(pose.origin)
	return pose.interpolate_with(aligned,slide)

static func _expose_offer(offer: Dictionary, exposed: bool) -> void:
	if offer.mesh.is_in_group(Stock.GROUP) == exposed: return
	if exposed: Stock.expose(offer.mesh,offer.art,offer.index)
	else: Stock.flatten(offer.mesh)

func opening_sample(tray: float, supports: float, draw: float, cfg: Dictionary) -> void:
	if _opening.is_empty() or not is_instance_valid(_opening.controls): return
	var market: Node3D = _opening.group
	var travel: float = _opening.travel
	# The final card must leave the stationary 1-cost pile before retreat.
	var choices: Array = _opening.choices
	var duration := maxf(1.0,cfg.get("draw_ms",1000.0))
	# The flip requires enough separation to clear a full card.
	var step := clampf(cfg.get("draw_gap",0.12),0.12,0.25)*duration
	var departure := step*(choices.size()-1)
	var retreat := maxf(1.0,cfg.get("draft_retreat_ms",420.0))
	var elapsed := draw*maxf(duration,departure+retreat)
	var incoming := smoothstep(0.0,1.0,tray)
	var exchange := smoothstep(departure,departure+retreat,elapsed)
	market.visible = tray > 0.0
	market.position = Vector3.FORWARD * travel * (1.0-incoming) + _draft_rest(cfg)*exchange
	market.position.y = sin(incoming*PI)*0.22*float(cfg.get("tray_lift",1.0))
	var row: Array = _opening.row
	var gap: float = cfg.get("support_gap",0.12)
	for i in row.size():
		var slot: Dictionary = row[i]
		var progress := clampf((supports-gap*(row.size()-1-i))/maxf(0.01,1.0-gap*(row.size()-1)),0,1)
		_expose_offer(slot,progress >= 0.73)
		slot.mesh.transform = _public_pose(slot.origin,slot.goal,progress)
	for i in choices.size():
		var choice: Dictionary = choices[i]
		var order := choices.size()-1-i
		var start := step*order
		var t := clampf((elapsed-start)/(duration-departure),0,1)
		var from: Transform3D = _opening.source
		from.origin += Vector3.UP*i*SHEET_STEP
		if t <= 0.0: from.origin += market.position
		choice.mesh.visible = market.visible or t > 0
		_expose_offer(choice,t >= 0.36)
		choice.mesh.global_transform = _draft_pose(from,choice.goal,t)

func opening_clear() -> void:
	if _opening.is_empty(): return
	var market: Node3D = _opening.group
	if is_instance_valid(market):
		market.position = _draft_rest(_opening.cfg)
		market.show()
		for slot in _opening.row:
			_expose_offer(slot,true)
			slot.mesh.transform = slot.goal
	if is_instance_valid(_opening.controls): _opening.controls.visible = _opening.show_controls
	for choice in _opening.choices:
		if not is_instance_valid(choice.mesh): continue
		_expose_offer(choice,true)
		choice.mesh.global_transform = choice.goal
		choice.mesh.visible = choice.visible
	_opening.clear()

func draft(s) -> void:
	var viewport: Vector2 = s.rendered_size
	var state = s.rules.state
	controls = Control.new()
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._at_rect(s.content,controls,Rect2(Vector2.ZERO,viewport))
	if s.on_map:
		reset_motion()
		timing = s.hover_preview.tuning.shop
		_opening_stock(s)
		_hand(s,state.draft,true,true)
		return
	var columns := 2 if viewport.x < viewport.y else 4
	var rows := 2 if columns == 2 else 1
	var h: float = minf((viewport.y-136)/(rows+0.38),viewport.x/(columns*0.80+0.55))
	var size := Vector2(h*RATIO,h)
	var mid := viewport*0.5 + Vector2(0,12)
	var bounds := Rect2(Vector2.ZERO,Vector2(h*(columns*0.80+0.42),h*(rows+0.43)))
	bounds.position = mid-bounds.size*0.5
	group = null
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
		var card = s.board.place_card(rect,art,0.41,Color.WHITE,Vector2.ZERO,null,false,true)
		var pick = s._physical_hit(controls,rect,card,s._draft_pick.bind(i) if ready else func(): pass)
		pick.name = "Draft%d" % i
		pick.accessibility_name = state.draft[i]
		pick.disabled = not ready
		s._hover_card(pick,card)
