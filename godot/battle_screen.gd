extends Control

const GameMotion = preload("res://game_motion.gd")

signal proceed
signal score_changed(totals: Array)

const Wounds = preload("res://battle_wounds.gd")
const Notes = preload("res://battle_notes.gd")
const Hud = preload("res://game_hud_style.gd")
const Metrics = preload("res://table_card_metrics.gd")
const CardPrint = preload("res://card_print_view.gd")
const Flow = preload("res://battle_flow.gd")
const INK := Color("#192522")
const PAPER := Color("#f7ead2")
const GOLD := Color("#e3bd76")
const MUTED := Color("#c8c6b4")
const SEATS := [Color("#9bc9d3"), Color("#edb096")]
const ZONES := ["Deck","Charge","Defeated"]
const CLASH_WINDUP := .12
const CLASH_RUSH := .11
const CLASH_CONTACT := CLASH_WINDUP + CLASH_RUSH
const ABILITY_CONTACT := .12
const GRAVE_TRAVEL := .52
const GRAVE_GAP := .26

const TOKENS := {"arm":"Might","sh":"Shield","tr":"Training"}

var game: Dictionary
var player_names: Array
var cards: Dictionary
var frames: Array
var step := 0
var auto_play := false
var speed := 1
var timer := Timer.new()
var motion_tracks: Array[Tween] = []
var wound_tracks: Array[Wounds] = []
var waiting_for_motion := false
var entrance_active := false
var entrance_started := false
var sound := AudioStreamPlayer.new()
var clips := {}
var board := Control.new()
var ink_layer := Control.new()
var self_boost := RegEx.new()
var dock := PanelContainer.new()
var dock_body := VBoxContainer.new()
var header := HBoxContainer.new()
var footer := HBoxContainer.new()
var phone_dock: Control
var step_number := Label.new()
var step_track := ProgressBar.new()
var status := Label.new()
var notice := Label.new()
var back_button: Button
var next_button: Button
var auto_button: Button
var speed_button: Button
var continue_button: Button
var external_confirmation := false

func can_return_to_map() -> bool:
	return step == frames.size()-1 and not entrance_active and not waiting_for_motion and not is_instance_valid(popup)
var popup: ColorRect
var printed_size := Vector2.ZERO
var tuck_step := 0.0
var slot_rects: Array = [[],[]]
var slot_faces: Array = [[],[]]
var ghosts := Control.new()
var note_layer := Notes.new()
var show_ability_notes := true
var show_ink := true
var play_sounds := true
var note_preferences := ConfigFile.new()

func present(state: Dictionary, names: Array, catalog: Dictionary, reference: Dictionary = {}) -> void :
	game = state
	player_names = names
	cards = catalog
	frames = game.battle.frames
	step = 0
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	self_boost.compile("^(.+?) gives \\1 ([0-9]+ .+)\\.$")
	ink_layer.name = "BattleInk"
	ink_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ink_layer.clip_contents = true
	add_child(ink_layer)
	add_child(board)
	board.clip_contents = true
	add_child(ghosts)
	ghosts.clip_contents = true
	ghosts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghosts.z_index = 2
	add_child(note_layer)
	note_layer.z_index = 2
	note_layer.setup(cards, names, reference)
	note_layer.reading_started.connect(_pause_playback)
	if note_preferences.load("user://battle_playback.cfg") == OK:
		show_ability_notes = bool(note_preferences.get_value("playback", "ability_notes", true))
	show_ability_notes = GameMotion.enabled("battle_notes", show_ability_notes)
	show_ink = GameMotion.enabled("battle_ink", true)
	play_sounds = GameMotion.enabled("battle_sounds", true)
	if get_parent() and get_parent().get_parent() and get_parent().get_parent().has_method("caravan_center"):
		note_layer.support_anchor = get_parent().get_parent().caravan_center
	add_child(dock)
	Hud.bar(dock)


	var dock_content: = Control.new()
	dock_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.add_child(dock_content)
	dock_content.add_child(dock_body)
	dock_body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dock_body.add_theme_constant_override("separation", 4)
	dock_body.add_child(header)
	step_number.add_theme_color_override("font_color", MUTED)
	step_number.add_theme_font_size_override("font_size", 13)
	step_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(step_number)
	header.add_theme_constant_override("separation", 10)
	header.add_child(status)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.add_theme_color_override("font_color", GOLD)
	status.add_theme_font_override("font", Hud.TYPE)
	status.add_theme_font_size_override("font_size", 18)
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(footer)
	dock_body.add_child(notice)
	notice.add_theme_color_override("font_color", PAPER)
	notice.add_theme_font_override("font", Hud.TYPE)
	notice.add_theme_font_size_override("font_size", 15)
	notice.add_theme_constant_override("line_spacing", -2)
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.max_lines_visible = 2
	notice.mouse_filter = Control.MOUSE_FILTER_STOP
	notice.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	notice.gui_input.connect( func(event):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed: _notes())
	dock_content.add_child(step_track)
	step_track.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	step_track.offset_top = -2
	step_track.show_percentage = false
	step_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	step_track.max_value = frames.size()
	step_track.add_theme_stylebox_override("background", Hud.rule(Color("#73644953")))
	step_track.add_theme_stylebox_override("fill", Hud.rule(GOLD))
	footer.add_theme_constant_override("separation", 4)
	back_button = _button(footer, "Back", func(): _seek(step - 1))
	back_button.tooltip_text = "Previous step"
	back_button.accessibility_name = back_button.tooltip_text
	next_button = _button(footer, "Next step", func(): _seek(step + 1), "primary")
	continue_button = _button(footer, "Continue", func(): proceed.emit(), "primary")
	for advance in [next_button, continue_button]:
		advance.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		advance.custom_minimum_size.x = 111
	var divider: = VSeparator.new()
	var line: = StyleBoxLine.new()
	line.color = Color("#a8905e6e")
	line.vertical = true
	divider.add_theme_stylebox_override("separator", line)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(divider)
	auto_button = _button(footer, "Play", _toggle_auto)
	speed_button = _button(footer, "1×", _cycle_speed, "quiet")
	speed_button.tooltip_text = "Change playback speed"
	var more: = _button(footer, "More", _playback_menu)
	more.text = ""
	more.tooltip_text = "Playback options and chronicle"
	more.accessibility_name = more.tooltip_text
	Hud.icon(more, "more")
	Hud.icon(back_button, "back")
	Hud.icon(next_button, "next")
	Hud.icon(continue_button, "next")
	add_child(sound)
	for caption in ["clash", "hit", "ko"]:
		var path: = "res://sounds/%s.wav" % caption
		if ResourceLoader.exists(path): clips[caption] = load(path)
	add_child(timer)
	timer.one_shot = true
	timer.timeout.connect(_auto_step)
	resized.connect(_on_resize)
	_draw_step()

