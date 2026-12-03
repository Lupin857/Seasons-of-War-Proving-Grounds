extends Control

const GameMotion = preload("res://game_motion.gd")

const HudStyle = preload("res://game_hud_style.gd")
const Metrics = preload("res://table_card_metrics.gd")
const CardPrint = preload("res://card_print_view.gd")
const BattleFlow = preload("res://battle_flow.gd")

var fold_amount := 0.0
var fold_tween: Tween
var compact_cards: Array[Control] = []
var seat_rects := {}
var compact_role_rects := {}
signal menu_requested
signal pile_requested(seat: int, role: String)
var table
var state: Dictionary
var names: Array
var viewer: int
var phase_name: String
var play_area := Control.new()
var chrome := Control.new()
var phone_dock := Control.new()
var dock_band := Panel.new()
var shade := ColorRect.new()
var score: Array
var last_compact := false
var short_landscape := false
var is_configured := false
var score_label: Label
var gear_names := {}
var phone_sand := TextureRect.new()

func setup(surface, snapshot: Dictionary, labels: Array, seat: int, heading: String, scores: Array) -> void:
	for entry in JSON.parse_string(FileAccess.get_file_as_string("res://catalog.json")).buildings.values():
		if entry.get("gear",false): gear_names[entry.name]=true
	table=surface
	state=snapshot
	names=labels
	viewer=seat
	phase_name=heading
	score=scores
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(phone_sand)
	phone_sand.texture=load("res://art/bazaar-sand.webp")
	phone_sand.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	phone_sand.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
	phone_sand.self_modulate=Color("#bcb6a8")
	phone_sand.mouse_filter=Control.MOUSE_FILTER_IGNORE
	phone_sand.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	shade.color=Color("#32271723")
	shade.mouse_filter=Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.visible=state.get("phase","shop")=="mobilize"
	add_child(chrome)
	chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chrome.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(play_area)
	play_area.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(phone_dock)
	phone_dock.mouse_filter=Control.MOUSE_FILTER_IGNORE
	phone_dock.add_child(dock_band)
	dock_band.mouse_filter=Control.MOUSE_FILTER_IGNORE
	dock_band.add_theme_stylebox_override("panel",HudStyle.band(0,0))
	dock_band.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dock_band.offset_left=-5
	dock_band.offset_right=5
	dock_band.offset_bottom=3
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	is_configured=true
	arrange()
	resized.connect(arrange)

func set_score(totals: Array) -> void:
	score=totals
	if is_instance_valid(score_label): score_label.text="%s  –  %s" % score

func text(words: String, point_size: int) -> Label:
	var l := Label.new()
	l.text=words
	l.add_theme_font_override("font",HudStyle.TYPE)
	l.add_theme_font_size_override("font_size",point_size)
	l.add_theme_color_override("font_color",Color("#ffecc6"))
	l.add_theme_constant_override("outline_size",1)
	l.add_theme_color_override("font_outline_color",Color("#3a302a"))
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return l

func arrange() -> void:
	if not is_configured or not is_inside_tree(): return
	for item in chrome.get_children():
		chrome.remove_child(item)
		item.queue_free()
	compact_cards.clear()
	seat_rects.clear()
	compact_role_rects.clear()
	var compact := size.x<=640 and size.y>size.x
	short_landscape=size.y<500 and size.x>size.y
	var dock_mobilize: bool=short_landscape and state.get("phase","")=="mobilize"
	last_compact=compact
	phone_dock.visible=compact or dock_mobilize
	dock_band.visible=compact
	phone_dock.position=Vector2(5,size.y-43)
	phone_dock.size=Vector2(size.x-10,40)
	phone_sand.visible=compact
	table.stock.visible=not compact
	var head := header_panel()
	head.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT if short_landscape else Control.PRESET_TOP_WIDE)
	if short_landscape: head.position=Vector2(5,4)
	var header := HBoxContainer.new()
	head.add_child(header)
	var menu := Button.new()
	HudStyle.apply(menu,"quiet",compact or short_landscape)
	HudStyle.icon(menu,"menu")
	menu.tooltip_text="Game menu"
	menu.accessibility_name="Game menu"
	menu.custom_minimum_size=Vector2(34 if short_landscape else 42,35)
	menu.pressed.connect(func(): menu_requested.emit())
	header.add_child(menu)
	var title := text("Round %d · %s" % [state.round,phase_name],13 if short_landscape else (16 if compact else 19))
	header.add_child(title)
	var score_row := header
	if short_landscape:
		var right := HBoxContainer.new()
		right.mouse_filter=Control.MOUSE_FILTER_IGNORE
		right.alignment=BoxContainer.ALIGNMENT_END
		chrome.add_child(right)
		right.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		right.offset_top=4.0
		right.offset_right=-5.0
		var score_panel := header_panel(right)
		score_row=HBoxContainer.new()
		score_panel.add_child(score_row)
	else: header.add_spacer(false)
	score_label=text("",16)
	score_row.add_child(score_label)
	set_score(score)
	score_row.add_child(text("First to %d" % BattleFlow.target(state),12))
	for seat in 2:
		if compact: compact_seat(seat)
		else: desktop_seat(seat)
	var top := 92.0 if compact else clampf(size.y*.22,90.0,205.0)
	var bottom := 101.0 if compact else clampf(size.y*.19,66.0,180.0)
	if dock_mobilize:
		top=size.y*.206
		bottom=size.y*.218
	play_area.position=Vector2(5 if compact else size.x*.07,top)
	play_area.size=Vector2(size.x-2*play_area.position.x,maxf(60,size.y-top-bottom))

	set_caravan_fold(fold_amount)

