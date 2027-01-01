extends Node

const GameMotion = preload("res://game_motion.gd")

const HudStyle = preload("res://game_hud_style.gd")
const VisualTuning = preload("res://visual_tuning.gd")
const Lab = preload("res://table_lab.gd")
const LabFixture = preload("res://phase_lab_fixture.gd")
const Rules = preload("res://shop_rules.gd")
const Draft = preload("res://mobilize_draft.gd")
const PhaseTable = preload("res://phase_table.gd")
const MobilizeScreen = preload("res://mobilize_screen.gd")
const RivalFormation = preload("res://rival_formation.gd")
const BattleRules = preload("res://battle_rules.gd")
const BattleScreen = preload("res://battle_screen.gd")
const BattleFlow = preload("res://battle_flow.gd")
const MapScreen = preload("res://map_screen.gd")
const SAVE_PATH = "user://bazaar.save"
const PAPER = Color("#f7ead2")
const GOLD = Color("#e8c07b")

signal shop_opened

var rules = Rules.new()
@onready var table = $Table
var hud: = Control.new()
var heading: = Label.new()
var shop_status: = Label.new()
var shop_budget: = Label.new()
var shop_turn_panel: = PanelContainer.new()
var pass_button: = Button.new()
var holdings_button: = Button.new()
var modal: PanelContainer
var shade: ColorRect
var content: VBoxContainer
var inspector
var inspect_glossary: Dictionary = {}
var round_panel: = PanelContainer.new()
var game_menu: Button
var busy: = false
var versus_ai: = true
var raid: = false
var miracles: = false
var catalog: = {}
var last_message: = ""
var lab: PanelContainer
var suspended_match: Dictionary = {}
var lab_drafts: Array = []
var phase_shell: PhaseTable
var phone_shop: Control
var original_scale_mode: int
var original_scale_size: Vector2i
var resolving_formation: = false
var phase_screen: Control
var draft: Draft
var map_screen: Control
var choosing_mode: = false
var saved_match_available: = false

@export var start_map_lab := false

func _ready() -> void :
	GameMotion.load_preference()
	original_scale_mode = get_window().content_scale_mode
	original_scale_size = get_window().content_scale_size
	_sync_viewport_scale()
	get_window().size_changed.connect( func(): _sync_viewport_scale.call_deferred())
	inspect_glossary = JSON.parse_string(FileAccess.get_file_as_string("res://inspect_keywords.json"))
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://catalog.json"))
	for group in ["units", "buildings", "miracles"]:
		for entry in raw[group].values():
			catalog[entry.name] = entry
	table.inspect_offer.connect(_inspect)
	if table.has_signal("transfer_card"):
		table.connect("transfer_card", _transfer_card)
	table.buy_offer.connect(_request_buy)
	if table.has_signal("order_changed"):
		table.connect("order_changed", _store)
	if table.has_signal("sell_card"):
		table.connect("sell_card", _sell_card)
	if table.has_signal("inspect_owned"):
		table.connect("inspect_owned", func(n):
			_inventory_card(n, table.held_owner == _snapshot().view_seat, table.fan_role == "discard"))
	if table.has_signal("inspect_pile"):
		table.connect("inspect_pile", _show_pile)
	_build_hud()
	var visual: = VisualTuning.read_presets()
	var saved_visual = visual.profiles.get(visual.active, {})
	if saved_visual is Dictionary: table.apply_visual_tuning(saved_visual)
	saved_match_available = _restore()
	if not saved_match_available:
		rules.setup(false, false)
		last_message = "Pick up a card, or click to inspect it."
	if OS.has_feature("web"):
		var location = JavaScriptBridge.get_interface("location")
		if location != null and str(location.search).trim_prefix("?").split("&").has("lab=1"):
			await _open_lab()
			return
	_choose_mode()
	# The lab returns to this scene. Consume the startup shortcut only once.
	if start_map_lab or (OS.get_cmdline_user_args().has("--map-lab") and not get_tree().has_meta("map_lab_started")):
		get_tree().set_meta("map_lab_started", true)
		_open_map_lab.call_deferred()

func _choose_mode() -> void :
	choosing_mode = true
	table.set_map_view(true)
	for control in [game_menu, round_panel, shop_turn_panel, pass_button, holdings_button]: control.hide()
	_dialog("Choose a game mode", false)
	if saved_match_available:
		_button(content, "Continue saved match", func():
			_leave_mode_picker()
			_open_saved_phase())
	_match_setup(true)
	_button(content, "Map Lab", _open_map_lab)

func _open_map_lab() -> void:
	if not choosing_mode: return
	_start_map(10, true, preload("res://map_lab/positions.gd").create(false))

func _leave_mode_picker() -> void :
	choosing_mode = false
	_close()
	table.set_map_view(false)

func _open_saved_phase() -> void :
	match rules.g.get("phase", "shop"):
		"mobilize": _show_mobilize()
		"battle", "over": _show_battle()
		_: _open_table()

func _snapshot() -> Dictionary:
	var state: Dictionary = rules.snapshot()
	state.view_seat = 0 if versus_ai else state.turn
	state.legal_buys = {}
	state.buy_reasons = {}
	for action in rules.actions():
		if action.kind == "buy":
			if action.enabled: state.legal_buys[action.offer_id] = true
			else: state.buy_reasons[action.offer_id] = action.reason
	return state