func _on_resize() -> void:
	_cancel_motion()
	_fit()
	if entrance_started: _finish_entrance()
	if not frames.is_empty(): _draw_ink(frames[step], _places(frames[step]), false)
	if auto_play: _schedule_next()

func _panel(fill: Color, border: Color, padding := 4) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(5)
	box.content_margin_left = padding
	box.content_margin_top = padding
	box.content_margin_right = padding
	box.content_margin_bottom = padding
	return box

func _label(words: String, pixels: int, tint := PAPER) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_override("font",Hud.TYPE)
	label.add_theme_color_override("font_color",tint)
	label.add_theme_font_size_override("font_size",pixels)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _button(parent: Control, words: String, action: Callable, role := "secondary") -> Button:
	var button := Button.new()
	button.text = words
	Hud.apply(button,role,true)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func visible_scores() -> Array:
	var totals := Flow.totals(game)
	if step < frames.size()-1:
		if game.raid and int(game.get("bout",0)) == 1:
			for side in 2: totals[side] -= game.raid_points[side]
		elif not game.raid and game.battle.winner >= 0:
			totals[game.battle.winner] -= 1
	return totals

func _draw_step() -> void :
	var frame: Dictionary = frames[step]
	var last: = step == frames.size() - 1
	step_number.text = "%d / %d" % [step + 1, frames.size()]
	step_track.value = step + 1
	status.text = _result_title() if last else str(frame.label)
	var notes: = _player_text("  ·  ".join(frame.lines))
	var brief: = _player_text(_brief_line(str(frame.lines[0]))) if not frame.lines.is_empty() else ""
	if frame.lines.size() > 1:
		var more: int = frame.lines.size() - 1
		brief += "  ·  %d more %s" % [more, "effect" if more == 1 else "effects"]
	notice.text = _result_detail() if last else brief
	if game.get("map_mode", false) and not last:
		notice.text = "%s · %s" % [game.get("battlefield", "Battlefield"), brief]
	notice.tooltip_text = notes if not last else notice.text
	back_button.disabled = step == 0
	next_button.disabled = last
	next_button.visible = not last
	continue_button.visible = last and not external_confirmation
	if last:
		auto_play = false
		timer.stop()
	_transport_state()
	continue_button.text = "Return to map" if game.get("map_mode", false) else {"counterattack": "Counterattack", "shop": "Next Shop", "new_game": "New match"}[Flow.next_action(game)]
	score_changed.emit(visible_scores())
	_fit()

func _transport_state() -> void:
	var last := step==frames.size()-1
	auto_button.text = "Replay" if last else ("Pause" if auto_play else "Play")
	auto_button.tooltip_text = "Replay fight" if last else ("Pause playback" if auto_play else "Play battle automatically")
	auto_button.accessibility_name = auto_button.tooltip_text
	Hud.icon(auto_button,"replay" if last else ("pause" if auto_play else "play"))
	speed_button.text = "%d×" % speed
	speed_button.visible=not last and size.x>=333

func _brief_line(line: String) -> String:
	var match_value:=self_boost.search(line)
	if match_value==null: return line
	var unit:=match_value.get_string(1)
	for player in player_names:
		unit=unit.trim_prefix(str(player)+"’s ").trim_prefix(str(player)+"'s ")
	return "%s gains %s." % [unit,match_value.get_string(2)]

func _player_text(line: String) -> String:
	return line.replace("You’s ","Your ").replace("You's ","Your ")

func _fit() -> void:
	if frames.is_empty() or size.x < 10.0 or size.y < 10.0: return
	var viewport_extent:=get_viewport_rect().size
	var rail:=viewport_extent.x>viewport_extent.y*1.35 and viewport_extent.y<=460.0 and size.x>560
	var narrow := size.x<680 and not rail
	var shell := get_parent().get_parent() if get_parent() else null
	if is_instance_valid(shell) and "phone_dock" in shell: phone_dock=shell.phone_dock
	var outside := narrow and is_instance_valid(phone_dock) and phone_dock.visible
	var compact_transport := rail or size.x<410
	back_button.text="" if compact_transport else "Back"
	back_button.custom_minimum_size.x=34 if compact_transport else 0
	var transport_parent:Control=phone_dock if outside else (dock_body if narrow or rail else header)
	if footer.get_parent()!=transport_parent:
		footer.reparent(transport_parent,false)
		if outside: footer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	footer.alignment=BoxContainer.ALIGNMENT_CENTER if outside else BoxContainer.ALIGNMENT_BEGIN
	speed_button.visible=step<frames.size()-1 and size.x>=333
	var dock_width := size.x-6 if narrow else clampf(size.x*.75,630.0,760.0)
	var dock_height := 82.0 if outside else (124.0 if narrow else 87.0)
	var headroom := dock_height if outside else 0.0
	var arena_width:=size.x
	var area_height := maxf(45.0,size.y-dock_height-3.0)
	if rail:
		dock_width=maxf(footer.get_combined_minimum_size().x+24,clampf(size.x*.31,218,270))
		arena_width=size.x-dock_width-8
		dock_height=minf(size.y,126)
		dock.position=Vector2(arena_width+8,0)
		area_height=size.y
	else:
		dock.position = Vector2((size.x-dock_width)*.5,0 if outside else size.y-dock_height)
	notice.max_lines_visible=2
	dock.size = Vector2(dock_width,dock_height)
	board.size = Vector2(arena_width,area_height)
	board.position.y=headroom
	ink_layer.position = board.position
	ink_layer.size = board.size
	ghosts.position.y=headroom
	note_layer.position.y=headroom
	ghosts.size = board.size
	note_layer.size = size if rail else board.size
	var top_reserve := Notes.COMPACT_SPACE if narrow and show_ability_notes else 0.0
	# Tucked cards may protrude three layers past the front face.
	var top_pad := Metrics.width(get_viewport_rect().size)*Metrics.RATIO*.085 + 4.0
	var free_height := maxf(40,area_height-top_reserve-top_pad-5)
	var width := Metrics.width(get_viewport_rect().size)
	printed_size = Vector2(width,width*Metrics.RATIO)
	var face_size := Vector2(width,minf(printed_size.y,maxf(18.0,(free_height-48.0)*.5)))
	var spacing := minf(width*1.58,(arena_width-8.0)/3)
	tuck_step=clampf((spacing-width-4.0)/3,0.0,width*.07)
	var mid := Vector2(arena_width*.5-tuck_step*1.5,top_reserve+top_pad+free_height*.5)
	var gap := clampf(face_size.y*.72,46.0,maxf(46.0,free_height-2*face_size.y-2))
	_clear(board)
	var frame: Dictionary = frames[step]
	for seat in 2:
		slot_rects[seat] = []
		slot_faces[seat] = []
		var y := mid.y+(gap*.5 if seat==0 else -gap*.5-face_size.y)
		for zone in 3:
			var x := mid.x+float(zone-1)*(1 if seat==0 else -1)*spacing-width*.5
			var rect := Rect2(Vector2(x,y),face_size)
			slot_rects[seat].append(rect)
			_slot(seat,zone,rect,frame.snap[seat])
	var notes_rail:=Rect2()
	if rail:
		var top:=dock.position.y+dock.size.y+4
		notes_rail=Rect2(dock.position.x,top,dock.size.x,maxf(0,size.y-top))
	note_layer.show_frame(frame,slot_rects,narrow,show_ability_notes,notes_rail)