func header_panel(parent: Control=chrome) -> PanelContainer:
	var panel := PanelContainer.new()
	HudStyle.bar(panel)
	var frame: StyleBoxFlat=panel.get_theme_stylebox("panel").duplicate()
	frame.content_margin_top=2
	frame.content_margin_bottom=2
	panel.add_theme_stylebox_override("panel",frame)
	parent.add_child(panel)
	return panel

func set_caravan_fold(amount: float) -> void:
	fold_amount=clampf(amount,0,1)
	if table.has_method("set_caravan_fold"): table.set_caravan_fold(fold_amount)
	for mask in compact_cards:
		var art: TextureRect=mask.get_node_or_null("Art")
		if art==null: continue
		if not mask.has_meta("full_slice"):
			mask.set_meta("full_slice",mask.size)
			var shader:=ShaderMaterial.new()
			shader.shader=preload("res://caravan_tab.gdshader")
			art.material=shader
		var home: Vector2=mask.get_meta("mask_home")
		var original: Vector2=mask.get_meta("full_slice")
		var near: bool=mask.get_meta("seat")==viewer
		var trim:=original.y*(1.0-Metrics.CROP_RATIO/Metrics.RATIO)*fold_amount
		mask.position=home+Vector2.DOWN*(trim if near else 0.0)
		mask.size=Vector2(original.x,original.y-trim)
		var full_art: Vector2=art.get_meta("mask_home",art.position)
		art.position=full_art
		art.material.set_shader_parameter("slice_top",-full_art.y/maxf(1,art.size.y))
		art.material.set_shader_parameter("slice_height",original.y/maxf(1,art.size.y))
		art.material.set_shader_parameter("caravan_fold",fold_amount)

func animate_caravan_fold(amount: float) -> void:
	if fold_tween and fold_tween.is_valid(): fold_tween.kill()
	fold_tween=GameMotion.tween(self).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	fold_tween.tween_method(set_caravan_fold,fold_amount,amount,GameMotion.duration("caravan_fold",Metrics.FOLD_TIME))
	await fold_tween.finished

func compact_seat(seat: int) -> void:
	var player: Dictionary=state.players[seat]
	var mine := seat==viewer
	var in_shop: bool=state.get("phase","")=="shop"
	var strip := Panel.new()
	var skin := StyleBoxFlat.new()
	skin.bg_color=Color("#403a30f1")
	skin.border_color=Color("#dab162") if in_shop and seat==state.turn else Color("#75644f")
	skin.set_border_width_all(2 if in_shop and seat==state.turn else 1)
	strip.add_theme_stylebox_override("panel",skin)
	chrome.add_child(strip)
	strip.position=Vector2(0,size.y-97 if mine else 40)
	strip.size=Vector2(size.x,53)
	seat_rects[seat]=strip.get_rect()
	var label := text(str(names[seat]),11)
	strip.add_child(label)
	label.position=Vector2(5,1)
	var slots: Array=table._caravan_slots(player)
	var limit := maxi(5,slots.size())
	var roles := []
	if state.raid and in_shop: roles=["attack","defense","deck"]
	elif state.raid: roles=["defense" if seat==int(state.active_attacker) else "attack"]
	elif in_shop: roles=["hand","deck"]
	elif state.get("phase","")=="mobilize" and not mine: roles=["hidden"]
	var pocket := 41.0
	var pool_width := minf(size.x*.63,size.x-61-pocket*roles.size())
	var cell := (pool_width-8)/limit
	var printed := Metrics.width(size)
	for index in limit:
		var title := str(slots[index]) if index<slots.size() else ""
		var mask := _compact_tile(strip,seat,"caravan",title,Vector2(4+cell*index,17),Vector2(cell-2,33),printed)
		if title:
			mask.set_meta("card_name",title)
			mask.set_meta("seat",seat)
			mask.set_meta("mask_home",mask.position)
			compact_cards.append(mask)
	for i in roles.size():
		var role: String=roles[i]
		var title := ""
		if role=="hand":
			for owned in player.owned:
				if gear_names.has(owned): title=owned
		elif role!="hidden":
			var pile: Array=compact_pile(player,role)
			if not pile.is_empty(): title=str(pile.back())
		else: title="oasis-back"
		var mask := _compact_tile(strip,seat,role,title,Vector2(pool_width+3+i*pocket,16),Vector2(pocket-3,34),printed)
		compact_role_rects["%d/%s" % [seat,role]]=mask.get_global_rect()
		var caption := text({"attack":"Offense","defense":"Defense","deck":"Deck","hand":"Hand","hidden":"Secret"}[role],10)
		mask.add_child(caption)
		caption.position=Vector2(1,16)
	var purse := text("%d Water" % player.water,12)
	strip.add_child(purse)
	purse.position=Vector2(size.x-purse.get_minimum_size().x-6,23)

