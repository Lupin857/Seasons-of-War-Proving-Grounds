extends Control

signal reading_started

const Hud = preload("res://game_hud_style.gd")
const SEATS := [Color("#a0cfde"),Color("#efb69c")]
const COMPACT_SPACE := 110.0

var catalog: Dictionary
var glossary: Dictionary
var frame: Dictionary
var notes: Array
var columns := {}
var folded := {}
var sources := {}
var wires: Array = []
var slots: Array = []
var names: Array
var tip: PanelContainer
var active_keyword := ""
var wire_layer := Node2D.new()
var number_curve := RegEx.new()
var requested := false
var support_anchor := Callable()
var compact := false
var rail_area := Rect2()

func setup(cards: Dictionary, players: Array, reference: Dictionary = {}) -> void :
	mouse_filter = MOUSE_FILTER_IGNORE
	catalog = cards
	names = players
	glossary = reference if not reference.is_empty() else JSON.parse_string(FileAccess.get_file_as_string("res://inspect_keywords.json"))
	number_curve.compile("[0-9]+(?:/[0-9]+)+")
	add_child(wire_layer)
	wire_layer.draw.connect(_draw_wires)

func show_frame(snapshot: Dictionary, board_slots: Array, short: bool, enabled: bool, side_rail := Rect2()) -> void:
	var changed := not is_same(frame,snapshot)
	frame=snapshot
	slots=board_slots
	compact=short
	rail_area=side_rail
	requested=enabled
	if changed: folded.clear()
	notes=frame.get("notes",[])
	hide_tip()
	for node in columns.values():
		remove_child(node)
		node.queue_free()
	columns.clear()
	wires.clear()
	wire_layer.queue_redraw()
	if not requested or notes.is_empty() or slots[0].is_empty(): return
	sources.clear()
	for seat in 2:
		var side: Dictionary=frame.snap[seat]
		for zone in 3:
			var members: Array=side.deck if zone==0 else side.grave
			if zone==1: members=[side.charge] if side.charge else []
			for card in members: sources[card.uid]={"card":card,"zone":zone,"seat":seat}
	for note in notes: _add_note(note)
	wire_layer.queue_redraw.call_deferred()

func _note_key(note: Dictionary) -> String:
	return "%d/%s/%s/%s" % [note.seat,note.kind,note.source,note.uid]

func _add_note(note: Dictionary) -> void:
	var seat:=int(note.seat)
	var pos: Vector2=_anchor(note)
	var column_id: String
	var right: bool
	if rail_area.has_area():
		right=true
		column_id="rail"
	elif compact:
		right=seat==1
		column_id=str(seat)
	else:
		var source: Dictionary=sources.get(note.uid,{})
		if source:
			right=(source.zone!=0) if seat==0 else (source.zone==0)
		else:
			right=pos.x>size.x*.5
		column_id="%d/%d" % [seat,int(right)]
	var column: ScrollContainer=columns.get(column_id)
	if not column:
		column=ScrollContainer.new()
		columns[column_id]=column
		column.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		column.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
		add_child(column)
		var w:=maxf(85,minf(220,slots[0][0].position.x-13))
		var y:=3.0 if seat==1 else size.y*.50
		var h:=size.y*.49-5.0
		if compact:
			w=(size.x-12)*.5
			if not notes.any(func(other): return int(other.seat)!=seat):
				w=minf(size.x-12,300.0)
			y=1
			h=COMPACT_SPACE-4
		column.position=Vector2(size.x-w-3 if right else 3,y)
		column.size=Vector2(w,h)
		if rail_area.has_area():
			column.position=rail_area.position
			column.size=rail_area.size
		var stack:=VBoxContainer.new()
		stack.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		stack.add_theme_constant_override("separation",4)
		column.add_child(stack)
		column.get_v_scroll_bar().value_changed.connect(func(_v): wire_layer.queue_redraw())
	var panel:=PanelContainer.new()
	var plate:=StyleBoxFlat.new()
	plate.bg_color=Hud.OXIDE
	plate.border_color=SEATS[seat].darkened(.35)
	plate.border_width_left=2
	plate.content_margin_left=8
	plate.content_margin_right=8
	plate.content_margin_top=4
	plate.content_margin_bottom=5
	panel.add_theme_stylebox_override("panel",plate)
	column.get_child(0).add_child(panel)
	var group:=VBoxContainer.new()
	panel.add_child(group)
	group.add_theme_constant_override("separation",0)
	var title:=str(note.source)
	var host: Dictionary=sources.get(note.uid,{}).get("card",{})
	if note.kind=="gear" and host: title+=" · "+str(host.name)
	if host.get("copy","") and note.kind=="unit": title+=" as "+str(host.copy)
	var toggle:=Button.new()
	group.add_child(toggle)
	toggle.flat=true
	toggle.alignment=HORIZONTAL_ALIGNMENT_LEFT
	toggle.text=title
	toggle.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	toggle.tooltip_text=title
	_style_word(toggle,SEATS[seat],15)
	var key:=_note_key(note)
	var details:=VBoxContainer.new()
	group.add_child(details)
	var crowded:bool=(compact and notes.filter(func(n):return n.seat==seat).size()>1) or (rail_area.has_area() and notes.size()>1)
	details.visible=not folded.get(key,crowded)
	toggle.pressed.connect(func():
		reading_started.emit()
		details.visible=not details.visible
		folded[key]=not details.visible
		hide_tip()
		wire_layer.queue_redraw.call_deferred())
	var card_name:=str(host.get("copy","")) if note.kind=="unit" else ""
	if card_name=="": card_name=str(note.source)
	var text:=rules_for(note,card_name)
	_decorate(details,text,card_name)
	var targets:=PackedStringArray()
	for uid in note.get("targets",[]):
		var unit: Dictionary=sources.get(uid,{}).get("card",{})
		if unit and uid!=note.uid and not targets.has(unit.name): targets.append(unit.name)
	if note.kind=="shield" and host and targets.is_empty(): targets.append(host.name)
	if not targets.is_empty():
		var target:=Label.new()
		target.text="Targets "+", ".join(targets)
		target.add_theme_font_override("font",Hud.TYPE)
		target.add_theme_font_size_override("font_size",14)
		target.add_theme_color_override("font_color",SEATS[seat])
		target.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		details.add_child(target)
	wires.append({"note":note,"panel":panel,"column":column,"right":right})

