extends RefCounted
## Desktop market presentation. Rebuild from the authoritative offers after each
## action. Keep only the previous stage and draw origin across screen rebuilds.
const Tray = preload("res://map/merchant_tray.gd")
const Bowl = preload("res://map/water_bowl.gd")
const Motion = preload("res://game_motion.gd")
const Fan = preload("res://shop_fan.gd")
const Hand = preload("res://map/hand_motion.gd")
const RATIO := 5.0 / 7.0
const FLOOR := 0.36
var group: Node3D
var controls: Control
var open := false
var folded := false
var deck_origin := Vector3.ZERO
var first_new := -1
var unit := 1.0
var center := Vector2.ZERO
var gear_area := Rect2()
var slide: Tween
var bell: Node3D
var returning := false
var timing: Dictionary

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

func _bell(s, where: Vector2) -> Node3D:
	var root := Node3D.new()
	group.add_child(root)
	root.position = s.table._project(where,FLOOR)
	var edge: Vector3 = s.table._project(where+Vector2(44*unit,0),FLOOR)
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

func _deck_plaque(s, cost: int) -> StandardMaterial3D:
	var rect := _rect((cost-2)*210,-24,104,31)
	var pose: Dictionary = s.board.plane_rect(rect,0.76)
	var size: Vector2 = pose.span
	var front := _metal(Color("#cb9955"),0.45)
	var rim := _metal(Color("#f5c473"),0.29)
	var backing := _metal(Color("#513115"),0.50)
	var root := Node3D.new()
	group.add_child(root)
	root.position = pose.origin
	for layer in 3:
		var shape := BoxMesh.new()
		var margin := float(layer)*size.y*0.12
		shape.size = Vector3(size.x-margin,0.025,size.y-margin)
		_part(root,shape,Vector3.UP*(layer-2)*0.024,[backing,rim,front][layer])
	for side in [-1.0,1.0]:
		_disk(root,size.y*0.065,0.022,Vector3(size.x*0.395*side,0.020,0),backing)
	var tag: Label = s.label(controls,"%d Water" % cost,maxi(10,roundi(15*unit)))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.add_theme_color_override("font_color",Color("#281808"))
	s._at_rect(controls,tag,rect)
	return front

func _deck_hover(draw: Button, plaque: StandardMaterial3D, top: MeshInstance3D, raised: bool) -> void:
	if draw.disabled or not is_instance_valid(top): return
	plaque.albedo_color = Color("#ffd98a") if raised else Color("#cb9955")
	if Motion.skip_visuals(): return
	var old: Tween = draw.get_meta("lift") if draw.has_meta("lift") else null
	if old and old.is_valid(): old.kill()
	var tween := draw.create_tween()
	draw.set_meta("lift",tween)
	tween.tween_property(top,"position:y",top.get_meta("deck_height") + (0.083 if raised else 0.0),0.13).set_trans(Tween.TRANS_SINE)

