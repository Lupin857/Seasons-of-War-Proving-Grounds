extends "res://phase_table.gd"


var shop
var market_layer := Control.new()
var action_dock := HBoxContainer.new()
var offer_rects := {}
var lifted: TextureRect
var active_id := ""
var press_point := Vector2.ZERO
var active_touch := -2
var blocked := false
var stamp := ""
var round_seen := 0
var offer_controls := {}
var previous_offers := {}
var discard_control: Button

func open(host,snapshot: Dictionary) -> void:
	shop=host
	state=snapshot
	state.phase="shop"
	state.active_attacker=shop.BattleFlow.attacker(shop.rules.g)
	setup(shop.table,state,[shop._name(0),shop._name(1)],state.view_seat,"Shop",shop.BattleFlow.totals(shop.rules.g))
	play_area.add_child(market_layer)
	market_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	market_layer.mouse_filter=Control.MOUSE_FILTER_STOP
	add_child(action_dock)
	action_dock.position=Vector2(6,size.y-42)
	action_dock.size=Vector2(size.x-12,40)
	menu_requested.connect(shop._menu)
	pile_requested.connect(_pile)
	resized.connect(_resize_market)
	update_market(snapshot)

func update_market(snapshot: Dictionary) -> void:
	state=snapshot
	state.phase="shop"
	state.active_attacker=shop.BattleFlow.attacker(shop.rules.g)
	viewer=state.view_seat
	score=shop.BattleFlow.totals(shop.rules.g)
	blocked=shop.busy or state.done or (shop.versus_ai and state.turn==1)
	var key=JSON.stringify([state,blocked,score,size])
	if key==stamp: return
	stamp=key
	arrange()
	_resize_market()

func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _resize_market() -> void:
	if not is_instance_valid(shop) or not is_instance_valid(market_layer.get_parent()): return
	_end_press()
	_clear(market_layer)
	_clear(action_dock)
	offer_rects.clear()
	offer_controls.clear()
	var area=play_area.size
	var printed=Metrics.width(size)
	var gap=4.0
	var title_h=20.0
	var discard_h=35.0
	var cropped=floorf(minf(printed*Metrics.CROP_RATIO,(area.y-title_h*2-discard_h-2*gap-8)/4))
	var tray_width=3*printed+4*gap
	var tray_h=title_h+2*cropped+gap
	var total=2*tray_h+discard_h+4
	var top=(area.y-total)*.5
	var x=(area.x-tray_width)*.5
	var new_offers={}
	for row in 2:
		var y=top+row*(tray_h+discard_h+4)
		var tray=TextureRect.new()
		tray.texture=preload("res://art/bazaar-rug.webp")
		tray.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		tray.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tray.mouse_filter=Control.MOUSE_FILTER_IGNORE
		market_layer.add_child(tray)
		tray.position=Vector2(x,y)
		tray.size=Vector2(tray_width,tray_h+3)
		var shoe := Control.new()
		tray.add_child(shoe)
		shoe.position=Vector2(4,0)
		shoe.size=Vector2(27,title_h-1)
		shoe.clip_contents=true
		shoe.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var back := CardPrint.face("oasis-back",Vector2(printed,printed*Metrics.RATIO))
		shoe.add_child(back)
		var caption=text("Units" if row==0 else "Support & gear",14)
		tray.add_child(caption)
		caption.position=Vector2(36,0)
		var count=text("%d in deck" % state.deck_counts[row],11)
		tray.add_child(count)
		count.position=Vector2(tray_width-count.get_minimum_size().x-6,2)
		for index in 6:
			var coord=Vector2(x+gap+(index%3)*(printed+gap),y+title_h+floori(index/3.0)*(cropped+gap))
			var at=Rect2(coord,Vector2(printed,cropped))
			var offer=_offer_at(row,index)
			if offer.is_empty():
				var empty=Panel.new()
				market_layer.add_child(empty)
				empty.position=at.position
				empty.size=at.size
				empty.modulate.a=.22
				continue
			_offer_card(offer,at)
			new_offers[offer.id]=true
	var discard=_action(market_layer,"Discard · %d" % state.discard.size(),func():_pile(-1,"discard"))
	discard_control=discard
	discard.position=Vector2((area.x-104)*.5,top+tray_h+2)
	discard.size=Vector2(104,discard_h)
	action_dock.position=Vector2(6,size.y-42)
	action_dock.size=Vector2(size.x-12,40)
	var me: Dictionary=state.players[viewer]
	var budget:=VBoxContainer.new()
	budget.add_theme_constant_override("separation",0)
	budget.alignment=BoxContainer.ALIGNMENT_CENTER
	action_dock.add_child(budget)
	budget.add_child(text(shop.shop_turn_text(state),13))
	budget.add_child(text(shop.shop_budget_text(me),12))
	action_dock.add_spacer(false)
	var actions=_action(action_dock,"Actions",shop._holdings)
	actions.disabled=blocked
	var pass_button=_action(action_dock,"End shopping",shop._pass)
	pass_button.disabled=blocked or shop.pass_button.disabled
	pass_button.tooltip_text=shop.pass_button.tooltip_text
	if state.round!=round_seen: previous_offers={}
	for id in offer_controls:
		if previous_offers.has(id): continue
		var card: Control=offer_controls[id]
		var finish=card.position
		card.modulate.a=0
		card.position-=Vector2(0,8)
		var tween=GameMotion.tween(self).bind_node(card).set_parallel(true)
		tween.tween_property(card,"modulate:a",1.0,.2)
		tween.tween_property(card,"position",finish,.22).set_trans(Tween.TRANS_SINE)
	round_seen=state.round
	previous_offers=new_offers