func rules_for(note: Dictionary, card_name: String) -> String:
	if note.kind=="shield": return glossary.entries["c:Shield"].text
	var data: Dictionary=catalog.get(card_name,{})
	var text:=str(data.get("text",""))
	if note.kind=="miracle":
		var marker:="deck: "
		if marker in text: text=text.get_slice(marker,1).get_slice(" After the battle",0)
		else: text=str(data.get("sh",text)).trim_prefix("battle: ").capitalize()
	var found:=number_curve.search_all(text)
	found.reverse()
	for match_value in found:
		var values:=match_value.get_string().split("/")
		var level:=clampi(int(note.get("level",1))-1,0,values.size()-1)
		text=text.left(match_value.get_start())+values[level]+text.substr(match_value.get_end())
	return text

func _regex_literal(word: String) -> String:
	for c in ["\\",".","?","+","*","|","(",")","{","}","[","]","^","$"]:
		word=word.replace(c,"\\"+c)
	return word

func _decorate(parent: Control, text: String, card_name: String) -> void:
	var terms: Dictionary={}
	var chosen: Array=glossary.cards.get(card_name,[]).duplicate()
	for k in ["Reveal","Charge","Overrun","Lethal","Token","Gear","c:Shield","c:Training","c:Armament"]:
		if not chosen.has(k): chosen.append(k)
	for key in chosen:
		var entry: Dictionary=glossary.entries.get(key,{})
		if entry.is_empty(): continue
		for alias in str(entry.name).split(" / "):
			terms[alias.to_lower()]=key
	var words:=terms.keys()
	words.sort_custom(func(a,b):return a.length()>b.length())
	var parts:=PackedStringArray()
	for word in words: parts.append(_regex_literal(word))
	var regex:=RegEx.new()
	regex.compile("(?i)\\b("+ "|".join(parts) + ")(?:s)?\\b")
	var flow:=HFlowContainer.new()
	flow.add_theme_constant_override("h_separation",3)
	flow.add_theme_constant_override("v_separation",0)
	parent.add_child(flow)
	var cursor:=0
	for found in regex.search_all(text):
		_words(flow,text.substr(cursor,found.get_start()-cursor))
		var key: String=terms[found.get_string(1).to_lower()]
		var token:=Button.new()
		token.flat=true
		var end:=int(found.get_end())
		while end<text.length() and text[end] in [".",",",":","!","?",")",";"]: end+=1
		token.text=text.substr(found.get_start(),end-found.get_start())
		_style_word(token,Color("#f4d394"),14)
		token.mouse_default_cursor_shape=Control.CURSOR_HELP
		token.accessibility_name="Definition: "+token.text
		flow.add_child(token)
		token.mouse_entered.connect(_show_tip.bind(key,token))
		token.mouse_exited.connect(_hide_if.bind(key))
		token.focus_entered.connect(_show_tip.bind(key,token))
		token.focus_exited.connect(_hide_if.bind(key))
		token.pressed.connect(_show_tip.bind(key,token))
		cursor=end
	_words(flow,text.substr(cursor))