func _open_table() -> void:
	busy = true
	var state := _snapshot()
	_refresh(state)
	table.show_state(state,true,_finish_open_table.bind(state))

func _finish_open_table(state: Dictionary) -> void:
	busy = false
	_refresh(state)
	_continue_turn()
	shop_opened.emit()

func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	canvas.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	theme.default_font_size = 17
	theme.default_font=HudStyle.TYPE
	theme.set_color("font_color", "Button", PAPER)
	hud.theme = theme
	game_menu = _button(hud, "", _menu)
	game_menu.accessibility_name = "Game menu"
	game_menu.tooltip_text = "Game menu"
	game_menu.position = Vector2(10,10)
	hud.add_child(round_panel)
	round_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	round_panel.add_child(heading)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size",14)
	hud.add_child(shop_turn_panel)
	shop_turn_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	HudStyle.bar(shop_turn_panel)
	var turn_copy := VBoxContainer.new()
	turn_copy.add_theme_constant_override("separation",0)
	shop_turn_panel.add_child(turn_copy)
	for item in [shop_status,shop_budget]:
		item.mouse_filter=Control.MOUSE_FILTER_IGNORE
		item.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		turn_copy.add_child(item)
	shop_status.add_theme_font_override("font",HudStyle.TYPE)
	shop_status.add_theme_color_override("font_color",HudStyle.BRASS)
	shop_budget.add_theme_font_size_override("font_size",14)
	hud.add_child(pass_button)
	pass_button.pressed.connect(_pass)
	hud.add_child(holdings_button)
	holdings_button.text = "Shop actions"
	holdings_button.pressed.connect(_holdings)
	if table.has_signal("fan_visibility_changed"):
		table.connect("fan_visibility_changed",_fan_visibility_changed)
	hud.resized.connect(_position_shop_controls)
	hud.resized.connect(func(): _sync_phone_resize.call_deferred())
	_position_shop_controls()
	HudStyle.apply(game_menu,"surface")
	HudStyle.icon(game_menu,"menu")
	HudStyle.apply(pass_button,"primary")
	HudStyle.apply(holdings_button,"surface")
	HudStyle.bar(round_panel)

func _position_shop_controls() -> void:
	var w := clampf(hud.size.x * 0.118, 117, 164)
	var score_center: Vector2 = table.score_anchor()
	var pass_center: Vector2 = table.hud_anchor()
	round_panel.size = Vector2(w,50)
	round_panel.position = (score_center-round_panel.size/2).clamp(Vector2.ZERO,hud.size-round_panel.size)
	pass_button.size = Vector2(w,38)
	var dock_top := pass_center-Vector2(w*.5,pass_button.size.y*.5)
	shop_turn_panel.size=Vector2(w,54)
	shop_turn_panel.position=dock_top.clamp(Vector2.ZERO,hud.size-shop_turn_panel.size-Vector2(0,90))
	pass_button.position = shop_turn_panel.position+Vector2(0,shop_turn_panel.size.y+5)
	holdings_button.size = Vector2(w,38)
	holdings_button.position = pass_button.position + Vector2(0,44)

func _sync_phone_resize() -> void :
	if choosing_mode or is_instance_valid(map_screen) or rules.g.is_empty() or is_instance_valid(phase_shell): return
	_refresh(_snapshot())

func _sync_phone_shop(state: Dictionary) -> void:
	var compact := hud.size.x<=640 and hud.size.y>hud.size.x and not is_instance_valid(lab)
	if is_instance_valid(phase_shell): compact=false
	if not compact:
		if is_instance_valid(phone_shop):
			phone_shop._end_press()
			phone_shop.hide()
			if not is_instance_valid(phase_shell): table.stock.show()
		return
	for control in [game_menu,round_panel,shop_turn_panel,pass_button,holdings_button]: control.hide()
	table.interaction_enabled=false
	if not is_instance_valid(phone_shop):
		phone_shop=preload("res://phone_shop.gd").new()
		hud.add_child(phone_shop)
		hud.move_child(phone_shop,0)
		phone_shop.open(self,state)
	else:
		phone_shop.show()
		phone_shop.update_market(state)

func _fan_visibility_changed(open: bool) -> void:
	for control in [game_menu,round_panel,shop_turn_panel,pass_button,holdings_button]:
		control.modulate = Color(0.36,0.36,0.36) if open else Color.WHITE
		if control is Button:
			control.mouse_filter = Control.MOUSE_FILTER_IGNORE if open else Control.MOUSE_FILTER_STOP
			control.focus_mode = Control.FOCUS_NONE if open else Control.FOCUS_ALL
			if open: control.release_focus()