func build(s) -> void:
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
	unit = minf(viewport.x/1550.0, viewport.y/900.0)
	center = Vector2(viewport.x*0.5, (-6 if ready else 274)*unit)
	s.dock_rect = Rect2(Vector2.ZERO,viewport)
	group = Node3D.new()
	s.board.root.add_child(group)
	controls = Control.new()
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._at_rect(s.content,controls,s.dock_rect)
	var area := _rect(0,0,1000,442)
	var plane: Dictionary = s.board.plane_rect(area,0.29)
	var tray := Tray.make(plane.span.x,plane.span.y)
	group.add_child(tray)
	tray.position = plane.origin
	_add_shadow(s, tray, plane.span)
	var stop := Control.new()
	s._at_rect(controls,stop,area)
	if not m.workshop and not special:
		for cost in range(1,4):
			var spot := _rect((cost-2)*210,-96,112,157)
			var count: int = m.unit_decks[cost-1].size()
			var top: MeshInstance3D
			for layer in mini(7,ceili(count/4.0)):
				var back = s.board.place_card(spot,"oasis-back",FLOOR+0.035+layer*0.038,Color.WHITE,Vector2.ZERO,group)
				back.rotation.y = 0.007 * sin(float(layer*3+cost))
				top = back
			var plaque := _deck_plaque(s,cost)
			if ready: continue
			var draw := Button.new()
			draw.name = "Draw%d" % cost
			draw.flat = true
			draw.focus_mode = Control.FOCUS_NONE
			draw.disabled = not local or not m.can_draw(cost)
			draw.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			draw.tooltip_text = "%d Water units · %d remaining" % [cost,count]
			draw.pressed.connect(s._draw_units.bind(cost))
			s._at_rect(controls,draw,spot.grow(5).expand(spot.end+Vector2(0,14*unit)))
			if top:
				if not draw.disabled: s.SelectionFX.new().attach(s,top,draw)
				top.set_meta("deck_height",top.position.y)
				draw.mouse_entered.connect(_deck_hover.bind(draw,plaque,top,true))
				draw.mouse_exited.connect(_deck_hover.bind(draw,plaque,top,false))
	var offers: Array = s.rules.shop_offers()
	var start: int = 0 if special else m.hand.size()
	var count: int = offers.size()-start
	for i in count:
		var slot: int = i if special or i < count-1 else 4
		var x: float = (slot - ((count-1)*0.5 if special else 2.0))*146
		var rect := _rect(x,106,108,151)
		var index := start+i
		var private_offer: bool = special and not local
		var art: String = "oasis-back" if private_offer else state.cards[offers[index]].art
		var copies := 4 if not special and slot == 4 else 0
		for k in copies:
			s.board.place_card(rect,art,FLOOR+0.035+k*0.037,Color.WHITE,Vector2.ZERO,group)
		var mesh = s.board.place_card(rect,art,FLOOR+0.035+copies*0.037,Color.WHITE,Vector2.ZERO,group)
		if local: _offer(s,mesh,index,rect,false)
		if not private_offer:
			_plate(s,"%d" % s.rules.shop_price(offers[index]),_rect(x,184,38,23))
	if not special and not m.workshop:
		_hand(s, m.hand, local)
	var caption := "Choose a deck  ·  Draw %d of 2" % (m.draws+1)
	if ready: caption = "%d unit buys   ·   %d market buy" % [m.unit_buys,m.market_buys]
	if m.fallback and ready: caption = "Fallback   ·   %d purchase left" % m.unit_buys
	if m.workshop: caption = "Mobile Workshop   ·   %d left" % m.market_buys
	if special: caption = m.offer_source + "   ·   " + ("Free gear" if m.offer_source == "Scrap Dealer" else ("1 Water off" if m.offer_source == "The Fence" else "Buy at cost"))
	if not local: caption = "Opponent shopping"
	_plate(s,caption,_rect(0,230,300,32))
	var water: int = state.players[state.active].water
	var bowl := Bowl.make(plane.span.x*0.12,water)
	group.add_child(bowl)
	bowl.position = s.table._project(_rect(-580,85,0,0).position,0.30)
	_plate(s,"%d Water" % water,_rect(-580,159,112,30))
	if local:
		bell = _bell(s,_rect(571,95,0,0).position)
		var action: Callable = s._skip_fence if special else s._finish_order
		var ring := Button.new()
		ring.flat = true
		ring.name = "MerchantBell"
		ring.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		ring.tooltip_text = "Pass offer" if special else "Finish Shop"
		ring.pressed.connect(action)
		s._at_rect(controls,ring,_rect(571,92,94,113))
		_plate(s,ring.tooltip_text,_rect(571,159,122,30),action)
		gear_area = Rect2(viewport*Vector2(0.81,0.84),Vector2(106,72)*unit)
		var gear := _plate(s,"Gear  ·  %d" % state.players[0].gear.size(),gear_area,s._holdings.bind(0))
		gear.reparent(s.content)

	if not Motion.skip_visuals() and (entering or retract):
		_offset(s, -540.0 if entering else 280.0)
		_move(s,0,_seconds("tray_enter") if entering else _seconds("retract"),0.0 if entering else _seconds("deal"))
	elif returning and not Motion.skip_visuals():
		_offset(s,-370)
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
	if s.rules.state.market.ready() and not s.rules.can_start_purchase(0,index):
		s.board.tint_face(mesh,0,Color("#a99d8a"))
	if fan:
		s.hand_meshes[0].append({"rect":rect,"mesh":mesh})
		Hand.bind_card(hit,mesh,index)
	else:
		s.hover_preview.register(hit,mesh,RATIO,card.art)
	if s.rules.can_start_purchase(0,index):
		s._drag(hit,{"kind":"purchase","index":index},mesh)

