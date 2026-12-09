extends PanelContainer

const GameMotion = preload("res://game_motion.gd")

signal changed
signal locked
const HudStyle = preload("res://game_hud_style.gd")
const Metrics = preload("res://table_card_metrics.gd")
const CardPrint = preload("res://card_print_view.gd")
const Draft = preload("res://mobilize_draft.gd")
const GOLD := Color("#e8c07b")
const CREAM := Color("#f7ead2")
var model: Draft
var caption: String
var deck_title: String
var lock_label: String
var miracles_enabled: bool
var layout: VBoxContainer
var overlay: ColorRect
var stacks: Array = []
var panels: Array = []
var widths: Array = []
var message: Label
var deck_scroll: ScrollContainer
var touch_id := -1
var touch_card: Button
var touch_start := Vector2.ZERO
var touch_last := Vector2.ZERO
var touch_scroll := false
var touch_held := false
var touch_serial := 0
var suppress_emulated_until := 0
var drop_sound:=AudioStreamPlayer.new()
var gather_face: Button
var entrance_pending := true
var locked_for_animation := false
var motion_layer := Node2D.new()
var flyer: Button
var dragged_card: Button
var drag_origin := {}
var grab_delta := Vector2.ZERO
var landing := {}
var landed_move := false
var insertion := Line2D.new()
var current_slot := {}
var glossary: Dictionary
var lock_button: Button
var action_row: HBoxContainer
var waiting := false
var active_hover: Button
var bench_scroll: ScrollContainer

func _exit_tree() -> void:
	drop_sound.stop()
	drop_sound.stream=null

func present(draft: Draft, heading: String, title: String, lock_text: String, miracles: bool, handoff: String = "", reference: Dictionary = {}) -> void :
	add_child(drop_sound)
	if DisplayServer.get_name() != "headless":
		drop_sound.stream = preload("res://sounds/drop.wav")
	drop_sound.volume_db = -10
	add_child(motion_layer)
	motion_layer.z_index = 30
	motion_layer.add_child(insertion)
	insertion.width = 3.0
	insertion.default_color = GOLD
	insertion.hide()
	model = draft
	glossary = reference if not reference.is_empty() else JSON.parse_string(FileAccess.get_file_as_string("res://inspect_keywords.json"))
	caption = heading
	deck_title = title
	lock_label = lock_text
	miracles_enabled = miracles
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_stylebox_override("panel", box(Color.TRANSPARENT, Color.TRANSPARENT, 5))
	if handoff.is_empty(): render_editor()
	else:
		var center: = CenterContainer.new()
		add_child(center)
		var group: = VBoxContainer.new()
		center.add_child(group)
		label(group, caption, 18, GOLD)
		label(group, "Pass the device to " + handoff, 32)
		button(group, "I’m %s, show my army" % handoff, func():
			remove_child(center)
			center.queue_free()
			render_editor())
	resized.connect(_resize_cards)