func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	HudStyle.apply(b,"secondary",hud.size.x<=640)
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func _refresh(state: Dictionary) -> void:
	var locked: bool = busy or state.done or (versus_ai and state.turn == 1)
	var moves: Array = rules.actions()
	var scores := BattleFlow.totals(rules.g)
	heading.text = "Round %d · %s\n%d – %d · First to %d" % [
		state.round,"Raid" if raid else "Shop",scores[0],scores[1],state.target]
	var player: Dictionary=state.players[state.view_seat]
	shop_status.text=shop_turn_text(state)
	shop_budget.text=shop_budget_text(player)
	pass_button.text = "End shopping"
	pass_button.tooltip_text = "Finish buying for this round. Unspent Water carries over."
	table.set("interaction_enabled", not locked)
	pass_button.disabled = locked or not moves.any(func(a): return a.kind == "pass" and a.enabled)
	holdings_button.visible = lab==null and not locked and moves.any(func(a): return a.kind == "ability" and a.enabled)
	pass_button.visible = lab==null
	round_panel.visible = lab==null
	shop_turn_panel.visible = lab==null
	game_menu.visible = lab==null
	if is_instance_valid(lab): lab.set_preview_busy(busy)
	_position_shop_controls()

	_sync_phone_shop(state)

func shop_turn_text(state: Dictionary) -> String:
	if versus_ai and state.turn==1: return "Rival is shopping"
	if busy: return "Updating the Shop"
	if not versus_ai: return "%s’s turn" % _name(state.turn)
	if not state.legal_buys.is_empty(): return "Your turn"
	var player: Dictionary=state.players[state.view_seat]
	if player.buys==0: return "No buys left"
	if player.water==0: return "Out of Water"
	return "No eligible offers"

func shop_budget_text(player: Dictionary) -> String:
	return "%d Water · %d %s left" % [player.water,player.buys,"buy" if player.buys==1 else "buys"]

func _name(seat: int) -> String:
	if versus_ai:
		return "You" if seat == 0 else "Rival"
	return "Player %d" % (seat + 1)

func _dialog(title: String, dismissible: = true) -> void :
	_close()
	if is_instance_valid(phase_screen): phase_screen.set_process_input(false)
	table.set_modal_blocked(true)
	shade = ColorRect.new()
	shade.color = Color(0.03, 0.045, 0.04, 0.67)
	hud.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if dismissible:
		shade.gui_input.connect( func(event):
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_close())
	modal = PanelContainer.new()
	shade.add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	var bounds: = hud.size
	var w: = minf(bounds.x - 32, 690 if dismissible else 520)
	var h: = minf(bounds.y - 36, 660 if dismissible else 540)
	modal.offset_left = - w / 2
	modal.offset_right = w / 2
	modal.offset_top = - h / 2
	modal.offset_bottom = h / 2
	modal.add_theme_stylebox_override("panel", HudStyle.band(16, 9))
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var layout: = VBoxContainer.new()
	modal.add_child(layout)
	var row: = HBoxContainer.new()
	layout.add_child(row)
	var label: = Label.new()
	label.text = title
	label.modulate = GOLD
	label.add_theme_font_size_override("font_size", 24)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	if dismissible: _button(row, "Close", _close)
	var body: = HBoxContainer.new()
	layout.add_child(body)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 22)
	var scroll: = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	content = VBoxContainer.new()
	scroll.add_child(content)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)

func _close() -> void:
	if is_instance_valid(phase_screen): phase_screen.set_process_input(true)
	if is_instance_valid(inspector): _close_inspector()
	if is_instance_valid(shade):
		hud.remove_child(shade)
		shade.queue_free()
	shade = null
	modal = null
	table.set_modal_blocked(false)

func _line(words: String) -> void:
	var label := Label.new()
	label.text = words
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(label)

func _options(id: String) -> Array:
	return rules.actions().filter(func(a): return str(a.get("offer_id","")) == id and a.kind == "buy")

func _action_button(action: Dictionary) -> void:
	var b := _button(content, str(action.label), _play.bind(str(action.id)))
	if action.kind == "buy":
		b.text += "  ·  %d Water" % int(action.price)
	b.disabled = not action.get("enabled", true) or (versus_ai and _snapshot().turn == 1)
	if not action.get("enabled",true) and action.get("reason","") != "":
		b.text += "  ·  " + str(action.reason)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _inspect(id: String) -> void:
	if busy or shade != null or inspector != null: return
	var items: Array = _snapshot().offers.filter(func(o): return str(o.id) == id)
	if items.is_empty(): return
	var offer: Dictionary = items[0]
	var notes: Array = []
	if offer.get("side",false): notes.append("Last chance to buy")
	for n in offer.get("miracles",[]):
		notes.append("%s  ·  %s" % [n,catalog.get(n,{}).get("text","")])
	if not offer.get("pair",[]).is_empty():
		notes.append("Covenant  ·  " + ", ".join(offer.pair))
	var options: Array = rules.actions().filter(func(a): return a.get("offer_id","") == id and a.kind in ["buy","ability"])
	var origin: Dictionary = table.inspection_source(id,offer.name)
	if is_instance_valid(phone_shop) and phone_shop.is_visible_in_tree() and phone_shop.offer_controls.has(id):
		var rect: Rect2=phone_shop.offer_controls[id].get_global_rect()
		origin={"quad":PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)])}
	origin.offer_id = id
	_open_inspector(offer.name,origin,options,notes)