func _hand(s,names:Array,local:bool) -> void:
	if names.is_empty(): return
	var h: float = s.card_height * s.Tabletop.L.HAND_SCALE
	var size := Vector2(h*RATIO,h)
	var fan: Dictionary = Fan.fan_row(names.size(),size.x,0.64,3.5,0.008,RATIO)
	var anchor: Vector2 = s.Tabletop.L.hand_center(s.rendered_size,h)
	if not local: anchor.y = center.y + 386*unit
	for i in names.size():
		var rect: Rect2 = Rect2(anchor+fan.centers[i]-size*0.5,size)
		var face: String = s.rules.state.cards[names[i]].art if local else "oasis-back"
		var mesh: MeshInstance3D = s.board.place_card(rect,face,0.44+i*0.044)
		mesh.rotation.y = -fan.angles[i]
		if local: _offer(s,mesh,i,rect,true)
		if first_new >= 0 and i>=first_new and not Motion.skip_visuals():
			var finish := mesh.global_transform
			var from := Transform3D(Basis.IDENTITY.scaled(mesh.scale*0.63),deck_origin)
			flight(mesh.create_tween(),mesh,from,finish,true,_seconds("deal_stagger")*(i-first_new))

func flight(tween:Tween,mesh:MeshInstance3D,from:Transform3D,to:Transform3D,dealing:bool,delay:=0.0) -> void:
	var update := func(t:float):
		var pose := from.interpolate_with(to,t)
		pose.origin.y += sin(t*PI)*0.94
		var turn := (1.0-t) if dealing else smoothstep(0.20,0.93,t)
		pose.basis = pose.basis.orthonormalized()*Basis(Vector3.BACK,PI*turn)*Basis.from_scale(pose.basis.get_scale())
		mesh.global_transform = pose
	update.call(0.0)
	tween.tween_method(update,0.0,1.0,_seconds("deal" if dealing else "purchase_flip")).set_delay(delay).set_trans(Tween.TRANS_SINE)

func prepare_draw(s,cost:int) -> void:
	first_new = s.rules.state.market.hand.size()
	deck_origin = s.table._project(_rect((cost-2)*210,-96,0,0).position,0.68)

func _offset(s,amount:float) -> void:
	var pixel_delta := Vector2(0,amount*unit)
	group.position = s.table._project(center+pixel_delta,0.29)-s.table._project(center,0.29)
	controls.position = pixel_delta

func _move(s,amount:float,seconds:float,delay:=0.0) -> Tween:
	if slide and slide.is_valid(): slide.kill()
	var start := controls.position.y/unit
	slide = group.create_tween()
	slide.tween_method(func(v): _offset(s,v),start,amount,seconds).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return slide