func box(fill: Color, stroke: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color=fill
	style.border_color=stroke
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_top=margin
	style.content_margin_bottom=margin
	style.content_margin_left=margin
	style.content_margin_right=margin
	return style

func label(parent: Control, words: String, font_size := 16, color := CREAM) -> Label:
	var item := Label.new()
	item.text=words
	item.add_theme_font_override("font",HudStyle.TYPE)
	item.add_theme_font_size_override("font_size",font_size)
	item.add_theme_color_override("font_color",color)
	item.add_theme_constant_override("outline_size",2)
	item.add_theme_color_override("font_outline_color",Color("#282019"))
	item.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(item)
	return item

func button(parent: Control, words: String, action: Callable) -> Button:
	var item := Button.new()
	item.text=words
	HudStyle.apply(item,"surface",get_viewport_rect().size.x<=640)
	parent.add_child(item)
	item.pressed.connect(action)
	return item

func column(row: HBoxContainer, weight: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio=weight
	panel.add_theme_stylebox_override("panel",box(Color.TRANSPARENT,Color.TRANSPARENT,2))
	row.add_child(panel)
	var group := VBoxContainer.new()
	panel.add_child(group)
	return group

func render_editor() -> void:
	var scrolls := [0,0]
	if is_instance_valid(action_row) and action_row.get_parent()!=layout:
		action_row.get_parent().remove_child(action_row)
		action_row.queue_free()
	if is_instance_valid(layout):
		scrolls=[deck_scroll.scroll_vertical,bench_scroll.scroll_vertical]
		remove_child(layout)
		layout.queue_free()
	stacks.clear()
	widths.clear()
	panels.clear()
	layout=VBoxContainer.new()
	layout.add_theme_constant_override("separation",8)
	add_child(layout)
	var row := HBoxContainer.new()
	var wide := get_viewport_rect().size.x>720
	row.add_theme_constant_override("separation",20 if wide else 4)
	row.size_flags_vertical=Control.SIZE_EXPAND_FILL
	layout.add_child(row)
	for side in 2:
		var group := column(row,.45 if wide and side==0 else 1.0)
		label(group,deck_title if side==0 else "Bench",17 if size.x<=640 or get_viewport_rect().size.y<500 else 22)
		if side==0:
			var limits := []
			for key in ["units","rec","arm","sh","tr"]:
				if model.limit(key)>0:
					var title: String = {"units":"Units","rec":"Drifters"}.get(key,Draft.TOKENS.get(key,""))
					limits.append("%s %d/%d" % [title,model.used(key),model.limit(key)])
			var info := label(group," · ".join(limits),12 if size.x<=640 else 14)
			info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
			var vanguard := ""
			for unit in model.deck:
				if not model.cards[unit.name].has("bat"):
					vanguard=unit.name
					break
			var lead := label(group,"%s fights first" % vanguard if not vanguard.is_empty() else "No units deployed",15,GOLD)
			lead.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		elif not model.bench().is_empty():
			var help_line := label(group,"Drag units into the deck. Drop gear or tokens on a unit.",13)
			help_line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
		group.add_child(scroll)
		if side==0: deck_scroll=scroll
		else: bench_scroll=scroll
		var pile := Control.new()
		pile.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		pile.size_flags_vertical=Control.SIZE_EXPAND_FILL
		scroll.add_child(pile)
		stacks.append(pile)
		panels.append(scroll)
		scroll.resized.connect(_resize_cards,CONNECT_DEFERRED)
		widths.append(0.0)
		var target := {"side":side,"index":0 if side==0 else -1}
		set_drop(pile,target)
		set_drop(scroll,target)
		if side==0 and model.deck.size()>1:
			label(group,"Drag to reorder · 1 fights first",12,GOLD)
		if side==1 and miracles_enabled:
			var mir_row := HFlowContainer.new()
			group.add_child(mir_row)
			label(mir_row,"Miracles",14,GOLD)
			for i in model.player.miracles.size():
				var n: String=model.player.miracles[i]
				var card: Dictionary=model.cards[n]
				if card.has("arm") or card.has("tr") or card.has("rec"):
					button(mir_row,n+(" · Ready" if i in model.ready else ""),func():
						inspect({"type":"miracle","name":n,"index":i}))
			mir_row.visible=mir_row.get_child_count()>1
	message=label(layout,model.error,16,Color("#ffc387"))
	message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	message.visible=not model.error.is_empty()
	var footer := HBoxContainer.new()
	action_row=footer
	layout.add_child(footer)
	var help := button(footer,"?",func(): inspect({"type":"help"}))
	help.tooltip_text="How to Mobilize"
	help.custom_minimum_size=Vector2(40,40)
	if miracles_enabled:
		var spent_names := []
		for at in model.spent_miracles(): spent_names.append(model.player.miracles[at])
		if not spent_names.is_empty():
			var spend := label(footer,"Uses "+", ".join(spent_names),14,GOLD)
			spend.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
			spend.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var spacer := Control.new()
	spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var lock := button(footer,lock_label,func():
		if locked_for_animation or waiting: return
		model.error=model.lock_error()
		if model.error.is_empty(): locked.emit()
		else: render_editor())
	lock_button=lock
	lock.disabled=locked_for_animation or waiting
	var viewport_size := get_viewport_rect().size
	HudStyle.apply(lock,"primary",viewport_size.x<=640 or viewport_size.y<500)
	HudStyle.icon(lock,"lock")
	lock.custom_minimum_size.y=40
	_resize_cards.call_deferred()
	deck_scroll.set_deferred("scroll_vertical",scrolls[0])
	bench_scroll.set_deferred("scroll_vertical",scrolls[1])

func _resize_cards() -> void:
	if stacks.is_empty(): return
	if is_instance_valid(action_row):
		var shell=get_parent().get_parent()
		if shell!=null and "phone_dock" in shell:
			var dock: Control=shell.phone_dock if shell.last_compact or shell.short_landscape else layout
			if action_row.get_parent()!=dock:
				action_row.reparent(dock,false)
				if dock!=layout: action_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in 2:
		var area: Vector2=panels[side].size
		if area.x<24 or area.y<20: continue
		var w := Metrics.width(get_viewport_rect().size)
		if widths[side]==w and stacks[side].get_meta("area",Vector2.ZERO)==area: continue
		stacks[side].set_meta("area",area)
		widths[side]=w
		build_pile(side,w)
	if entrance_pending and widths.all(func(w): return w>0):
		entrance_pending=false
		enter_piles.call_deferred()

func build_pile(side: int, w: float) -> void:
	var pile: Control=stacks[side]
	for child in pile.get_children():
		pile.remove_child(child)
		child.queue_free()
	var items := []
	if side==0:
		var no := 0
		for at in model.deck.size():
			var u: Dictionary=model.deck[at]
			var spell: bool=model.cards[u.name].has("bat")
			if not spell: no+=1
			items.push_front({"type":"unit","name":u.name,"index":at,"side":side,"no":"*" if spell else str(no)})
	else:
		for n in model.bench():
			items.append({"type":"attachment" if n in Draft.TOKENS or model.cards[n].get("gear",false) else "unit","name":n,"index":-1,"side":side})
	if items.is_empty():
		var empty := label(pile,"Drag units here from the bench" if side==0 else "Everything is in your deck",15)
		empty.position=Vector2(6,12)
	var y := 4.0
	var height := w*Metrics.RATIO
	var area: Vector2=panels[side].size
	var desktop := get_viewport_rect().size.x>640
	var tucks_count := 0
	if side==0:
		for u in model.deck: tucks_count+=int(u.arm)+int(u.sh)+int(u.tr)+int(u.has("gear"))
	var strips := maxi(0,items.size()-1)
	var shown_height:=height
	if height+12+(strips+tucks_count*.62)*w*.11>area.y:
		shown_height=w*Metrics.CROP_RATIO
	var band := clampf((area.y-shown_height-12.0)/maxf(1.0,strips+tucks_count*.62),w*.11,w*.36)
	var left := 26.0 if desktop and side==0 else maxf(4,(area.x-w)*.5)
	if side==1 and desktop:
		var pitch := w*.62
		var cols := maxi(1,floori((area.x-w-22.0)/pitch)+1)
		var row_count := ceili(float(items.size())/cols)
		shown_height=height if row_count*height+(row_count-1)*16+12<=area.y else w*Metrics.CROP_RATIO
		for j in items.size():
			var row: int=floori(float(j)/cols)
			var count := mini(cols,items.size()-row*cols)
			var index := j%cols
			var offset := float(index)-(count-1)*.5
			var center_x := (area.x-w)*.5
			var top := 14.0
			var pos := Vector2(center_x+offset*pitch,top+row*(shown_height+16)+offset*offset*w*.012)
			var button_node:=card_button(pile,items[j],pos,Vector2(w,height),shown_height)
			button_node.pivot_offset=Vector2(w*.5,height*.85)
			button_node.rotation_degrees=clampf(offset*6,-18,18)
			button_node.set_meta("rotation_at_rest",button_node.rotation)
		pile.custom_minimum_size.y=minf(area.y,8.0) if items.is_empty() else row_count*(shown_height+18)+16
		return
	for item in items:
		var at: int=item.index
		var x := maxf(21,left) if side==0 else left
		if at>=0:
			var unit: Dictionary=model.deck[at]
			var tucks := []
			if unit.has("gear"): tucks.append(unit.gear)
			tucks.append_array(unit.get("extra",[]))
			for kind in Draft.TOKENS:
				for i in int(unit.get(kind,0)): tucks.append(kind)
			for i in tucks.size():
				var attached := {"type":"attachment","name":tucks[i],"index":at,"side":side}
				card_button(pile,attached,Vector2(x-mini(4,tucks.size()-i)*4,y),Vector2(w,height),shown_height)
				y+=band*.62
		card_button(pile,item,Vector2(x,y),Vector2(w,height),shown_height)
		if side==0:
			var marker := label(pile,item.no,16,Color("#282418") if item.no=="1" else GOLD)
			marker.position=Vector2(x-22,y+4)
			marker.size=Vector2(18,20)
			marker.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
			marker.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
			if item.no=="1":
				marker.add_theme_stylebox_override("normal",box(GOLD,Color("#76572d"),0))
				marker.add_theme_constant_override("outline_size",0)
			marker.set_meta("rest",marker.position)
		y+=band
	pile.custom_minimum_size.y=maxf(shown_height,y+shown_height-band+6)

func card_button(parent: Control, item: Dictionary, pos: Vector2, extent: Vector2, shown_height: float) -> Button:
	var n: String = item.name
	var card: = Button.new()
	card.clip_contents = shown_height < extent.y - 0.01
	card.flat = true
	for interaction in ["normal", "hover", "pressed", "disabled"]:
		card.add_theme_stylebox_override(interaction, StyleBoxEmpty.new())
	card.position = pos
	card.set_meta("rest", pos)
	card.set_meta("item", item)
	card.size = Vector2(extent.x, shown_height)
	card.tooltip_text = Draft.TOKENS.get(n, n)
	card.accessibility_name = card.tooltip_text
	parent.add_child(card)
	var shadow: = Panel.new()
	var edge: = box(Color("#34281d"), Color("#56422d"), 0)
	edge.set_corner_radius_all(roundi(extent.x * 0.05))
	edge.shadow_color = Color("#20170e80")
	edge.shadow_size = 3
	edge.shadow_offset = Vector2(1, 2)
	shadow.add_theme_stylebox_override("panel", edge)
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shadow.size = extent
	card.add_child(shadow)
	var print_face: = _face(n, extent)
	card.add_child(print_face)
	card.set_meta("printed_size", extent)
	var tag: = ""
	if item.side == 1 and model.available(n) > 1: tag = "×%d" % model.available(n)
	if item.side == 0 and item.type == "unit" and model.cards[n].group == "units":
		var unit: Dictionary = model.deck[item.index]
		tag = "?" if n == "Foolish Wanderer" else str(model.power(unit))
		if model.level(unit) > 1: tag += " · Lv %d" % model.level(unit)
	if tag != "":
		var chip: = PanelContainer.new()
		chip.add_theme_stylebox_override("panel", box(Color("#26302e"), GOLD, 3))
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(chip)
		label(chip, tag, 15)
		chip.position = Vector2(extent.x - chip.get_combined_minimum_size().x - 5, 4)
	card.pressed.connect( func(): inspect(item))
	card.set_drag_forwarding( func(grab):
		if locked_for_animation or waiting: return null
		if not _has_drag_destination(item):
			_shake_card(card)
			return null
		var ghost: = Control.new()
		var preview: = copy_face(card, true)
		preview.position = - grab
		ghost.add_child(preview)
		card.set_drag_preview(ghost)
		begin_drag(card, item, grab)
		return item, func(at, data): return can_drop(item, at, data, extent),
		func(at, data): drop(item, at, data, extent))
	card.mouse_entered.connect( func(): _preview_hover(card))
	card.mouse_exited.connect( func(): _leave_hover(card))
	return card

func set_drop(control: Control, target: Dictionary) -> void:
	control.set_drag_forwarding(Callable(),func(at,data): return can_drop(target,at,data,Vector2.ZERO),
		func(at,data): drop(target,at,data,Vector2.ZERO))

func drop(target: Dictionary, at: Vector2, item: Dictionary, extent: Vector2) -> void :
	var index: int = item.index
	var n: String = item.name
	landing = item.duplicate()
	model.error = ""
	if target.side == 1:
		if index < 0:
			if not target.has("name") or n == target.name: return
			model.bench_order = model.bench()
			model.bench_order.erase(n)
			var pos: = model.bench_order.find(target.name)
			model.bench_order.insert(maxi(0, pos + int(at.x > extent.x * 0.5)), n)
		elif item.type == "attachment": model.detach(n, index)
		elif _can_bench(index): model.deck.remove_at(index)
		landing.index = -1
		landing.side = 1
	elif item.type == "attachment":
		if extent == Vector2.ZERO: return
		if not model.attach(n, int(target.index), index):
			refresh()
			return
		landing.index = target.index
		landing.side = 0
	else:
		var insert: = slot_for(target, at, extent)
		if index < 0:
			if model.add(n, insert):
				landing.index = insert
				landing.side = 0
		else:
			var unit: Dictionary = model.deck.pop_at(index)
			if index < insert: insert -= 1
			insert = clampi(insert, 0, model.deck.size())
			model.deck.insert(insert, unit)
			landing.index = insert
	landed_move = model.error.is_empty()
	refresh()

func refresh() -> void:
	changed.emit()
	render_editor()

func dismiss() -> void:
	if is_instance_valid(action_row): action_row.show()
	if is_instance_valid(overlay):
		remove_child(overlay)
		overlay.queue_free()
		overlay=null

func inspect(item: Dictionary) -> void :
	if locked_for_animation or waiting: return
	dismiss()
	if is_instance_valid(action_row): action_row.hide()
	overlay = ColorRect.new()
	overlay.color = Color("#121815ee")
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center: = CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel: = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", box(Color("#29332f"), GOLD, 14))
	center.add_child(panel)
	var scroll: = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(minf(420.0, size.x - 60), minf(580.0, size.y - 85))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var group: = VBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(group)
	button(group, "Close", dismiss)
	if item.type == "help":
		label(group, "Mobilize", 25, GOLD)
		var help: = label(group, "Set your deck in secret. The full card at the bottom fights first. Drag cards to reorder or move them between your deck and the bench. Drag gear and tokens onto a unit, or back to the bench. Tap a card to read it and see its actions.")
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		return
	var n: String = item.name
	label(group, Draft.TOKENS.get(n, n), 22, GOLD)
	var picture: = _face(n, Vector2.ZERO)
	picture.custom_minimum_size.y = minf(295, size.y * 0.38)
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	group.add_child(picture)
	var description: String = {"arm": "+1 power", "sh": "Blocks a hit", "tr": "+1 level"}.get(n, str(model.cards.get(n, {}).get("text", "")))
	label(group, description).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var index: int = item.index
	if item.type == "miracle":
		option(group, "Return to hand" if index in model.ready else "Ready miracle", func(): model.toggle_miracle(index))
	elif item.type == "attachment":
		if index >= 0: option(group, "Return to bench", func(): model.detach(n, index))
		for i in model.deck.size():
			if model.cards[model.deck[i].name].group == "units" and i != index:
				option(group, "Attach to %d · %s" % [i + 1, model.deck[i].name], func(): model.attach(n, i, index))
	elif index < 0: option(group, "Add to deck", func(): model.add(n, 0))
	else:
		if _can_bench(index): option(group, "Move to bench", func(): model.deck.remove_at(index))
		if index > 0: option(group, "Move toward front", func():
			var unit = model.deck.pop_at(index)
			model.deck.insert(index - 1, unit))
		if index < model.deck.size() - 1: option(group, "Move toward back", func():
			var unit = model.deck.pop_at(index)
			model.deck.insert(index + 1, unit))
		var u: Dictionary = model.deck[index]
		if u.arm or u.sh or u.tr or u.has("gear"):
			option(group, "Take off tokens and gear", func():
				for kind in Draft.TOKENS: u[kind] = 0
				u.erase("gear")
				u.erase("extra"))

	var keywords: Array = glossary.cards.get(n, [])
	if not keywords.is_empty():
		var terms: = HFlowContainer.new()
		group.add_child(terms)
		var definition: = label(group, "", 15)
		definition.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		definition.hide()
		for key in keywords:
			var entry: Dictionary = glossary.entries[key]
			var reveal: = func():
				definition.text = entry.name + "  " + entry.text
				definition.show()
			var term: = button(terms, entry.name, reveal)
			term.tooltip_text = entry.text
			term.mouse_entered.connect(reveal)

func option(group: Control, text: String, action: Callable) -> void:
	button(group,text,func():
		model.error=""
		action.call()
		dismiss()
		refresh())

func _unhandled_key_input(event: InputEvent) -> void:
	if not waiting and is_instance_valid(overlay) and event.is_action_pressed("ui_cancel"):
		dismiss()
		get_viewport().set_input_as_handled()

func _preview_hover(card: Button) -> void :
	if locked_for_animation or is_instance_valid(dragged_card) or get_viewport_rect().size.x <= 640 or get_viewport().gui_is_dragging() or is_instance_valid(overlay): return
	if is_instance_valid(active_hover) and active_hover != card: _leave_hover(active_hover)
	active_hover = card
	var pile: = card.get_parent()
	card.set_meta("child_at_rest", card.get_index())
	pile.move_child(card, pile.get_child_count() - 1)
	card.z_index = 5
	card.rotation = 0
	card.modulate = Color(1.06, 1.06, 1.06)
	var rest: Vector2 = card.get_meta("rest")
	var side: int = card.get_meta("item").side
	var visible_height: float = panels[side].size.y
	if side == 0:
		var pointer: = Vector2(pile.get_local_mouse_position())
		var live_y: = clampf(pointer.y - card.size.y * 0.36, 0, maxf(0, visible_height - card.size.y))
		var above: = minf(0, live_y - rest.y - 8)
		var below: = maxf(0, live_y + card.size.y - rest.y - card.size.x * 0.24)
		for other in pile.get_children():
			if other == card or not other.has_meta("rest"): continue
			var old: Vector2 = other.get_meta("rest")
			var y: = live_y + 4 if other is Label and absf(old.y - 4 - rest.y) < 1 else old.y + (above if old.y <= rest.y + 4 else below)
			_hover_position(other, Vector2(old.x, y))
		_hover_position(card, Vector2(rest.x, live_y))
	else: _hover_position(card, Vector2(rest.x, clampf(rest.y - 7, 0, maxf(0, visible_height - card.size.y))))

func _hover_position(card: Control, point: Vector2, animate: = true) -> void :
	var prior: Tween = card.get_meta("hover_motion", null)
	if prior and prior.is_valid(): prior.kill()
	if animate:
		var motion: = GameMotion.tween(self).bind_node(card)
		card.set_meta("hover_motion", motion)
		motion.tween_property(card, "position", point, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else: card.position = point

func _leave_hover(card: Button, animate: = true) -> void :
	if card != active_hover: return
	active_hover = null
	card.z_index = 0
	card.rotation = card.get_meta("rotation_at_rest", 0.0)
	card.modulate = Color.WHITE
	var pile: = card.get_parent()
	if not is_instance_valid(pile): return
	if card.has_meta("child_at_rest"): pile.move_child(card, mini(card.get_meta("child_at_rest"), pile.get_child_count() - 1))
	for other in pile.get_children():
		if other.has_meta("rest"): _hover_position(other, other.get_meta("rest"), animate)

func set_waiting(enabled: bool) -> void:
	waiting=enabled
	if not enabled:
		for child in motion_layer.get_children():
			if child is Button: child.queue_free()
	dismiss()
	if enabled:
		if is_instance_valid(action_row): action_row.hide()
		overlay=ColorRect.new()
		overlay.color=Color("#231c1599")
		add_child(overlay)
		overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var center:=CenterContainer.new()
		overlay.add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		label(center,"Rival is choosing a formation…",18,GOLD)

func cards_on_mat() -> Array:
	var all := []
	for pile in stacks:
		for node in pile.get_children():
			if node is Button: all.append(node)
	return all

func copy_face(card: Button, full_print := false) -> Button:
	var face := card.duplicate(0) as Button
	face.mouse_filter=Control.MOUSE_FILTER_IGNORE
	face.focus_mode=Control.FOCUS_NONE
	face.modulate=Color.WHITE
	face.rotation=0
	if full_print:
		face.size=card.get_meta("printed_size",card.size)
		face.clip_contents=false
	return face

func deck_anchor(item: Dictionary, printed: Vector2) -> Vector2:
	var shell=get_parent().get_parent()
	if shell!=null and "viewer" in shell:
		var seat: int=shell.viewer
		var role := "deck"
		if item.side==0 and shell.state.raid:
			role="attack" if seat==int(shell.state.active_attacker) else "defense"
		if shell.last_compact:
			var rect: Rect2=shell.seat_rects.get(seat,Rect2())
			if rect.has_area():
				return rect.position+Vector2(rect.size.x*.76,rect.size.y*.55)-global_position-printed*.5
		else:
			var center: Vector2=shell.table.cam.unproject_position(shell.table._owner_pos(seat,role))
			return center-global_position-printed*.5
	return Vector2(size.x*(.32 if item.side==0 else .76),size.y+24)

func enter_piles() -> void:
	if not is_inside_tree() or waiting: return
	var cards := cards_on_mat()
	if cards.is_empty(): return
	locked_for_animation=true
	if is_instance_valid(lock_button): lock_button.disabled=true
	var anim := GameMotion.tween(self).set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var seconds := GameMotion.duration("mobilize_entry",.29)
	for i in cards.size():
		var card: Button=cards[i]
		var copy:=copy_face(card,true)
		motion_layer.add_child(copy)
		copy.position=deck_anchor(card.get_meta("item"),card.size)
		copy.rotation=-.07
		card.modulate.a=0
		var destination:=card.global_position-global_position
		var delay := minf(.12,i*.012)
		var arc := 16.0 if card.get_meta("item").side==1 else 0.0
		flight(anim,copy,destination,seconds,delay,arc)
		anim.tween_property(copy,"rotation",card.rotation,seconds*(.27/.29)).set_delay(delay)
		anim.tween_callback(_reveal_landed.bind(copy.get_instance_id(),card.get_instance_id())).set_delay(delay+seconds)
	anim.chain().tween_callback(func():
		locked_for_animation=false
		if is_instance_valid(lock_button): lock_button.disabled=false)

func flight(anim: Tween, face: Control, destination: Vector2, duration: float, delay: float, lift: float) -> void :
	var start: = face.position
	anim.tween_method( func(t: float):
		var eased := smoothstep(0.0, 1.0, t)
		var remaining := 1.0 - eased
		var arc := sin(PI * t)
		face.position = start.lerp(destination, 1.0 - remaining * remaining) + Vector2.UP * arc * arc * lift
		, 0.0, 1.0, duration).set_trans(Tween.TRANS_LINEAR).set_delay(delay)

func _reveal_landed(copy_id: int, card_id: int) -> void:
	var card=instance_from_id(card_id)
	var copy=instance_from_id(copy_id)
	if is_instance_valid(card): card.modulate.a=1
	if is_instance_valid(copy): copy.queue_free()

func gather() -> void:
	locked_for_animation=true
	if is_instance_valid(lock_button): lock_button.disabled=true
	if is_instance_valid(active_hover): _leave_hover(active_hover)
	var cards := cards_on_mat()
	if cards.is_empty(): return
	var anchor:=Vector2.ZERO
	var top_card: Button
	for card: Button in cards:
		var item: Dictionary=card.get_meta("item")
		if item.side==0 and item.type=="unit" and (top_card==null or item.index<top_card.get_meta("item").index):
			top_card=card
	if is_instance_valid(top_card): anchor=top_card.global_position-global_position
	var anim := GameMotion.tween(self).set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	var seconds := GameMotion.duration("mobilize_gather",.30)
	for i in cards.size():
		var card: Button=cards[i]
		var item: Dictionary=card.get_meta("item")
		var copy:=copy_face(card,true)
		motion_layer.add_child(copy)
		copy.position=card.global_position-global_position
		copy.rotation=card.rotation
		card.modulate.a=0
		var destination:=anchor if item.side==0 else deck_anchor(item,card.size)
		var delay := minf(.11,i*.014)
		flight(anim,copy,destination,seconds,delay,25.0 if item.side==1 else 0.0)
		anim.tween_property(copy,"rotation",0,seconds*(.28/.30)).set_delay(delay)
		if card==top_card:
			copy.z_index=4
			gather_face=copy
		else: anim.tween_property(copy,"modulate:a",0,seconds/3.0).set_delay(delay+seconds*(.23/.30))
	for pile in stacks:
		for child in pile.get_children():
			if child is Label: anim.tween_property(child,"modulate:a",0,seconds*.6)
	await anim.finished

func begin_drag(card: Button, item: Dictionary, grab: Vector2) -> void :
	if is_instance_valid(active_hover): _leave_hover(active_hover, false)
	if is_instance_valid(flyer): flyer.queue_free()
	dragged_card = card
	drag_origin = item.duplicate()
	landing = {}
	landed_move = false
	grab_delta = grab
	flyer = copy_face(card, true)
	motion_layer.add_child(flyer)
	flyer.hide()
	card.modulate.a = 0.0

func _has_drag_destination(item: Dictionary) -> bool:
	if item.side == 0:
		return item.type == "attachment" or not model.map_battle or model.deck.size() > 1
	if model.bench().size() > 1: return true
	if item.type == "unit": return model.add_error(item.name).is_empty()
	for index in model.deck.size():
		if model.attachment_error(item.name, index).is_empty(): return true
	return false

func _shake_card(card: Button) -> void :
	if is_instance_valid(active_hover): _leave_hover(active_hover, false)
	var rest: Vector2 = card.get_meta("rest")
	var motion: = GameMotion.tween(self).bind_node(card)
	card.set_meta("hover_motion", motion)
	motion.tween_method( func(t: float): card.position = rest + Vector2.RIGHT * 8.0 * GameMotion.rejection_offset(t), 0.0, 1.0, 0.3)

func slot_for(target: Dictionary, at: Vector2, extent: Vector2) -> int:
	var insert: int=target.index
	if extent!=Vector2.ZERO:
		var highest := extent.y if insert==0 else maxf(14,extent.x*.26)
		if at.y<highest*.5: insert+=1
	return clampi(insert,0,model.deck.size())

# Map battles bench only Drifters from hand; committed units must fight.
func _can_bench(index: int) -> bool:
	if not model.map_battle: return true
	return index >= 0 and index < model.deck.size() and not model.deck[index].has("map_id")

func can_drop(target: Dictionary, at: Vector2, data, extent: Vector2) -> bool:
	if not data is Dictionary or not data.has("side") or locked_for_animation: return false
	if target.side == 1 and data.side == 0 and data.type == "unit" and not _can_bench(int(data.get("index", -1))): return false
	if not is_instance_valid(dragged_card): return true
	var slot: = {"side": target.side, "index": slot_for(target, at, extent), "name": target.get("name", "")}
	if current_slot == slot: return true
	current_slot = slot
	insertion.hide()
	for c in cards_on_mat():
		var item: Dictionary = c.get_meta("item")
		c.position = c.get_meta("rest")
		if c != dragged_card: c.modulate = Color.WHITE
		if target.side == 0 and data.type == "unit" and item.side == 0:
			c.position.y += -7 if item.index >= slot.index else 7
		elif target.side == 1 and data.side == 1 and item.side == 1 and item.name != data.name and item.name == target.get("name", ""):
			c.position.x += 9
		elif c != dragged_card and data.type == "attachment" and target.side == 0 and extent != Vector2.ZERO and item.side == 0 and item.index == target.index and item.type == "unit":
			var highlighter: = Color("#fff1be") if model.cards[item.name].group == "units" else Color("#db978c")
			c.modulate = highlighter
			var corner: Vector2 = c.global_position - global_position
			insertion.points = PackedVector2Array([corner, corner + Vector2(c.size.x, 0), corner + c.size, corner + Vector2(0, c.size.y), corner])
			insertion.show()
	if data.type == "unit" and target.side == 0:
		var visible_cards: Array = cards_on_mat().filter( func(c): return c.get_meta("item").side == 0 and c.get_meta("item").type == "unit")
		if not visible_cards.is_empty():
			var adjacent: Button = visible_cards[clampi(visible_cards.size() - slot.index, 0, visible_cards.size() - 1)]
			var point: = adjacent.global_position - global_position
			if slot.index == 0: point.y += adjacent.size.y
			insertion.points = PackedVector2Array([point, point + Vector2(adjacent.size.x, 0)])
			insertion.show()
	return true

func _notification(what: int) -> void:
	if what==NOTIFICATION_DRAG_END and is_instance_valid(flyer): finish_drag.call_deferred()

func finish_drag(release_pos: = Vector2.INF) -> void :
	if not is_inside_tree() or not is_instance_valid(flyer): return
	current_slot = {}
	insertion.hide()
	_resize_cards()
	var key: = landing if not landing.is_empty() else drag_origin
	var target: Button
	for c in cards_on_mat():
		c.position = c.get_meta("rest")
		c.modulate = Color.WHITE
		var item: Dictionary = c.get_meta("item")
		if item.side == key.side and item.index == key.index and item.name == key.name: target = c
	dragged_card = null
	var face: = flyer
	flyer = null
	if not is_instance_valid(target):
		face.queue_free()
		return
	var endpoint: = target.global_position - global_position
	face.position = (get_local_mouse_position() if release_pos == Vector2.INF else release_pos - global_position) - grab_delta
	face.show()
	target.modulate.a = 0.0
	var anim: = GameMotion.tween(self).set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	flight(anim, face, endpoint, 0.22, 0.0, 12.0)
	anim.tween_property(face, "rotation", target.rotation, 0.22)
	anim.tween_property(face, "size", target.size, 0.22)
	var target_id: = target.get_instance_id()
	var moved: = landed_move
	anim.chain().tween_callback( func():
		if moved and drop_sound.stream: drop_sound.play()
		face.queue_free()
		var still_here = instance_from_id(target_id)
		if is_instance_valid(still_here): still_here.modulate = Color.WHITE)

func _touch_target(point: Vector2) -> Button:
	for side in panels.size():
		if not panels[side].get_global_rect().has_point(point): continue
		var children=stacks[side].get_children()
		children.reverse()
		for card in children:
			if card is Button and card.has_meta("item"):
				var local: Vector2=card.get_global_transform().affine_inverse()*point
				if Rect2(Vector2.ZERO,card.size).has_point(local): return card
	return null

func _hold_touch(serial: int) -> void :
	await get_tree().create_timer(0.2).timeout
	if not is_inside_tree() or serial != touch_serial or touch_scroll or not is_instance_valid(touch_card): return
	if not _has_drag_destination(touch_card.get_meta("item")):
		_shake_card(touch_card)
		touch_scroll = true
		return
	touch_held = true
	begin_drag(touch_card, touch_card.get_meta("item"), touch_start - touch_card.global_position)
	flyer.position = touch_last - global_position - grab_delta
	flyer.show()

func _input(event: InputEvent) -> void:
	if event is InputEventMouse and event.device==InputEvent.DEVICE_ID_EMULATION and Time.get_ticks_msec()<suppress_emulated_until:
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch and event.pressed:
		if waiting or locked_for_animation or is_instance_valid(overlay) or touch_id>=0: return
		var hit:=_touch_target(event.position)
		if hit==null: return
		touch_id=event.index
		touch_start=event.position
		touch_last=touch_start
		touch_card=hit
		touch_scroll=false
		touch_held=false
		touch_serial+=1
		_hold_touch(touch_serial)
	elif event is InputEventScreenDrag and event.index==touch_id and touch_id>=0:
		if touch_held:
			flyer.position=event.position-global_position-grab_delta
			var target:=_touch_target(event.position)
			if target!=null:
				can_drop(target.get_meta("item"),event.position-target.global_position,drag_origin,target.size)
		elif is_instance_valid(touch_card) and (touch_scroll or event.position.distance_to(touch_start)>=9):
			touch_scroll=true
			var scroll: ScrollContainer=panels[touch_card.get_meta("item").side]
			scroll.scroll_vertical-=roundi(event.position.y-touch_last.y)
		touch_last=event.position
	elif event is InputEventScreenTouch and not event.pressed and event.index==touch_id and touch_id>=0:
		touch_id=-1
		touch_serial+=1
		if touch_held and is_instance_valid(flyer):
			var target:=_touch_target(event.position)
			if not event.canceled:
				if target!=null: drop(target.get_meta("item"),event.position-target.global_position,drag_origin,target.size)
				else:
					for side in panels.size():
						if panels[side].get_global_rect().has_point(event.position):
							drop({"side":side,"index":0},Vector2.ZERO,drag_origin,Vector2.ZERO)
							break
			finish_drag.call_deferred(event.position)
		elif not touch_scroll and not event.canceled and is_instance_valid(touch_card):
			inspect(touch_card.get_meta("item"))
		touch_card=null
	else: return
	suppress_emulated_until=Time.get_ticks_msec()+150
	get_viewport().set_input_as_handled()
func _face(name: String, extent: Vector2) -> TextureRect:
	var art: Texture2D
	if model.map_battle and model.cards.get(name, {}).has("map_art"): art = load(model.cards[name].map_art)
	return CardPrint.face(Draft.TOKENS.get(name, name), extent, true, art)