func _open_inspector(n: String, origin: Dictionary, options: Array, notes: Array = []) -> void:
	if is_instance_valid(inspector): return
	var entry: Dictionary = catalog.get(n,{})
	var art_path = entry.get("art")
	var path := "res://"+str(art_path) if art_path else ""
	if versus_ai and _snapshot().turn == 1:
		options = []
	inspector = preload("res://card_inspector.gd").new()
	hud.add_child(inspector)
	if shade == null: shade = inspector
	table.inspector_open = true
	inspector.dismissed.connect(_close_inspector)
	inspector.chosen.connect(_inspector_choice)
	origin.card_name = n
	if is_instance_valid(phone_shop) and phone_shop.is_visible_in_tree():
		origin.drop_zone=phone_shop.inspector_drop
	inspector.display(table,origin,n,entry.get("text",""),path,options,notes,inspect_glossary)

func _close_inspector() -> void:
	if not is_instance_valid(inspector): return
	var previous = inspector
	inspector = null
	previous.release_source()
	hud.remove_child(previous)
	previous.queue_free()
	if shade == previous: shade = null
	table.inspector_open = false

func _inspector_choice(id: String, node: Node3D, screen_center: Vector2) -> void:
	if busy: return
	var matches = rules.actions().filter(func(a): return a.id == id and a.enabled)
	if matches.is_empty(): return
	_close_inspector()
	if is_instance_valid(node) and matches[0].kind in ["buy","sell","transfer"]:
		table.inspection_handoff(node,screen_center)
	_play(id)

func _transfer_card(n: String, destination: String) -> void:
	if busy or shade != null: return
	for a in rules.actions():
		if a.kind == "transfer" and a.name == n and a.dest == destination and a.enabled:
			_play(a.id)
			return

func _request_buy(id: String) -> void:
	if busy or shade != null: return
	var options := _options(id).filter(func(a): return a.get("enabled",true))
	if options.size() == 1: _play(str(options[0].id))
	else: _inspect(id)

func _sell_card(n: String) -> void:
	if busy or shade != null: return
	var options := rules.actions().filter(func(a):
		return a.kind == "sell" and a.name == n and a.enabled)
	if options.size() == 1: _play(str(options[0].id))
	else: _inventory_card(n)

func _pass() -> void:
	for a in rules.actions():
		if a.kind == "pass" and a.get("enabled",true):
			_play(str(a.id))
			return

func _show_pile(seat: int, pile: String) -> void:
	if busy: return
	if is_instance_valid(phone_shop) and phone_shop.is_visible_in_tree():
		phone_shop._pile(seat,pile.to_lower())
		return
	_close()
	var role := pile.to_lower()
	table._fan_open(-1 if role == "discard" else seat,role)

func _list_cards(items: Variant, own := true, discard := false) -> void:
	var counts := {}
	if items is Dictionary: counts = items
	else:
		for item in items: counts[item] = counts.get(item,0)+1
	if counts.is_empty(): _line("Empty")
	for n in counts:
		if counts[n] > 0: _button(content, "%s  ×%s" % [n,counts[n]], _inventory_card.bind(str(n),own,discard,true))

func _inventory_card(n: String, own := true, discard := false, from_list := false) -> void:
	if busy or inspector != null: return
	var options = []
	var role = {"attack":"Offense","offense":"Offense","defense":"Defense"}.get(table.fan_role,"") if not from_list else ""
	for a in rules.actions():
		if str(a.get("name","")) != n: continue
		if (own and a.kind in ["sell","ability","transfer"]) or (discard and a.get("source","") == "discard"):
			if role != "" and a.get("role",role) != role: continue
			options.append(a)
	var origin: Dictionary = {} if from_list else table.inspection_source("",n)
	_open_inspector(n,origin,options)

func _holdings() -> void:
	if busy: return
	var state := _snapshot()
	_dialog("Piles & actions")
	for seat in range(2):
		var p: Dictionary = state.players[seat]
		_line("%s  ·  %s Water" % [_name(seat), p.water])
		_list_cards(p.owned, seat == state.view_seat)
		if not p.get("miracles",[]).is_empty(): _list_cards(p.miracles, seat == state.view_seat)
	_button(content, "Discard pile (%s)" % state.discard.size(), _show_pile.bind(state.view_seat,"Discard"))
	for a in rules.actions():
		if a.kind != "pass" and (a.kind != "buy" or a.get("source","") in ["frozen","fence","vision","discard"]):
			_action_button(a)

func _play(id: String) -> void:
	if busy: return
	var before := _snapshot()
	var result: Dictionary = rules.act(id)
	if not result.get("ok",false):
		last_message = str(result.get("reason","That move is unavailable."))
		_refresh(before)
		return
	_close()
	busy = true
	_store()
	var after := _snapshot()
	last_message = "%s · %s" % [_name(int(result.who)),result.get("label",result.get("name",result.kind))]
	_refresh(after)
	await table.play_action(before,after,result)
	busy = false
	_refresh(after)
	_continue_turn()