func start_purchase(s, card: MeshInstance3D, index:int) -> void:
	returning = true
	var kind: String = s.rules.state.cards[s.rules.shop_offers()[index]].kind
	Hand.stop(s)
	if card.get_parent()==group: card.reparent(s.board.root)
	if card.has_meta("hand_slot"):
		Hand.retract(s,card)
	else:
		for entry in s.hand_meshes[0]:
			Hand._slide(s,entry,Vector2(0,entry.rect.size.y),0.16)
	_move(s,-370,_seconds("drag_clear"))
	var location: int = s.rules.state.order.at if kind=="unit" else 3
	var quad: PackedVector2Array = s._order_target_quad(location)
	if kind == "gear":
		var r := gear_area
		quad = PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])
	var guide := preload("res://map/order_guide.gd").new()
	s.add_child(guide)
	guide.setup(s,location,quad,true)
	s.drag_guides[location] = guide
	var receiver := Control.new()
	s.add_child(receiver)
	s.order_drop_surface = receiver
	receiver.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	receiver.mouse_filter = Control.MOUSE_FILTER_STOP
	var valid := func(_point,data):
		var accepts: bool = data is Dictionary and data.kind=="purchase" and data.index==index and Geometry2D.is_point_in_polygon(s.pointer,quad) and s._can_drop(location,data)
		s.table.map_drag_target = (quad[0] + quad[2]) * 0.5 if accepts else Vector2.INF
		return accepts
	receiver.set_drag_forwarding(Callable(),valid,func(point,data):
		if valid.call(point,data): s._drop(location,data))

func cancel(s,card:MeshInstance3D,motion:Tween) -> void:
	returning = false
	_move(s,0,0.20)
	s.hover_preview.suspend_until_motion()
	Hand.restore(s,card,motion)

func leave(s) -> void:
	if Motion.skip_visuals(): return
	var blocker = s._block_motion_input()
	if is_instance_valid(bell):
		var ring := bell.create_tween()
		ring.tween_property(bell,"rotation:z",0.28,0.06)
		ring.tween_property(bell,"rotation:z",-0.12,0.10)
		ring.tween_property(bell,"rotation:z",0.0,0.10)
	for entry in s.hand_meshes[0]:
		var mesh: MeshInstance3D = entry.mesh
		s.table._stop_card_motion(mesh)
		var dest := mesh.global_transform
		dest.origin = s.table._project(Vector2(center.x,-200*unit),0.82)
		flight(mesh.create_tween(),mesh,mesh.global_transform,dest,false)
	await _move(s,-560.0,_seconds("tray_exit"),0.10).finished
	blocker.queue_free()

func finish_sale(s, card: MeshInstance3D, area: Rect2) -> void:
	if Motion.skip_visuals(): return
	var blocker = s._block_motion_input()
	var motion := card.create_tween()
	# Lower the card beneath the matched stack as it reaches the deck.
	s.board.fly_card(motion,card,area,FLOOR+0.018,0.27,0.15)
	await motion.finished
	card.hide()
	if folded: await _move(s,0,0.21).finished
	blocker.queue_free()

func start_sale(s,id:int) -> void:
	var cost: int = s.rules.sale_cost(id)
	if cost == 0: return
	if folded: _move(s,280,0.20)
	var area := _rect((cost-2)*210,-96,112,157)
	if folded: area.position.y += 280*unit
	var quad := PackedVector2Array([area.position,Vector2(area.end.x,area.position.y),area.end,Vector2(area.position.x,area.end.y)])
	var receiver := Control.new()
	s.add_child(receiver)
	s.order_drop_surface = receiver
	receiver.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var target := Panel.new()
	target.mouse_filter = Control.MOUSE_FILTER_IGNORE
	target.add_theme_stylebox_override("panel",s._style(Color("#4affdf20"),Color("#75ffe6"),3))
	s._at_rect(receiver,target,area.grow(5))
	var caption: Label = s.label(receiver,"Sell   +1 Water",15)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_stylebox_override("normal",s._style(Color("#322216"),Color("#ecc76f"),3))
	s._at_rect(receiver,caption,Rect2(area.position-Vector2(9,27)*unit,area.size*Vector2(1.16,0.18)))
	var valid := func(_point,data):
		var accepts: bool = data is Dictionary and data.kind=="sale" and data.id==id and Geometry2D.is_point_in_polygon(s.pointer,quad) and s.rules.sale_cost(id)==cost
		s.table.map_drag_target = (quad[0] + quad[2]) * 0.5 if accepts else Vector2.INF
		return accepts
	receiver.set_drag_forwarding(Callable(),valid,func(point,data):
		if valid.call(point,data): s._sell(id,area,cost))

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