func _clear(parent: Control) -> void:
	for node in parent.get_children():
		parent.remove_child(node)
		node.queue_free()

func _printed_card(card_name: String, visible_size: Vector2) -> Control:
	var crop: = Control.new()
	crop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crop.clip_contents = visible_size.y < printed_size.y - 0.01
	crop.size = visible_size
	crop.add_child(_card_face(card_name, printed_size))
	return crop

func _slot(seat: int, zone: int, rect: Rect2, side: Dictionary) -> void:
	var pile: Array = side.deck if zone==0 else side.grave
	var unit: Variant = side.charge
	if zone!=1:
		unit = null if pile.is_empty() else (pile.front() if zone==0 else pile.back())
	var button := Button.new()
	board.add_child(button)
	slot_faces[seat].append(button)
	button.position = rect.position
	button.size = rect.size
	button.clip_contents = false
	button.accessibility_name = "%s · %s" % [player_names[seat],ZONES[zone]]
	var fill := Color("#88724b16")
	var stroke := Color("#846e4c65")
	if unit:
		fill = INK
		stroke = SEATS[seat]
	var card_style := _panel(fill,stroke,0)
	if unit:
		card_style.shadow_color = Color("#271b1359")
		card_style.shadow_size = 4
		card_style.shadow_offset = Vector2(1,3)
	for mode in ["normal","pressed","hover","disabled"]:
		button.add_theme_stylebox_override(mode,card_style)
	button.disabled = unit == null and not (zone==0 and not side.get("tail",[]).is_empty())
	if unit:
		button.set_meta("visible_uid",unit.uid)
		if zone==2:
			for depth in range(mini(3,pile.size()-1),0,-1):
				var casualty: Dictionary = pile[pile.size()-1-depth]
				var layer := _printed_card(casualty.name,rect.size)
				layer.position = Vector2((1 if seat==0 else -1)*depth*4.5, depth*2.5)
				layer.set_meta("grave_uid",casualty.uid)
				button.add_child(layer)
		var layers := []
		var blocked := _blocked_shields(frames[step],unit.uid) if zone!=2 else 0
		if zone != 2:
			for key in TOKENS:
				if int(unit.get(key,0)) > 0 or (key=="sh" and blocked>0): layers.append(TOKENS[key])
			if unit.get("gear",""): layers.append(unit.gear)
		for i in mini(3,layers.size()):
			var tuck := _printed_card(layers[i],rect.size)
			if tuck.get_child_count():
				button.add_child(tuck)
				tuck.set_meta("attachment",true)
				tuck.set_meta("token",layers[i])
				if layers[i]=="Shield" and blocked>0: _shield_glow(tuck)
				tuck.position = Vector2((i+1)*tuck_step,-(i+1)*rect.size.y*.025)
			else: tuck.free()
		var art := _printed_card(str(unit.name),rect.size)
		if art.get_child_count():
			button.add_child(art)
			art.size = rect.size
		else:
			art.free()
			button.text = str(unit.name)
		if zone != 2:
			if int(unit.dmg)>0: _wounds(button,unit.uid,int(unit.dmg))
			var health := _label(" %d/%d " % [maxi(0,int(unit.pow)-int(unit.dmg)),unit.pow],13)
			health.add_theme_stylebox_override("normal",_panel(Color("#1a2827ea"),SEATS[seat],0))
			button.add_child(health)
			health.position = Vector2(2,rect.size.y-health.get_minimum_size().y-2)
		button.tooltip_text = "%s · Level %d · %d power" % [unit.name,unit.get("lvl",1),unit.pow]
	if zone==1:
		if unit: button.pressed.connect(_inspect.bind(unit,seat))
	else: button.pressed.connect(_pile.bind(zone,seat))
	var words: String = ZONES[zone]
	if zone != 1: words += "  %d" % pile.size()
	var caption := _label(words,13,Color("#2d444b") if seat==0 else Color("#6c3c33"))
	caption.add_theme_color_override("font_outline_color",Color("#f3e4c4"))
	caption.add_theme_constant_override("outline_size",3)
	board.add_child(caption)
	var csize := caption.get_minimum_size()
	caption.position = Vector2(rect.get_center().x-csize.x*.5,rect.position.y-csize.y-2 if seat==0 else rect.end.y+2)

func _sheet(title: String) -> VBoxContainer:
	_close_inspect()
	note_layer.hide_tip()
	note_layer.hide()
	if footer.get_parent()==phone_dock: footer.hide()
	_pause_playback()
	popup = ColorRect.new()
	popup.color = Color("#101914c9")
	popup.z_index = 3
	add_child(popup)
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popup.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(minf(460,size.x-12),minf(390,size.y-14))
	Hud.bar(panel)
	center.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	var head := HBoxContainer.new()
	column.add_child(head)
	var heading := _label(title,18,GOLD)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(heading)
	var close := _button(head,"Close",_close_inspect)
	close.grab_focus()
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	return body

func _paragraph(parent: Control, words: String) -> void:
	var line := _label(words,15)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(line)

func _pile(zone: int, seat: int) -> void:
	var side: Dictionary = frames[step].snap[seat]
	var content := _sheet("%s · %s" % [player_names[seat],ZONES[zone]])
	var units: Array = (side.deck if zone==0 else side.grave).duplicate()
	if zone == 2: units.reverse()
	for u in units:
		if zone==0:
			for spell in u.get("sp",[]): _paragraph(content,"Miracle · " + str(spell))
		_button(content,"%s  ·  Lv %d  ·  %d/%d HP" % [u.name,u.get("lvl",1),maxi(0,int(u.pow)-int(u.dmg)),u.pow],_inspect.bind(u,seat))
	if zone==0:
		for spell in side.get("tail",[]): _paragraph(content,"Miracle · " + str(spell))
		if int(side.get("sil",0))>0: _paragraph(content,"Next reveal silenced")