func _continue_turn() -> void:
	if is_instance_valid(lab):
		if rules.g.done and rules.g.get("phase","shop")=="shop": _begin_mobilize()
		else: _refresh(_snapshot())
		return
	var state := _snapshot()
	if state.done:
		_begin_mobilize()
	elif versus_ai and state.turn == 1:
		busy = true
		_refresh(state)
		var pause := create_tween()
		pause.tween_interval(0.3)
		pause.tween_callback(_play_rival_turn.bind(rules))
	else:
		if not rules.actions().any(func(a): return a.kind == "pass"):
			last_message = "Choose a Shop effect in Piles & actions."
			_holdings()
		else:
			last_message = "%s · Drag an offer to your row to buy." % ("Your turn" if versus_ai else _name(state.turn))
		_refresh(state)

func _play_rival_turn(current_rules: Rules) -> void:
	var move := await RivalFormation.shop_action(current_rules)
	if rules!=current_rules or not is_inside_tree(): return
	busy = false
	if move.is_empty():
		_dialog("Rival’s turn")
		_line("The rival could not finish choosing a Shop move.")
		_button(content,"Retry",func():
			_close()
			_continue_turn())
	else:
		_play(move)

func _clear_phase_screen() -> void:
	if is_instance_valid(phase_shell):
		hud.remove_child(phase_shell)
		phase_shell.queue_free()
	phase_screen=null
	phase_shell=null
	resolving_formation=false
	draft=null

func _sync_viewport_scale(phase_active: bool=is_instance_valid(phase_shell)) -> void:
	var window := get_window()
	var logical := window.size
	if OS.has_feature("web"):
		var size_json=JavaScriptBridge.eval("(function(){const c=document.querySelector('canvas');if(!c)return null;const r=c.getBoundingClientRect();return JSON.stringify([r.width,r.height])})()",true)
		if size_json is String:
			var css=JSON.parse_string(size_json)
			if css is Array and css.size()==2 and css[0]>0 and css[1]>0:
				logical=Vector2i(roundi(css[0]),roundi(css[1]))
	if phase_active or logical.x<=640:
		if window.size==logical: window.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
		else:
			window.content_scale_size=logical
			window.content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	else:
		window.content_scale_size=original_scale_size
		window.content_scale_mode=original_scale_mode

func _mount_phase(screen: Control) -> void:
	_clear_phase_screen()
	_close()
	_sync_viewport_scale(true)
	if "phone_shop" in self and is_instance_valid(get("phone_shop")): get("phone_shop").hide()
	for control in [game_menu,round_panel,shop_turn_panel,pass_button,holdings_button]: control.hide()
	var state := _snapshot()
	var viewer := int(rules.g.get("seat_to_mobilize",0)) if not versus_ai and rules.g.phase=="mobilize" else 0
	state.view_seat=viewer
	state.phase=rules.g.phase
	if raid: state.active_attacker=BattleFlow.attacker(rules.g)
	table.show()
	table.show_state(state)
	table._reset_zoom()
	table.set_modal_blocked(true)
	table.process_mode=Node.PROCESS_MODE_DISABLED
	phase_shell=PhaseTable.new()
	hud.add_child(phase_shell)
	var label := "Mobilize" if rules.g.phase=="mobilize" else "Battle"
	if raid and rules.g.phase!="mobilize":
		label="Opening attack" if int(rules.g.get("bout",0))==0 else "Counterattack"
	phase_shell.setup(table,state,[_name(0),_name(1)],viewer,label,BattleFlow.totals(rules.g))
	phase_shell.menu_requested.connect(_menu)
	phase_shell.pile_requested.connect(func(seat: int,role: String):
		_dialog("%s · %s" % [_name(seat),role.capitalize()])
		_list_cards(table._pile_cards(state.players[seat],role),false))
	phase_screen=screen
	phase_shell.play_area.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _resume_table() -> void:
	_clear_phase_screen()
	_sync_viewport_scale(false)
	table.stock.show()
	table.process_mode=Node.PROCESS_MODE_INHERIT
	table.set_modal_blocked(false)
	table.show()

func _begin_mobilize() -> void:
	rules.g.phase="mobilize"
	if not rules.g.has("first_attacker"): rules.g.first_attacker=rules.g.first
	rules.g.seat_to_mobilize=0
	rules.g.formations=[[],[]]
	rules.g.draft_state={}
	_store()
	_show_mobilize()

func _draft_for(seat: int, saved: Dictionary) -> Draft:
	var role := ""
	if raid: role="Offense" if BattleFlow.attacker(rules.g)==seat else "Defense"
	var next := Draft.new()
	next.configure(rules.cards,rules.g.players[seat],role,saved)
	return next

func _show_mobilize() -> void:
	if is_instance_valid(lab): lab.set_phase("mobilize")
	var seat := int(rules.g.seat_to_mobilize)
	var screen := MobilizeScreen.new()
	_mount_phase(screen)
	draft=_draft_for(seat,rules.g.draft_state)
	var title := "Your deck" if versus_ai else "%s’s deck" % _name(seat)
	var heading_text := "Round %d · Mobilize" % rules.g.round
	if raid:
		title=draft.role
		heading_text+=" · "+("Opening attack" if int(rules.g.get("bout",0))==0 else "Counterattack")
	var in_lab := is_instance_valid(lab)
	var handoff := "" if versus_ai or in_lab else _name(seat)
	var lock_text := "Lock in and battle" if versus_ai or seat==1 or in_lab else "Lock in and pass to Player 2"
	screen.present(draft,heading_text,title,lock_text,miracles,handoff)
	screen.changed.connect(func():
		rules.g.draft_state=draft.saved_state()
		_store())
	screen.locked.connect(_lock_deck)