func _action(parent: Control,title: String,callback: Callable) -> Button:
	var b=Button.new()
	b.text=title
	HudStyle.apply(b,"primary" if title=="End shopping" else ("surface" if parent==market_layer else "secondary"),true)
	parent.add_child(b)
	b.pressed.connect(callback)
	return b

func _offer_at(row: int,index: int) -> Dictionary:
	for offer in state.offers:
		if offer.row!=row: continue
		var slot=0 if offer.source=="supply" else int(offer.slot)+1
		if slot==index: return offer
	return {}

func _offer_card(offer: Dictionary,at: Rect2) -> void:
	var card=Button.new()
	card.flat=true
	card.clip_contents=true
	for key in ["normal","pressed","hover"]: card.add_theme_stylebox_override(key,StyleBoxEmpty.new())
	card.accessibility_name="%s · %d Water" % [offer.name,offer.price]
	if offer.get("side",false): card.accessibility_name+=" · Last chance"
	card.tooltip_text=card.accessibility_name
	market_layer.add_child(card)
	card.position=at.position
	card.size=at.size
	var art=CardPrint.face(str(offer.name),Vector2(at.size.x,at.size.x*Metrics.RATIO))
	card.add_child(art)
	offer_rects[offer.id]=at
	offer_controls[offer.id]=card
	card.gui_input.connect(_offer_input.bind(str(offer.id)))
	card.pressed.connect(func():
		if active_touch==-2 and card.has_focus() and Input.is_action_just_pressed("ui_accept"): shop._inspect(str(offer.id)))

func _offer_input(event: InputEvent,id: String) -> void:
	if blocked or active_touch!=-2 or not is_visible_in_tree(): return
	if event is InputEventScreenTouch and event.pressed:
		active_touch=event.index
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		active_touch=-1
	elif event.is_action_pressed("ui_accept"):
		shop._inspect(id)
		return
	else: return
	active_id=id
	press_point=offer_controls[id].global_position+event.position
	get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if active_id=="" or active_touch==-2: return
	if not is_visible_in_tree() or blocked or shop.inspector!=null or shop.shade!=null:
		_end_press()
		return
	var point: Vector2
	var released=false
	if event is InputEventScreenDrag and event.index==active_touch:
		point=event.position
	elif event is InputEventScreenTouch and event.index==active_touch and not event.pressed:
		point=event.position
		released=true
		if event.canceled:
			_end_press()
			return
	elif event is InputEventMouseMotion and active_touch==-1:
		point=event.position
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_end_press()
			return
	elif event is InputEventMouseButton and active_touch==-1 and event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
		point=event.position
		released=true
	else: return
	get_viewport().set_input_as_handled()
	var card: Control=offer_controls[active_id]
	if not is_instance_valid(lifted) and point.distance_to(press_point)>=8:
		lifted=card.get_node("Art").duplicate()
		add_child(lifted)
		card.modulate.a=.25
	if is_instance_valid(lifted):
		lifted.global_position=point-(press_point-card.global_position)
	if released:
		var dragged=is_instance_valid(lifted)
		var id=active_id
		_end_press()
		if dragged:
			var zone := inspector_drop(point)
			if zone in ["Offense","Defense"]:
				var options: Array=shop._options(id).filter(func(a):return a.enabled and a.get("role","")==zone)
				if options.size()==1: shop._play(str(options[0].id))
				else: shop._request_buy(id)
			elif zone=="own": shop._request_buy(id)
		else: shop._inspect(id)

func _end_press() -> void:
	if is_instance_valid(lifted):
		lifted.queue_free()
		lifted=null
	if active_id!="" and is_instance_valid(offer_controls.get(active_id)):
		offer_controls[active_id].modulate.a=1
	active_id=""
	active_touch=-2

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT: _end_press()

func _pile(seat: int,role: String) -> void:
	if shop.busy: return
	var items
	if role=="discard": items=state.discard
	elif role=="caravan": items=state.players[seat].caravan
	else: items=compact_pile(state.players[seat],role)
	shop._dialog("Discard pile" if role=="discard" else "%s · %s" % [names[seat],role.capitalize()])
	if items.is_empty():
		shop._line("Empty")
		return
	var fan := HFlowContainer.new()
	shop.content.add_child(fan)
	fan.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var printed := Metrics.width(size)
	for n in items:
		var face := Button.new()
		face.clip_contents=true
		face.flat=true
		face.accessibility_name=n
		face.tooltip_text=n
		fan.add_child(face)
		face.custom_minimum_size=Vector2(printed,printed*Metrics.RATIO)
		var art := CardPrint.face(str(n),face.custom_minimum_size)
		face.add_child(art)
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		face.pressed.connect(shop._inventory_card.bind(n,seat==viewer,role=="discard",true))

func inspector_drop(point: Vector2) -> String:
	if is_instance_valid(discard_control) and discard_control.get_global_rect().has_point(point): return "discard"
	if state.raid:
		for role in ["attack","defense"]:
			var rect: Rect2=compact_role_rects.get("%d/%s" % [viewer,role],Rect2())
			if rect.has_point(point): return "Offense" if role=="attack" else "Defense"
	if seat_rects[viewer].has_point(point) or action_dock.get_global_rect().has_point(point): return "own"
	return ""