func _words(parent: Control,text: String) -> void:
	for word in text.split(" ",false):
		var label:=Label.new()
		label.text=word
		label.add_theme_font_override("font",Hud.TYPE)
		label.add_theme_font_size_override("font_size",14)
		label.add_theme_color_override("font_color",Hud.CREAM)
		label.mouse_filter=MOUSE_FILTER_IGNORE
		parent.add_child(label)

func _style_word(button: Button,tint: Color,point_size: int) -> void:
	button.add_theme_font_override("font",Hud.TYPE)
	button.add_theme_font_size_override("font_size",point_size)
	for mode in ["normal","pressed","hover"]: button.add_theme_stylebox_override(mode,StyleBoxEmpty.new())
	for state in ["font_color","font_hover_color","font_pressed_color"]: button.add_theme_color_override(state,tint)

func _show_tip(key: String,token: Button) -> void:
	if not is_instance_valid(token): return
	reading_started.emit()
	hide_tip()
	var item: Dictionary=glossary.entries[key]
	tip=PanelContainer.new()
	add_child(tip)
	tip.z_index=12
	Hud.bar(tip)
	var content:=VBoxContainer.new()
	tip.add_child(content)
	var title:=Label.new()
	title.text=item.name
	title.add_theme_font_override("font",Hud.TYPE)
	title.add_theme_color_override("font_color",Hud.BRASS)
	content.add_child(title)
	var body:=Label.new()
	body.text=item.text
	body.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size.x=minf(206,size.x-44)
	body.add_theme_font_override("font",Hud.TYPE)
	body.add_theme_font_size_override("font_size",15)
	content.add_child(body)
	active_keyword=key
	tip.reset_size()
	var local:=token.global_position-global_position
	var x:=clampf(local.x,2,maxf(2,size.x-tip.size.x-2))
	var y:=local.y+token.size.y+4
	if y+tip.size.y>size.y: y=maxf(0,local.y-tip.size.y-4)
	tip.position=Vector2(x,y)
	tip.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed: hide_tip())

func _hide_if(key:String) -> void:
	if active_keyword==key: hide_tip()

func hide_tip() -> void:
	if is_instance_valid(tip):
		remove_child(tip)
		tip.queue_free()
	tip=null
	active_keyword=""

func _anchor(note:Dictionary) -> Vector2:
	var source: Dictionary=sources.get(note.uid,{})
	if not source.is_empty():
		var anchor:Rect2=slots[source.seat][source.zone]
		return anchor.get_center()+Vector2(anchor.size.x*.39,-anchor.size.y*.32) if note.kind in ["gear","shield"] else anchor.get_center()
	if note.kind=="building" and support_anchor.is_valid():
		var point:Variant=support_anchor.call(note.seat,note.source)
		if point is Vector2 and point.is_finite(): return point-global_position
	return Vector2(size.x*.19,0 if note.seat==1 else size.y)

func _draw_wires() -> void:
	for item in wires:
		var panel:PanelContainer=item.panel
		if not is_instance_valid(panel) or not item.column.get_global_rect().intersects(panel.get_global_rect()): continue
		var anchor:=_anchor(item.note)
		var panel_rect:=panel.get_global_rect()
		var edge:=panel_rect.get_center()-global_position
		edge.x+=(1 if not item.right else -1)*panel_rect.size.x*.5
		if compact:
			edge=Vector2(panel_rect.get_center().x,panel_rect.end.y)-global_position
			edge.y=minf(COMPACT_SPACE-4,edge.y)
		var bend:=(anchor+edge)*.5+Vector2((edge.y-anchor.y)*.1,(anchor.x-edge.x)*.1)
		var count:=maxi(3,int(anchor.distance_to(edge)/7.0))
		var ink:Color=SEATS[item.note.seat].darkened(.5)
		ink.a=.87
		for i in count:
			var f:=float(i)/count
			wire_layer.draw_circle(anchor.bezier_interpolate(bend,bend,edge,f),1.4,ink)