func _record_deck(model: Draft, seat: int) -> void:
	var player: Dictionary=rules.g.players[seat]
	var formation := model.deck.duplicate(true)
	rules.g.formations[seat]=formation
	if not player.has("formations"): player.formations={}
	player.formations[model.role]=formation.duplicate(true)
	if not player.has("mobilized_units"): player.mobilized_units={}
	player.mobilized_units[model.role]=model.purchase_order()
	for i in model.spent_miracles():
		rules.g.discard.append(player.miracles.pop_at(i))
	if raid:
		var spent: Dictionary=player.get("raid_spent",{"rec":0,"arm":0,"sh":0,"tr":0,"gear":{}})
		for k in ["rec","arm","sh","tr"]: spent[k]+=model.used(k)
		for unit in formation:
			if unit.has("gear"): spent.gear[unit.gear]=int(spent.gear.get(unit.gear,0))+1
		player.raid_spent=spent

func _lock_deck() -> void:
	if draft==null or resolving_formation or draft.lock_error()!="": return
	resolving_formation=true
	var active_screen=phase_screen
	var in_lab := is_instance_valid(lab)
	if in_lab: lab.set_preview_busy(true)
	if in_lab or versus_ai or int(rules.g.seat_to_mobilize)==1: phase_shell.animate_caravan_fold(1)
	await active_screen.gather()
	if not is_instance_valid(active_screen) or active_screen!=phase_screen: return
	var seat := int(rules.g.seat_to_mobilize)
	var rival: Draft
	if versus_ai and seat==0:
		# The rival sees public holdings and the previous battle, before either
		# side commits its secret deck or spends tokens and miracles.
		rival=_draft_for(1,{})
		active_screen.set_waiting(true)
		await get_tree().process_frame
		if not is_instance_valid(active_screen) or active_screen!=phase_screen: return
		var prepared: bool=await RivalFormation.choose(rules,rival,1)
		if not is_instance_valid(active_screen) or active_screen!=phase_screen or rules.g.phase!="mobilize": return
		if not prepared:
			resolving_formation=false
			phase_shell.animate_caravan_fold(0)
			active_screen.set_waiting(false)
			active_screen.locked_for_animation=false
			draft.error="The rival could not prepare a deck. Try locking in again."
			phase_screen.render_editor()
			return
	var deck_sources := {}
	if is_instance_valid(active_screen.gather_face):
		deck_sources[seat] = active_screen.gather_face.get_global_rect()
	_record_deck(draft,seat)
	rules.g.draft_state={}
	if seat==0:
		rules.g.seat_to_mobilize=1
		if in_lab:
			rules.g.formations[1] = lab_drafts[1].deck.duplicate(true)
		elif not versus_ai:
			_store()
			_show_mobilize()
			return
		else:
			_record_deck(rival,1)
	rules.g.labels=[_name(0),_name(1)]
	var result: Dictionary=BattleRules.new().resolve(rules.g,rules.g.formations,rules.cards)
	BattleFlow.finish(rules.g,result,rules.cards)
	_store()
	_show_battle(true,deck_sources)

func _show_battle(enter: bool=false, deck_sources := {}) -> void:
	if is_instance_valid(lab):
		lab.set_phase("battle")
		lab.set_preview_busy(false)
	var screen := BattleScreen.new()
	_mount_phase(screen)
	phase_shell.set_caravan_fold(1)
	if screen.has_signal("score_changed"): screen.connect("score_changed",phase_shell.set_score)
	screen.present(rules.g,[_name(0),_name(1)],rules.cards)
	screen.proceed.connect(_after_battle)
	if enter: screen.play_entrance(deck_sources)

func _after_battle() -> void:
	if busy: return
	if BattleFlow.next_action(rules.g)!="new_game":
		var shell:=phase_shell
		busy=true
		await shell.animate_caravan_fold(0)
		busy=false
		if not is_instance_valid(shell) or shell!=phase_shell: return
	match BattleFlow.next_action(rules.g):
		"counterattack":
			rules.g.bout=1
			_begin_mobilize()
		"shop":
			var winner := BattleFlow.shop_order_winner(rules.g)
			_resume_table()
			rules.g.phase="shop"
			rules.g.bout=0
			rules.g.raid_points=[0,0]
			rules.g.erase("battle")
			for player in rules.g.players: player.erase("raid_spent")
			rules.next_shop(winner)
			_store()
			_open_table()
			if table.busy: await shop_opened
		"new_game":
			_menu()

func _menu() -> void :
	if busy: return
	if is_instance_valid(lab):
		lab.show()
		return
	_dialog("Game")
	if is_instance_valid(phase_shell): _line("Round %d · %s" % [rules.g.round, phase_shell.phase_name])
	else: _line("Current Shop")
	var sound: = CheckButton.new()
	sound.text = "Sound effects"
	sound.button_pressed = not AudioServer.is_bus_mute(0)
	sound.toggled.connect( func(on): AudioServer.set_bus_mute(0, not on))
	content.add_child(sound)
	var motion: = CheckButton.new()
	motion.text = "Reduce motion"
	motion.button_pressed = GameMotion.reduced
	motion.toggled.connect(GameMotion.set_reduced)
	content.add_child(motion)
	_button(content, "Resume", _close)
	_button(content, "Table Lab", _open_lab)
	if not is_instance_valid(phase_screen):
		_button(content, "Piles & actions", _holdings)

	_line("New match")
	_match_setup()