func compact_pile(player: Dictionary,role: String) -> Array:
	if role=="hand":
		var gear := []
		for n in player.owned:
			if gear_names.has(n):
				for copy in int(player.owned[n]): gear.append(n)
		return gear
	if role=="deck" and not state.raid:
		var deck: Array=player.deck+player.bought
		return deck.filter(func(n):return not gear_names.has(n))
	return table._pile_cards(player,role)

func _compact_tile(parent: Control,seat: int,role: String,title: String,at: Vector2,bounds: Vector2,printed: float) -> Control:
	var mask := Panel.new()
	var edge := StyleBoxFlat.new()
	edge.bg_color=Color("#332f29")
	edge.border_color=Color("#a39173")
	edge.set_border_width_all(1)
	edge.set_corner_radius_all(3)
	mask.add_theme_stylebox_override("panel",edge)
	parent.add_child(mask)
	mask.position=at
	mask.size=bounds
	mask.clip_contents=true
	if not title.is_empty():
		var art := CardPrint.face(title,Vector2(printed,printed*Metrics.RATIO),state.get("phase","shop")!="shop")
		mask.add_child(art)
		art.position=Vector2((bounds.x-printed)*.5,-printed*.14)
		art.set_meta("mask_home",art.position)
	var target := Button.new()
	target.flat=true
	target.accessibility_name="%s · %s" % [names[seat],title if title else role.capitalize()]
	target.tooltip_text=target.accessibility_name
	for style in ["normal","pressed","hover"]: target.add_theme_stylebox_override(style,StyleBoxEmpty.new())
	target.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
	mask.add_child(target)
	target.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	target.disabled=role=="hidden"
	if not target.disabled: target.pressed.connect(func(): pile_requested.emit(seat,role))
	return mask

func public_button(row: Control, seat: int, role: String, title: String) -> Button:
	var b := Button.new()
	b.text=title
	b.add_theme_font_size_override("font_size",12)
	var style := StyleBoxFlat.new()
	style.bg_color=Color("#3e3937e8")
	style.set_corner_radius_all(4)
	style.content_margin_left=5
	style.content_margin_right=5
	for key in ["normal","pressed","hover"]: b.add_theme_stylebox_override(key,style)
	b.pressed.connect(func(): pile_requested.emit(seat,role))
	row.add_child(b)
	return b

func desktop_seat(seat: int) -> void:
	var roles := ["caravan"]
	if state.raid: roles.append("defense" if seat==int(state.active_attacker) else "attack")
	for role in roles:
		var at: Vector3=table._owner_pos(seat,role)
		var near: Vector2=table.cam.unproject_position(at+Vector3(-.65,0,-.87))
		var far: Vector2=table.cam.unproject_position(at+Vector3(6.1 if role=="caravan" else .65,0,.87))
		var hit := Button.new()
		hit.flat=true
		for draw_state in ["normal","hover","pressed"]: hit.add_theme_stylebox_override(draw_state,StyleBoxEmpty.new())
		hit.position=near
		hit.size=far-near
		hit.accessibility_name="%s · %s" % [names[seat],role.capitalize()]
		hit.tooltip_text=hit.accessibility_name
		hit.pressed.connect(func(): pile_requested.emit(seat,role))
		chrome.add_child(hit)

func caravan_center(seat: int, card_name: String) -> Vector2:
	if last_compact:
		for mask in compact_cards:
			if mask.get_meta("seat")==seat and mask.get_meta("card_name")==card_name:
				return mask.get_global_rect().get_center()
	else:
		for pick in table.picks:
			if pick.get("seat",-1)==seat and pick.get("name","")==card_name and is_instance_valid(pick.get("node")):
				var physical: Node3D=pick.node
				var center: Vector3=physical.global_position-Vector3.BACK*fold_amount*.5*(table.FACE_SIZE.y-table.FACE_SIZE.x*Metrics.CROP_RATIO)
				return table.cam.unproject_position(center)
	return Vector2.INF