func _inspect(unit: Dictionary, seat: int) -> void :
	var body: = _sheet("%s · %s" % [player_names[seat], unit.name])
	var image: = _card_face(str(unit.name), Vector2.ZERO)
	if image.texture:
		image.custom_minimum_size.y = minf(250, size.y * 0.46)
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		body.add_child(image)
	else: image.free()
	var info: Dictionary = cards.get(str(unit.name).get_slice(" → ", 0), {})
	_paragraph(body, str(info.get("text", "")))
	var stats: = ["Level %d" % unit.get("lvl", 1), "%d/%d HP" % [maxi(0, int(unit.pow) - int(unit.dmg)), unit.pow]]
	if unit.get("gear", ""): stats.append(str(unit.gear))
	for key in TOKENS:
		if int(unit.get(key, 0)) > 0: stats.append("%d %s" % [unit[key], TOKENS[key]])
	if unit.get("sw", false): stats.append("Second Wind")
	_paragraph(body, "  ·  ".join(stats))

func _playback_menu() -> void:
	var body := _sheet("Battle playback")
	var toggle := CheckButton.new()
	toggle.text = "Ability notes"
	toggle.button_pressed = show_ability_notes
	toggle.disabled = not GameMotion.preview.is_empty()
	if toggle.disabled: toggle.tooltip_text = "Set this in Table Lab."
	body.add_child(toggle)
	toggle.toggled.connect(func(on):
		show_ability_notes=on
		note_preferences.set_value("playback","ability_notes",on)
		note_preferences.save("user://battle_playback.cfg")
		_close_inspect()
		_fit())
	var first := _button(body,"Start of fight",func():
		_close_inspect()
		_seek(0))
	first.disabled = step==0
	var end := _button(body,"Skip to result",func():
		_close_inspect()
		_seek(frames.size()-1,false))
	end.disabled = step==frames.size()-1
	_button(body,"Playback speed   ·   %d×" % speed,func():
		_cycle_speed()
		_playback_menu())
	_button(body,"Step notes",_notes)
	_button(body,"Chronicle",_chronicle)

func _notes() -> void:
	var content := _sheet(str(frames[step].label))
	if step==frames.size()-1: _paragraph(content,_verdict())
	for line in frames[step].lines: _paragraph(content,_player_text(str(line)))

func _chronicle() -> void:
	var body := _sheet("Chronicle")
	for i in range(step+1):
		body.add_child(_label("%d · %s" % [i+1,frames[i].label],15,GOLD))
		for line in frames[i].lines: _paragraph(body,_player_text(str(line)))

func _close_inspect() -> void:
	if is_instance_valid(popup):
		remove_child(popup)
		popup.queue_free()
	popup = null
	footer.show()
	note_layer.show()

func _verdict() -> String:
	var winner := int(game.battle.winner)
	var words := "Draw." if winner<0 else "%s won the battle." % player_names[winner]
	if game.raid:
		var points := int(game.raid_points[Flow.attacker(game)])
		words += "  %d raid %s%s." % [points,"point" if points==1 else "points"," pending" if int(game.get("bout",0))==0 else ""]
	if game.phase=="over":
		words += "  " + ("Match drawn." if game.winner<0 else "%s won the match." % player_names[game.winner])
	return words

func _result_title() -> String:
	var match_ended: bool=game.phase=="over"
	var winner: int=game.winner if match_ended else game.battle.winner
	var contest := "match" if match_ended else "battle"
	if winner<0: return "%s drawn" % contest.capitalize()
	return "%s won the %s" % [player_names[winner],contest]

func _result_detail() -> String:
	var totals: = Flow.totals(game)
	var score: = "%d–%d" % totals
	if game.phase == "over": return "Final score  %s   ·   Round %d" % [score, game.round]
	if game.raid:
		var attacker: = Flow.attacker(game)
		var points: int = game.raid_points[attacker]
		if int(game.get("bout", 0)) == 0:
			return "%d raid %s pending   ·   Counterattack next" % [points, "point" if points == 1 else "points"]
		return "Raid points %d–%d   ·   Score %s" % [game.raid_points[0], game.raid_points[1], score]
	if game.get("map_mode", false):
		var survivors: Array = game.battle.map_survivors
		return "%s · %d of yours survive · %d rival survive" % [game.get("battlefield", "Battlefield"), survivors[0].size(), survivors[1].size()]
	var winner: int = game.battle.winner
	var point: = "No points awarded"
	if winner >= 0:
		point = "You gain 1 point" if player_names[winner] == "You" else "%s gains 1 point" % player_names[winner]
	return "%s   ·   Score %s" % [point, score]

func _seek(index: int, animate := true) -> void:
	if entrance_active: return
	var previous := step
	step = clampi(index,0,frames.size()-1)
	_cancel_motion()
	_draw_step()
	if animate and not GameMotion.skip_visuals() and step==previous+1:
		_animate_moves(frames[previous],frames[step])
	else:
		_draw_ink(frames[step], _places(frames[step]), false)
	if auto_play: _schedule_next()