func _match_setup(startup: = false) -> void :
	var modes: = ["Standard", "Standard with miracles", "Raid", "Map vs. Rival"]
	var mode: = OptionButton.new()
	for label in modes: mode.add_item(label)
	content.add_child(mode)
	if startup:
		mode.hide()
		var choices: = GridContainer.new()
		choices.columns = 2 if hud.size.x >= 480 else 1
		choices.add_theme_constant_override("h_separation", 8)
		choices.add_theme_constant_override("v_separation", 8)
		content.add_child(choices)
		var group: = ButtonGroup.new()
		for index in modes.size():
			var button: = _button(choices, modes[index], func():
				mode.select(index)
				mode.item_selected.emit(index))
			button.toggle_mode = true
			button.button_group = group
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			HudStyle.apply(button, "surface", hud.size.x <= 640)
			button.set_pressed_no_signal(index == 0)
	var match_length: = OptionButton.new()
	for target in range(3, 6): match_length.add_item("First to %d" % target)
	match_length.select(clampi(int(rules.g.get("target", 3)), 3, 5) - 3)
	content.add_child(match_length)
	var map_target: = OptionButton.new()
	for points in [8, 10, 12]: map_target.add_item("First to %d VP" % points, points)
	map_target.select(1)
	map_target.hide()
	content.add_child(map_target)
	var refill: = CheckButton.new()
	refill.text = "Refill purchased market slots"
	refill.button_pressed = true
	content.add_child(refill)
	var battle_miracles: = CheckButton.new()
	battle_miracles.text = "Include battle miracles"
	battle_miracles.visible = false
	content.add_child(battle_miracles)
	var opponent: = OptionButton.new()
	for label in ["Play the rival", "Two players on this device"]: opponent.add_item(label)
	content.add_child(opponent)
	var strength_label: = Label.new()
	strength_label.text = "Rival strength"
	content.add_child(strength_label)
	var strength: = OptionButton.new()
	var strength_ids: = ["novice", "s1", "s2", "g1", "f100", "t100", "t2", "p100", "m100"]
	for text in ["Novice", "Short-sighted hasty", "Short-sighted", "Glimpses ahead", "Quick", "Thinks", "Thinks harder", "Thinks deeply", "Thinks deepest"]:
		strength.add_item(text)
	content.add_child(strength)
	var map_strength := OptionButton.new()
	for level in MapScreen.Rival.LEVELS: map_strength.add_item(level.capitalize())
	map_strength.select(MapScreen.Rival.LEVELS.find("hard"))
	map_strength.hide()
	content.add_child(map_strength)
	mode.item_selected.connect( func(index):
		battle_miracles.visible = index == 1
		map_target.visible = index == 3
		match_length.visible = index < 2
		refill.visible = index != 3
		opponent.visible = index != 3
		strength_label.visible = index == 3 or opponent.selected == 0
		strength.visible = index != 3 and opponent.selected == 0
		map_strength.visible = index == 3)
	for selector in [mode, match_length, map_target, opponent, strength, map_strength]:
		selector.alignment = HORIZONTAL_ALIGNMENT_LEFT
		HudStyle.apply(selector, "secondary", hud.size.x <= 640)
	var selected_strength: = strength_ids.find(rules.g.get("rival_strength", "f100"))
	strength.select(selected_strength if selected_strength >= 0 else 4)
	opponent.item_selected.connect( func(index):
		strength_label.visible = index == 0
		strength.visible = index == 0)
	var start: = _button(content, "Start match" if startup else "Start new match", func():
		if mode.selected == 3:
			_start_map(map_target.get_selected_id(), startup, null, MapScreen.Rival.LEVELS[map_strength.selected])
			return
		raid = mode.selected == 2
		miracles = mode.selected == 1
		versus_ai = opponent.selected == 0
		var strength_id: String = strength_ids[strength.selected]
		var refill_enabled: = refill.button_pressed
		var battle_enabled: = battle_miracles.button_pressed and miracles
		if startup: _leave_mode_picker()
		else: _close()
		if "fan_orders" in table: table.fan_orders = {}
		_resume_table()
		rules.setup(raid, miracles, 0, refill_enabled, battle_enabled)
		if not raid: rules.g.target = match_length.selected + 3
		if versus_ai: rules.g.rival_strength = strength_id
		_store()
		_open_table())
	if startup: HudStyle.apply(start, "primary", hud.size.x <= 640)