func play_entrance(sources: Dictionary = {}) -> void:
	if GameMotion.skip_visuals(): return
	entrance_active = true
	entrance_started = false
	ghosts.clip_contents = false
	_set_entrance_controls(true)
	# Let the newly mounted board resolve its final viewport before projecting
	# the end of the flight into its board coordinates.
	await get_tree().process_frame
	if not is_inside_tree(): return
	var frame: Dictionary = frames[0]
	if slot_faces[0].is_empty(): _fit()
	if slot_faces[0].is_empty():
		_finish_entrance()
		return
	var seconds := GameMotion.duration("battle_entry",.58)
	for seat in 2:
		var deck: Array = frame.snap[seat].deck
		if deck.is_empty(): continue
		var target: Rect2 = slot_rects[seat][0]
		var offset := Vector2(target.size.x*1.15, target.size.y*.86)*(1 if seat==0 else -1)
		var start := target.position+offset
		var origin: Rect2 = sources.get(seat,Rect2())
		if origin.has_area(): start = ghosts.get_global_transform().affine_inverse()*origin.position
		_card_flight(deck[0],seat,0,start,0.0,seconds,true,-1,false,origin.size)
		for child in slot_faces[seat][0].get_children():
			if not child.has_meta("attachment"): continue
			var end: Vector2 = child.position
			child.position = Vector2.ZERO
			_motion_for(child).tween_property(child,"position",end,.16).set_delay(seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	entrance_started = true

func _set_entrance_controls(disabled: bool) -> void:
	for child in footer.get_children():
		if child is Button: child.disabled = disabled
	back_button.disabled = disabled or step==0
	next_button.disabled = disabled or step==frames.size()-1

func _finish_entrance() -> void:
	entrance_active = false
	entrance_started = false
	ghosts.clip_contents = true
	_set_entrance_controls(false)

func _new_wounds() -> Wounds:
	return Wounds.new()

func _wounds(card: Control, uid: int, amount: int) -> Wounds:
	var layer := card.get_node_or_null("Wounds") as Wounds
	if layer: return layer
	layer=_new_wounds()
	layer.name="Wounds"
	card.add_child(layer)
	layer.setup(uid,card.size,amount)
	return layer

func _blocked_shields(frame: Dictionary, uid: int) -> int:
	var blocked:=0
	for event in frame.get("events",[]):
		if event.kind=="shield" and event.to_uid==uid: blocked+=1
	return blocked

func _shield_glow(tuck: Control) -> void:
	var glow := Panel.new()
	var edge := StyleBoxFlat.new()
	edge.bg_color=Color("#f1cb5226")
	edge.set_corner_radius_all(3)
	edge.set_border_width_all(2)
	edge.border_color=Color("#ffd56b")
	edge.shadow_color=Color("#f5b844b0")
	edge.shadow_size=3
	glow.add_theme_stylebox_override("panel",edge)
	glow.mouse_filter=Control.MOUSE_FILTER_IGNORE
	tuck.add_child(glow)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _token_fragments(kind: String, seat: int, zone: int, index:int, delay:float) -> void:
	var face:Rect2=slot_rects[seat][zone]
	if kind not in TOKENS.values(): return
	var art := CardPrint.texture(kind,true)
	var shift:=Vector2(maxf(2.0,(index+1)*tuck_step),-(index+1)*face.size.y*.025)
	var tuck_rect:=Rect2(face.position+shift,face.size)
	var w:=face.size.x
	var h:=face.size.y
	# Trace only the lip outside the printed unit. The same broken edge is
	# used by both pieces, leaving the unit's face visible throughout.
	var left:=w-shift.x
	var cut:=h*.39
	var seam:=PackedVector2Array([Vector2(left,cut+3),Vector2(w-shift.x*.66,cut-1),Vector2(w-shift.x*.39,cut+1),Vector2(w,cut-3)])
	var top:=PackedVector2Array([Vector2.ZERO,Vector2(w,0)])
	for j in range(seam.size()-1,-1,-1): top.append(seam[j])
	top.append(Vector2(left,-shift.y))
	top.append(Vector2(0,-shift.y))
	var bottom:=seam.duplicate()
	bottom.append(Vector2(w,h))
	bottom.append(Vector2(left,h))
	for part in 2:
		var shard:=Polygon2D.new()
		shard.set_meta("broken_token",kind)
		shard.polygon=top if part==0 else bottom
		var uvs:=PackedVector2Array()
		for point in shard.polygon: uvs.append(point/printed_size*Vector2(art.get_size()))
		shard.texture=art
		shard.uv=uvs
		shard.position=tuck_rect.position
		ghosts.add_child(shard)
		var spin:=.18 if part==0 else -.27
		var pivot:=seam[1]
		var travel:=Vector2(printed_size.x*(.13 if part==0 else .27),-printed_size.x*(.21 if part==0 else .12))
		var motion := _motion_for(shard)
		motion.tween_interval(delay)
		motion.tween_method(func(t:float):
			shard.rotation=spin*t
			shard.position=tuck_rect.position+pivot-pivot.rotated(shard.rotation)+travel*t+Vector2.DOWN*(t*t*printed_size.y*.17)
			shard.modulate.a=1-smoothstep(.35,1,t)
		,0.0,1.0,.40)
		motion.tween_callback(shard.queue_free)

func _physical_changes(before:Dictionary, after:Dictionary, seat:int, old:Dictionary, next:Dictionary) -> void:
	var old_by_id:Dictionary={}
	for unit in old.deck: old_by_id[unit.uid]=unit
	if old.charge: old_by_id[old.charge.uid]=old.charge
	var old_zones:=_zone_map(old)
	var visible_units: Array=[next.deck.front() if next.deck else null,next.charge]
	for zone in 2:
		var unit=visible_units[zone]
		if not unit: continue
		var old_unit:Dictionary=old_by_id.get(unit.uid,{})
		var old_damage:=int(old_unit.get("dmg",unit.dmg))
		if old_damage!=int(unit.dmg):
			var face:Button=slot_faces[seat][zone]
			var layer:=_wounds(face,unit.uid,old_damage)
			layer.set_counts(old_damage,unit.dmg,_damage_time(after),_motion_rate(),face.global_position)
			wound_tracks.append(layer)
	# A Shield remains visible during the step it absorbed; on the next
	# forward step the old strip splits even if the wearer moved or died.
	var next_by_id:Dictionary={}
	for item in next.deck+next.grave: next_by_id[item.uid]=item
	if next.charge: next_by_id[next.charge.uid]=next.charge
	var old_visible:Array=[old.deck.front() if old.deck else null,old.charge]
	for unit in old_visible:
		if not unit: continue
		var later:Dictionary=next_by_id.get(unit.uid,{})
		var blocked:=_blocked_shields(before,unit.uid)
		var remaining_shields:=int(later.get("sh",unit.get("sh",0)))
		var lost_shields:=blocked+maxi(0,int(unit.get("sh",0))-remaining_shields-_blocked_shields(after,unit.uid))
		for i in lost_shields:
			_token_fragments("Shield",seat,old_zones[unit.uid],int(unit.get("arm",0)>0),i*.055)
		var lost_might:=maxi(0,int(unit.get("arm",0))-int(later.get("arm",unit.get("arm",0))))
		for i in lost_might: _token_fragments("Might",seat,old_zones[unit.uid],0,i*.055)

func _zone_map(side: Dictionary) -> Dictionary:
	var zone_by_uid := {}
	for u in side.deck: zone_by_uid[u.uid]=0
	if side.charge: zone_by_uid[side.charge.uid]=1
	for u in side.grave: zone_by_uid[u.uid]=2
	return zone_by_uid

func _animate_moves(before: Dictionary, after: Dictionary) -> void:
	if slot_faces[0].is_empty(): return
	var has_death := false
	if after.has("moves"): has_death = _recorded_moves(before,after)
	var has_clash := false
	var has_hit := false
	for seat in 2:
		var old: Dictionary = before.snap[seat]
		var next: Dictionary = after.snap[seat]
		var zones := _zone_map(old)
		var old_wounds:Dictionary={}
		for item in old.deck: old_wounds[item.uid]=item.dmg
		if old.charge: old_wounds[old.charge.uid]=old.charge.dmg
		_physical_changes(before,after,seat,old,next)
		if not after.has("moves"):
			if next.charge and zones.get(next.charge.uid,-1)==0:
				_card_flight(next.charge,seat,1,slot_rects[seat][0].position,0.0,.31,false,old_wounds.get(next.charge.uid,next.charge.dmg))
			var defeated := 0
			for unit in next.grave:
				if unit.uid in zones and zones[unit.uid]!=2:
					_card_flight(unit,seat,2,slot_rects[seat][zones[unit.uid]].position,.24*defeated,.48,false,old_wounds.get(unit.uid,0))
					defeated += 1
					has_death=true
		if next.deck and (not old.deck or old.deck[0].uid!=next.deck[0].uid):
			_reveal(seat)
		if _impact_time(after)==CLASH_CONTACT and old.charge and next.charge:
			_clash(seat)
			has_clash=true
		if not after.has("events"):
			_compare_damage(old,next,seat)
	_draw_ink(after, _places(after, before), true)
	has_hit = after.get("events", []).any(func(event: Dictionary) -> bool: return event.kind == "hit")
	if has_clash: _sound_at("clash",CLASH_CONTACT)
	elif has_death: _sound_at("ko",GRAVE_TRAVEL)
	elif has_hit: _sound_at("hit",ABILITY_CONTACT)

func _recorded_moves(before: Dictionary, after: Dictionary) -> bool:
	var grave_counts: Array[int] = [0,0]
	var arrival_counts: Array[int] = [0,0]
	var final_grave_contact := 0.0
	for move in after.moves:
		if move.kind!="defeat": continue
		var seat: int = move.seat
		final_grave_contact = maxf(final_grave_contact, GRAVE_TRAVEL+grave_counts[seat]*GRAVE_GAP)
		grave_counts[seat] += 1
	grave_counts = [0,0]
	for move in after.moves:
		var seat: int = move.seat
		var old: Dictionary = before.snap[seat]
		var next: Dictionary = after.snap[seat]
		var uid: int = move.uid
		var from_zone := 1 if move.from=="charge" else 0
		var from: Rect2 = slot_rects[seat][from_zone]
		var prior := _recorded_unit(old,uid)
		var unit := _recorded_unit(next,uid)
		match move.kind:
			"charge":
				if not unit.is_empty():
					_card_flight(unit,seat,1,from.position,0.0,.34,false,prior.get("dmg",0))
			"defeat":
				if not unit.is_empty():
					_card_flight(unit,seat,2,from.position,grave_counts[seat]*GRAVE_GAP,GRAVE_TRAVEL,false,prior.get("dmg",0))
					grave_counts[seat] += 1
			"save", "back":
				if not prior.is_empty() and move.index==0:
					_deck_tuck(prior,seat,from.position,move.kind=="back")
			"arrive":
				if unit.is_empty(): continue
				var zone := 1 if move.to=="charge" else 0
				var destination: Rect2 = slot_rects[seat][zone]
				var side := -1.0 if seat==0 else 1.0
				var start := destination.position+Vector2(0,side*destination.size.y*.56)
				var delay := maxf(.14,final_grave_contact)+arrival_counts[seat]*.17
				_card_flight(unit,seat,zone,start,delay,.56,false,0,true)
				arrival_counts[seat] += 1
	return final_grave_contact>0.0

func _recorded_unit(side: Dictionary, uid: int) -> Dictionary:
	if side.charge and side.charge.uid==uid: return side.charge
	for pile in [side.deck,side.grave]:
		for card in pile:
			if card.uid==uid: return card
	return {}

func _deck_tuck(unit: Dictionary, seat: int, start: Vector2, sideways: bool) -> void:
	var target: Rect2 = slot_rects[seat][0]
	var face := _printed_card(unit.name,target.size)
	face.set_meta("move_kind","back" if sideways else "save")
	face.position = start
	ghosts.add_child(face)
	if int(unit.dmg)>0:
		var wounds := _wounds(face,unit.uid,unit.dmg)
		wounds.set_counts(unit.dmg,0,0.0,_motion_rate())
		wound_tracks.append(wounds)
	var travel := _motion_for(face).set_trans(Tween.TRANS_CUBIC)
	var edge := Vector2.LEFT if seat==0 else Vector2.RIGHT
	var clearance := target.size.x+6
	travel.tween_property(face,"position",start+edge*clearance,.23).set_ease(Tween.EASE_OUT)
	if sideways:
		travel.tween_property(face,"position:y",target.position.y+8.0,.12)
	else:
		travel.tween_property(face,"position",target.position+edge*clearance,.19)
	travel.tween_property(face,"position",target.position,.22).set_ease(Tween.EASE_IN)
	travel.parallel().tween_property(face,"modulate:a",0.0,.19).set_delay(.03)
	travel.tween_callback(face.queue_free)

func _damage_time(frame: Dictionary) -> float:
	return _impact_time(frame)

func _impact_time(frame: Dictionary) -> float:
	return CLASH_CONTACT if frame.get("kind",str(frame.label).get_slice(" · ",1))=="Fight" else ABILITY_CONTACT

func _sound_at(cue: String, delay: float) -> void:
	if not play_sounds or not clips.has(cue): return
	# Removing the frame's effects also cancels a cue whose impact hasn't happened yet.
	var pending := Node.new()
	ghosts.add_child(pending)
	var sequence := _motion_for(pending)
	sequence.tween_interval(delay)
	sequence.tween_callback(func():
		if play_sounds and not sound.playing:
			sound.stream=clips[cue]
			sound.play()
		pending.queue_free())

func _compare_damage(old: Dictionary, next: Dictionary, seat: int) -> void:
	var prior := {}
	for u in old.deck: prior[u.uid]=u
	if old.charge: prior[old.charge.uid]=old.charge
	var active: Array = next.deck.slice(0,1)
	if next.charge: active.append(next.charge)
	for unit in active:
		if not prior.has(unit.uid): continue
		var was: Dictionary = prior[unit.uid]
		var target := Vector2i(seat,1 if unit==next.charge else 0)
		var harm := int(unit.dmg)-int(was.dmg)
		if harm==0 and int(unit.get("sh",0))<int(was.get("sh",0)):
			_chip("Shield",target,GOLD,.10)

func _card_flight(unit: Dictionary, seat: int, zone: int, start: Vector2, delay: float, duration: float, landing: = false, departing_wounds: = -1, arrival: = false, source_size: = Vector2.ZERO) -> void :
	var target: Rect2 = slot_rects[seat][zone]
	var face: Button = slot_faces[seat][zone]
	var landing_layer: Control
	if zone == 2 and face.get_meta("visible_uid", -1) != unit.uid:
		for child in face.get_children():
			if child.get_meta("grave_uid", -1) == unit.uid:
				landing_layer = child
				target.position += landing_layer.position
				landing_layer.hide()
				break
	var print: Control
	var flipping_card: MeshInstance3D
	if zone == 2 or landing:
		print = Control.new()
		print.mouse_filter = Control.MOUSE_FILTER_IGNORE
		print.clip_contents = true
		print.size = target.size
		var card_name := str(unit.name)
		var art_path: String = cards.get(card_name, {}).get("map_art", card_name) if game.get("map_mode", false) else card_name
		var turning: = CardPrint.turnable_face(art_path, printed_size)
		print.add_child(turning)
		flipping_card = turning.get_node("PrintStage/PhysicalCard")
	else:
		print = _printed_card(str(unit.name), target.size)
	var image: = Control.new()
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.add_child(print)
	ghosts.add_child(image)
	if source_size.x > 0.0: start += (source_size - target.size) * 0.5
	image.position = start
	image.size = target.size
	if arrival:
		image.set_meta("move_kind", "arrive")
		image.hide()
	image.pivot_offset = target.size * 0.5
	var damage: = int(unit.dmg) if departing_wounds < 0 else departing_wounds
	if damage > 0 or int(unit.dmg) > 0:
		var wounds: = _wounds(image, unit.uid, damage)
		if zone == 2: wounds.set_counts(damage, 0, delay, _motion_rate())
		elif damage != int(unit.dmg): wounds.set_counts(damage, int(unit.dmg), delay + ABILITY_CONTACT, _motion_rate(), face.global_position)
		wound_tracks.append(wounds)
	var initial_scale: = Vector2.ONE * (1.18 if landing else 1.07)
	if source_size.x > 0.0: initial_scale = source_size / target.size
	image.scale = initial_scale
	var tilt: = deg_to_rad((5 if seat == 0 else -5) if landing else (3 if seat == 0 else -3))
	if source_size.x > 0.0: tilt = 0.0
	image.rotation = tilt
	if landing and source_size.x <= 0.0: flipping_card.rotation.x = 0.26
	if face.get_meta("visible_uid", -1) == unit.uid:
		face.self_modulate.a = 0.0 if landing else 0.4
		for child in face.get_children():
			if not child.has_meta("grave_uid"): child.hide()
	var motion: = _motion_for(image)
	motion.tween_interval(delay)
	if arrival: motion.tween_callback(image.show)
	motion.tween_method( func(t: float):
		var progress: = 1.0 - pow(1.0 - t, 2.0)
		var arc := sin(PI * t)
		if landing:
			progress = 1.0 - pow(1.0 - smoothstep(0.0, 1.0, t), 2.0)
			arc *= arc
		image.position = start.lerp(target.position, progress) + Vector2.UP * 6.0 * arc
		image.scale = initial_scale.lerp(Vector2.ONE, progress)
		image.rotation = lerpf(tilt, 0, progress)
		if is_instance_valid(flipping_card):
			if landing: flipping_card.rotation.x = 0.26 * (arc if source_size.x > 0.0 else 1.0 - progress)
			else: flipping_card.rotation.z = PI * smoothstep(0.12, 0.86, t)
	, 0.0, 1.0, duration)
	var landing_face: WeakRef = weakref(face)
	motion.tween_callback( func():
		if is_instance_valid(landing_layer): landing_layer.show()
		var receiver: Button = landing_face.get_ref()
		if receiver and receiver.get_meta("visible_uid", -1) == unit.uid:
			receiver.self_modulate.a = 1
			for child in receiver.get_children():
				if not child.has_meta("grave_uid"): child.show()
		image.queue_free())

func _reveal(seat: int) -> void:
	var face: Button = slot_faces[seat][0]
	face.pivot_offset = face.size*.5
	face.scale = Vector2(.94,.98)
	face.modulate = Color("#dad2be")
	var tween := _motion_for(face).set_parallel(true)
	tween.tween_property(face,"scale",Vector2.ONE,.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(face,"modulate",Color.WHITE,.22)

func _clash(seat: int) -> void:
	var face: Button = slot_faces[seat][1]
	var home := face.position
	var direction := -1 if seat==0 else 1
	var upper: Rect2 = slot_rects[1][1]
	var lower: Rect2 = slot_rects[0][1]
	face.z_index = 1
	var reach := maxf(0,(lower.position.y-upper.end.y)*.5+2)
	face.pivot_offset = Vector2(face.size.x*.5,0 if seat==0 else face.size.y)
	var push := Vector2(0,reach*direction)
	var motion := _motion_for(face)
	motion.tween_property(face,"position",home-Vector2(0,5*direction),CLASH_WINDUP)
	motion.parallel().tween_property(face,"scale",Vector2.ONE*1.035,CLASH_WINDUP)
	motion.tween_property(face,"position",home+push,CLASH_RUSH).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	motion.parallel().tween_property(face,"scale",Vector2(1.04,.96),CLASH_RUSH)
	if seat==0: motion.tween_callback(_dust.bind((upper.get_center()+lower.get_center())*.5,face.size.x*.55))
	motion.tween_interval(.045)
	motion.tween_property(face,"position",home,.27).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	motion.parallel().tween_property(face,"scale",Vector2.ONE,.25)
	motion.tween_callback(func(): face.z_index=0)

func _dust(center: Vector2, width: float) -> void:
	for i in 6:
		var mote := Polygon2D.new()
		var r := 1.6 + (i%3)*1.1
		mote.polygon = PackedVector2Array([Vector2(-r,0),Vector2(-r*.7,-r),Vector2(r*.4,-r*.8),Vector2(r,r*.3),Vector2(0,r)])
		mote.color = Color("#ecd4a5bb")
		ghosts.add_child(mote)
		mote.position = center+Vector2((i-2.5)*width*.06,0)
		var flight := _motion_for(mote).set_parallel(true)
		flight.tween_property(mote,"position",mote.position+Vector2((i-2.5)*width*.09,-4-(i%3)*3),.25)
		flight.tween_property(mote,"modulate:a",0.0,.25)
		flight.chain().tween_callback(mote.queue_free)

func _places(frame: Dictionary, previous: Dictionary = {}) -> Dictionary:
	var places := {}
	for snapshot in [previous, frame]:
		if snapshot.is_empty(): continue
		for seat in 2:
			var zones := _zone_map(snapshot.snap[seat])
			for uid in zones:
				places[uid] = Vector2i(seat,zones[uid])
	return places

func _draw_ink(frame: Dictionary, places: Dictionary, animate: bool) -> void:
	if not show_ink or slot_rects[0].size()!=3: return
	var contact := _impact_time(frame)
	var later := contact
	var lanes := {}
	for event in frame.get("events",[]):
		var source_id: int = event.get("from_uid",-1)
		var target_id: int = event.get("to_uid",-1)
		if not places.has(source_id) or not places.has(target_id): continue
		var source: Vector2i = places[source_id]
		var target: Vector2i = places[target_id]
		if source==target: continue
		var time := later
		if event.kind in ["hit","shield"] and (frame.get("kind","")=="Fight" or contact==CLASH_CONTACT):
			time = contact
		else:
			later += .10
		var lane: int = lanes.get(Vector4i(source.x,source.y,target.x,target.y),0)
		lanes[Vector4i(source.x,source.y,target.x,target.y)] = lane+1
		_ink(source,target,event,time,lane,animate)

func _ink(source: Vector2i, target: Vector2i, event: Dictionary, delay: float, lane: int, animate: bool) -> void:
	var tint := Color("#315273") if source.x==0 else Color("#833e30")
	var path := Line2D.new()
	path.width = clampf(4.0+float(event.value)*.8,5.0,12.0) if event.kind=="hit" else 4.5
	var brush := Curve.new()
	brush.add_point(Vector2(0,.18))
	brush.add_point(Vector2(.43,1))
	brush.add_point(Vector2(.87,.80))
	brush.add_point(Vector2(1,.33))
	path.width_curve = brush
	path.antialiased = true
	path.default_color = tint
	ink_layer.add_child(path)
	var tip := Polygon2D.new()
	tip.color = tint
	tip.hide()
	ink_layer.add_child(tip)
	var caption := "Blocked" if event.kind=="shield" else str(event.get("text",""))
	if event.kind=="hit": caption = str(event.value)
	var amount := _label(" "+caption+" ",14,PAPER)
	amount.add_theme_stylebox_override("normal",_panel(tint,tint,0))
	amount.hide()
	ink_layer.add_child(amount)
	var draw := func(progress: float) -> void:
		var start: Vector2 = slot_faces[source.x][source.y].get_rect().get_center()
		var end: Vector2 = slot_faces[target.x][target.y].get_rect().get_center()
		var axis := (end-start).normalized()
		var direction := -1.0 if source.x==0 else 1.0
		var bend: Vector2
		if source.x!=target.x:
			bend = (start+end)*.5+Vector2.RIGHT*direction*printed_size.x*(.56+.16*lane)
		else:
			bend = (start+end)*.5+Vector2.DOWN*direction*printed_size.x*(.62+.16*lane)
		var inset := minf(start.distance_to(end)*.23,printed_size.x*.33)
		start += axis*inset
		end -= axis*inset
		var points := PackedVector2Array()
		for i in 17: points.append(start.bezier_interpolate(bend,bend,end,i*progress/16.0))
		path.points = points
		if progress>=.68:
			amount.position = start.bezier_interpolate(bend,bend,end,.48)-amount.get_minimum_size()*.5
			amount.visible = not caption.is_empty()
		if progress>=1.0:
			var tangent := (end-bend).normalized()
			var wing := tangent.orthogonal()*4.0
			tip.polygon = PackedVector2Array([end,end-tangent*9.0+wing,end-tangent*9.0-wing])
			tip.show()
	if not animate:
		draw.call(1.0)
		return
	var motion := _motion_for(path)
	motion.tween_interval(delay)
	motion.tween_method(draw,0.0,1.0,.36).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)

func _chip(words: String, target: Vector2i, tint: Color, delay: float) -> void:
	var rect: Rect2 = slot_rects[target.x][target.y]
	var chip := _label(words,15,PAPER)
	chip.add_theme_stylebox_override("normal",_panel(INK,tint,3))
	ghosts.add_child(chip)
	chip.position=rect.get_center()-chip.get_minimum_size()*.5
	chip.modulate.a=0
	var motion := _motion_for(chip)
	motion.tween_interval(delay)
	motion.tween_property(chip,"modulate:a",1.0,.07)
	motion.tween_property(chip,"position:y",chip.position.y-13,.30)
	motion.tween_property(chip,"modulate:a",0.0,.18)
	motion.tween_callback(chip.queue_free)

func _skip_or_replay() -> void:
	_seek(0 if step==frames.size()-1 else frames.size()-1,false)

func _auto_step() -> void:
	if auto_play: _seek(step+1)

func _toggle_auto() -> void:
	if entrance_active: return
	if auto_play:
		_pause_playback()
		return
	if step==frames.size()-1: _seek(0)
	auto_play=true
	_transport_state()
	_schedule_next()

func _pause_playback() -> void:
	if not auto_play: return
	auto_play=false
	waiting_for_motion=false
	timer.stop()
	_transport_state()

func _motion_for(node: Node) -> Tween:
	var track := node.create_tween()
	track.set_speed_scale(_motion_rate())
	motion_tracks.append(track)
	return track

func _cancel_motion() -> void:
	for track in motion_tracks:
		if track.is_valid(): track.kill()
	motion_tracks.clear()
	wound_tracks.clear()
	waiting_for_motion = false
	timer.stop()
	sound.stop()
	_clear(ghosts)
	_clear(ink_layer)

func _motion_running() -> bool:
	motion_tracks = motion_tracks.filter( func(track: Tween) -> bool: return track.is_valid())


	for index in range(wound_tracks.size() - 1, -1, -1):
		var layer = wound_tracks[index]
		if not is_instance_valid(layer) or not layer.is_inside_tree() or not layer.blocks_playback():
			wound_tracks.remove_at(index)
	return not motion_tracks.is_empty() or not wound_tracks.is_empty()

func _process(_delta: float) -> void:
	var moving := _motion_running()
	if entrance_started and not moving: _finish_entrance()
	if waiting_for_motion and auto_play and not moving:
		_start_reading_pause()

func _schedule_next() -> void:
	timer.stop()
	waiting_for_motion = _motion_running()
	if not waiting_for_motion: _start_reading_pause()

func _reading_hold() -> float:
	return .70 if speed==1 else .15

func _start_reading_pause() -> void:
	waiting_for_motion = false
	var count: int = frames[step].get("notes",[]).size() if show_ability_notes else 0
	var hold := _reading_hold()
	if count>0: hold = maxf(hold, minf(4.3,2.5+(count-1)*.45)/speed)
	timer.start(hold*GameMotion.duration("battle_read",1.0))

func apply_preview_settings() -> void:
	var notes := GameMotion.enabled("battle_notes",show_ability_notes)
	var ink := GameMotion.enabled("battle_ink",true)
	var refresh := notes!=show_ability_notes or ink!=show_ink
	show_ability_notes = notes
	show_ink = ink
	play_sounds = GameMotion.enabled("battle_sounds",true)
	if not play_sounds: sound.stop()
	if refresh or (GameMotion.skip_visuals() and _motion_running()):
		_on_resize()
	else:
		_retime_motion()
		if auto_play and not timer.is_stopped(): _start_reading_pause()

func _motion_rate() -> float:
	return float(speed)/GameMotion.duration("battle_motion",1.0)

func _retime_motion() -> void:
	for track in motion_tracks:
		if track.is_valid(): track.set_speed_scale(_motion_rate())
	for layer in wound_tracks:
		if is_instance_valid(layer): layer.rate = _motion_rate()

func _cycle_speed() -> void:
	speed = 2 if speed==1 else 1
	_retime_motion()
	_transport_state()
	if auto_play: _schedule_next()

func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(popup):
		if event.is_action_pressed("ui_cancel"):
			_close_inspect()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_right"): _seek(step+1)
	elif event.is_action_pressed("ui_left"): _seek(step-1)
	else: return
	get_viewport().set_input_as_handled()
func _card_face(card_name: String, extent: Vector2) -> TextureRect:
	var art: Texture2D
	if game.get("map_mode", false) and cards.get(card_name, {}).has("map_art"): art = load(cards[card_name].map_art)
	return CardPrint.face(card_name, extent, true, art)