func _open_lab() -> void:
	if busy or resolving_formation or is_instance_valid(lab): return
	var active_phase: String = rules.g.get("phase","shop")
	var frame := 0
	if phase_screen is BattleScreen: frame = phase_screen.step
	_close()
	suspended_match = {"rules":rules,"ai":versus_ai,"raid":raid,"miracles":miracles,
		"orders":table.fan_orders,"frame":frame}
	table.fan_orders = {}
	versus_ai = false
	raid = false
	miracles = false
	lab = Lab.new()
	lab.z_index = 15
	hud.add_child(lab)
	lab.changed.connect(_apply_lab_settings)
	lab.replay.connect(_lab_replay)
	lab.scene_requested.connect(_lab_replay.bind(true))
	lab.exited.connect(_exit_lab)
	lab.set_phase("battle" if active_phase=="over" else active_phase)
	_apply_lab_settings(lab.values)
	await _lab_replay(true)

func _apply_lab_settings(values: Dictionary) -> void:
	table.apply_visual_tuning(values)
	GameMotion.preview = lab.preview_settings()
	if phase_screen is BattleScreen: phase_screen.apply_preview_settings()

func _lab_replay(opening: bool) -> void:
	if busy or resolving_formation or not is_instance_valid(lab): return
	var phase: String = lab.phase()
	_close()
	_resume_table()
	var fixture := LabFixture.build(int(lab.seed_box.value),int(lab.roster_box.value),lab.equipment.button_pressed)
	rules = fixture.rules
	lab_drafts = fixture.drafts
	table._reset_zoom()
	table.fan_orders.clear()
	if phase=="shop":
		var before := _snapshot()
		if opening:
			_open_table()
			if table.busy: await shop_opened
		else:
			table.show_state(before)
			var purchases: Array = rules.actions().filter(func(a): return a.kind=="buy" and a.enabled and a.source=="display")
			if not purchases.is_empty(): await _play(purchases[0].id)
		return
	rules.act("pass")
	rules.act("pass")
	rules.g.phase = "mobilize"
	rules.g.seat_to_mobilize = 0
	rules.g.formations = [[],[]]
	rules.g.draft_state = lab_drafts[0].saved_state()
	if phase=="mobilize":
		_show_mobilize()
		return
	rules.g.labels = [_name(0),_name(1)]
	for seat in 2: rules.g.formations[seat] = lab_drafts[seat].deck.duplicate(true)
	var result := BattleRules.new().resolve(rules.g,rules.g.formations,rules.cards)
	BattleFlow.finish(rules.g,result,rules.cards)
	_show_battle(true)

func _exit_lab() -> void:
	if busy or resolving_formation or not is_instance_valid(lab): return
	_close()
	_resume_table()
	lab.queue_free()
	lab = null
	GameMotion.preview.clear()
	lab_drafts.clear()
	rules = suspended_match.rules
	versus_ai = suspended_match.ai
	raid = suspended_match.raid
	miracles = suspended_match.miracles
	table.fan_orders = suspended_match.orders
	var frame: int = suspended_match.frame
	suspended_match.clear()
	var visual := VisualTuning.read_presets()
	var saved_visual = visual.profiles.get(visual.active,{})
	table.apply_visual_tuning(saved_visual if saved_visual is Dictionary else {})
	table._reset_zoom()
	match rules.g.get("phase","shop"):
		"mobilize": _show_mobilize()
		"battle","over":
			_show_battle()
			phase_screen._seek(frame,false)
		_:
			table.show_state(_snapshot())
			_refresh(_snapshot())

func _store() -> void:
	if is_instance_valid(lab): return
	var f := FileAccess.open(SAVE_PATH+".new",FileAccess.WRITE)
	if f == null: return
	f.store_var({"version":1,"game":rules.save_state(),"ai":versus_ai,"raid":raid,"miracles":miracles,"fan_orders":table.get("fan_orders") if "fan_orders" in table else {}})
	f.close()
	DirAccess.rename_absolute(SAVE_PATH+".new",SAVE_PATH)

func _restore() -> bool:
	if not FileAccess.file_exists(SAVE_PATH): return false
	var f := FileAccess.open(SAVE_PATH,FileAccess.READ)
	if not f: return false
	var saved = f.get_var()
	if not saved is Dictionary or saved.get("version") != 1: return false
	if not rules.load_state(saved.game): return false
	if "fan_orders" in table: table.fan_orders = saved.get("fan_orders",{})
	versus_ai = saved.ai
	raid = saved.raid
	miracles = saved.miracles
	return true

func _input(event: InputEvent) -> void :
	if choosing_mode or is_instance_valid(map_screen): return
	if event.is_action_pressed("ui_cancel") and shade != null and inspector == null:
		_close()
		get_viewport().set_input_as_handled()

func _start_map(target: int, return_to_picker: = false, position_rules = null, level := "hard") -> void :
	choosing_mode = false
	_close()
	hud.hide()
	table.set_map_view(true)
	var map: = MapScreen.new()
	map.ai = MapScreen.Rival.new(level)
	if return_to_picker: map.exit_label = "Return to mode selection"
	map_screen = map
	var layer: = CanvasLayer.new()
	add_child(layer)
	layer.add_child(map)
	map.open(target, table, position_rules)
	map.exited.connect( func():
		map_screen = null
		layer.queue_free()
		hud.show()
		if return_to_picker:
			_choose_mode()
			return
		table.set_map_view(false)
		if not is_instance_valid(phase_shell): table.show())
