extends Control

signal exited

const Rules = preload("res://map_rules.gd")
const ShopView = preload("res://map/shop_view.gd")
const SupportRow = preload("res://map/support_row.gd")
const Rival = preload("res://map_ai.gd")
const Editor = preload("res://mobilize_screen.gd")
const Draft = preload("res://mobilize_draft.gd")
const Playback = preload("res://battle_screen.gd")
const WearHistory = preload("res://map/wear_history.gd")
const WearFinish = preload("res://map/wear_finish.gd")
var match_wear := WearHistory.new()
var wear_sequence := 0

func wear_history() -> WearHistory:
	if battle_lab.active() or attack_lab.active(): return null
	return match_wear
const Hud = preload("res://game_hud_style.gd")
const Fan = preload("res://shop_fan.gd")
const Board = preload("res://map_board.gd")
const HandMotion = preload("res://map/hand_motion.gd")
const HeldFinish = preload("res://map/held_finish.gd")
const SelectionFX = preload("res://map/selection_fx.gd")
const OrderGuide = preload("res://map/order_guide.gd")
const OrderPrints = preload("res://map/order_prints.gd")
const CardBacks = preload("res://map/card_backs.gd")
const DropReceiver = preload("res://map/drop_receiver.gd")
const HoverPreview = preload("res://map/hover_preview.gd")
const Motion = preload("res://game_motion.gd")
const UNIT_RATIO := preload("res://map_lab/layout.gd").CARD_RATIO
const FIELD_RATIO := UNIT_RATIO * 2.0
const RECOVERING_TINT := Color("#9da4ae")
const COLORS := [Color("#6cb9fc"), Color("#f57871"), Color("#ebc56f"), Color("#80c888")]

const Tabletop = preload("res://map/tabletop.gd")
var tabletop := Tabletop.new()
var battle_transition := preload("res://map/battle_transition.gd").new()
const FormationView = preload("res://map/formation_view.gd")
const BattleView = preload("res://map/battle_view.gd")
var table_bell := preload("res://map/table_bell.gd").new()
var confirmation := preload("res://map/confirmation.gd").new()
var board_access := preload("res://map/board_access.gd").new()
var support_motion := preload("res://map/support_motion.gd").new()
var active_order := preload("res://map/order_reveal.gd").new()
var map_environment: Environment
var previous_environment: Environment
var previous_sun_basis: Basis
var previous_sun_color: Color
var previous_sun_energy: float
var on_map := false
var fixture := false
var rules: Rules
var ai := Rival.new()
var content: Control
var modal: Control
var choice := ""
var choice_index := -1
var choice_guides: Array[OrderGuide] = []
var selected := []
var pending_ai := false
var placing_order := false
var resolving_motion := false
var hand_meshes := [[], []]
var board: Board
var table: Node3D
var dock_rect := Rect2()
var location_rects := {}
var unit_areas := {}
var unit_visuals := {}
var merchant := preload("res://map/merchant_view.gd").new()
var opening := preload("res://map/opening.gd").new()
var attack_lab := preload("res://map/attack_lab.gd").new()
var battle_lab := preload("res://map_lab/battle_sandbox.gd").new()
var shop_lab := preload("res://map_lab/shop_sandbox.gd").new()
var shop_sources := {}
var order_tops := {}
var order_meshes := {}
var card_height := 100.0
var score_label: Label
var animated_score_round := -1
var drag_mesh: Node3D
var drag_action := ""
var drag_guides := {}
var drop_surface: DropReceiver
var hovered_destination := -1
var pointer := Vector2.ZERO
var board_fan: Node3D
var hover_preview: HoverPreview
var field_cards := {}
var rendered_size := Vector2.ZERO
var focus_panel: Control
var focused_field := -1
var exit_label := "Exit to Bazaar"
var card_hits: Array[Button] = []
var base_badges := {}
var order_cue := {}
var lighting := preload("res://map/tent_lighting.gd").new()
var map_glossary: Dictionary

class PhysicalHit extends Button:
	var card: MeshInstance3D
	var front_card: Callable
	var last_pose := Transform3D.IDENTITY
	var inverse_pose := Transform3D.IDENTITY

	func _has_point(point: Vector2) -> bool:
		return front_card.call(get_global_transform_with_canvas() * point) == self

func open(goal: int, bazaar: Node3D = null, preset: Rules = null) -> void :
	if not is_instance_valid(board):
		table = bazaar
		board = Board.new()
		board.setup(table)
		hover_preview = HoverPreview.new()
		add_child(hover_preview)
		# Set daylight before rendering so contact and cast shadows agree.
		if RenderingServer.get_current_rendering_method() == "forward_plus":
			previous_sun_basis = table.sun.basis
			previous_sun_color = table.sun.light_color
			previous_sun_energy = table.sun.light_energy
			table.sun.rotation_degrees = Vector3(-54, -145, 0)
			table.sun.light_color = Color("#fff3e2")
			table.sun.light_energy = 0.76
			previous_environment = table.cam.environment
			var source: Environment = previous_environment if previous_environment else table.get_node("WorldEnvironment").environment
			map_environment = source.duplicate()
			map_environment.ambient_light_energy = 0.44
			map_environment.tonemap_exposure = 1.76
			map_environment.adjustment_enabled = true
			map_environment.adjustment_contrast = 1.11
			table.cam.environment = map_environment
		hover_preview.setup(self)
		if map_environment:
			hover_preview.tuning.lighting_changed.connect(lighting.apply.bind(self))
			lighting.apply(self)
		if hover_preview.tuning.shop_rows:
			shop_lab.setup(self, hover_preview.tuning)
			battle_lab.setup(self, hover_preview.tuning)
			attack_lab.setup(self)
			opening.controls(self)
			hover_preview.tuning.material_controls()
			hover_preview.tuning.diagnostics.configure(self)
			hover_preview.tuning.materials_changed.connect(tabletop.apply_finishes.bind(self))
		hover_preview.tuning.camera_changed.connect(_camera_changed)
		hover_preview.tuning.hand_changed.connect(func(): board.hand_facing = hover_preview.tuning.camera.hand_face * 0.01)
		resized.connect(_resize_board)
		get_window().files_dropped.connect(_load_surfaces)
	if opening.running: opening.finish(self)
	fixture = preset != null
	rules = preset if fixture else Rules.new(goal)
	match_wear = WearHistory.new()
	wear_sequence = 0
	CardBacks.install(rules.state.cards,rules.state.order_art)
	map_glossary = rules.inspection_glossary()
	animated_score_round = -1
	order_cue.clear()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	render()
	if not fixture and on_map and not Motion.skip_visuals(): opening.begin(self)

func _load_surfaces(files: PackedStringArray) -> void:
	if placing_order or resolving_motion or is_instance_valid(modal) or not on_map: return
	if tabletop.materials.accept(files).is_empty(): return
	render()

func _camera_changed() -> void:
	if opening.running: return
	# A normal redraw applies pending changes after a modal or a move.
	if not on_map or placing_order or resolving_motion or is_instance_valid(drag_mesh): return
	if is_instance_valid(modal) or is_instance_valid(board_fan) or rules.state.phase in ["formation", "battle"]: return
	render(true)

func _resize_board() -> void :
	_refresh_resized_board.call_deferred()

func _refresh_resized_board() -> void:
	if not rules or placing_order or resolving_motion or not drag_action.is_empty(): return
	if is_instance_valid(modal) or rules.state.phase in ["formation", "battle"]: return
	if rendered_size != get_viewport_rect().size: render()

func _exit_tree() -> void :
	if is_instance_valid(table):
		if is_instance_valid(table.cam): table._reset_zoom()
		if map_environment and is_instance_valid(table.cam) and table.cam.environment == map_environment:
			lighting.restore()
			table.cam.environment = previous_environment
			if is_instance_valid(table.sun):
				table.sun.basis = previous_sun_basis
				table.sun.light_color = previous_sun_color
				table.sun.light_energy = previous_sun_energy
		table.end_map_drag(false)
		table._show_hover(null)
	if is_instance_valid(board): board.queue_free()

func _notification(what: int) -> void :
	if what == NOTIFICATION_WM_MOUSE_EXIT or what == NOTIFICATION_WM_MOUSE_ENTER:
		lighting.cursor_inside = what == NOTIFICATION_WM_MOUSE_ENTER
	if what == NOTIFICATION_DRAG_END and is_instance_valid(table): _end_drag()

func clear(preserve_fan: = false) -> void :
	table_bell.clear()
	confirmation.reset()
	board_access.reset()
	HandMotion.stop(self)
	_end_drag(false)
	table._show_hover(null)
	_close_focus_panel()
	hover_preview.redraw()
	if not preserve_fan and is_instance_valid(board_fan):
		board_fan.close(false)
		board_fan = null
	if is_instance_valid(content):
		for child in content.get_children():
			if child is OrderGuide and child.is_visible_in_tree(): child.fade_out()
		remove_child(content)
		content.queue_free()
	content = null
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
	modal = null
	card_hits.clear()
	choice_guides.clear()

func render(prepare_motion: = false, preserve_fan: = false) -> void :
	if placing_order or (resolving_motion and not prepare_motion): return
	active_order.sync(self)
	if rules.state.phase == "battle" and is_instance_valid(confirmation.playback): return
	if rules.state.phase == "formation" and is_instance_valid(confirmation.formation): return
	var staged := unit_visuals.duplicate() if rules.state.phase == "formation" else {}
	if preserve_fan and is_instance_valid(board_fan): board_fan.reparent(board)
	clear(preserve_fan)
	table._reset_zoom()
	board.reset()
	if preserve_fan and is_instance_valid(board_fan): board_fan.reparent(board.root)
	content = Control.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var viewport := get_viewport_rect().size
	rendered_size = viewport
	var margin := 16.0 if viewport.x > 700.0 else 8.0
	var wide := viewport.x > 700.0
	var head_y := 50.0
	var gap := 12.0 if wide else 5.0
	var field_span := (viewport.x - 2.0 * margin) * (0.83 if wide else 1.0)
	var cell := (field_span - 2.0 * gap) / 3.0
	card_height = maxf(24.0, minf((cell - 12.0) / FIELD_RATIO, (viewport.y - 226.0) / 4.0))
	var hand_height := card_height + 46.0
	var rival_card_height := card_height * 0.68
	var rival_base_height := rival_card_height + 46.0
	if rules.state.phase == "shop" and rules.state.active == 0:
		if (viewport.x - 2 * margin) * (0.755 if wide else 0.69) - gap < 520.0:
			hand_height = minf(maxf(hand_height, 222.0), maxf(156.0, viewport.y * 0.42))
	var hand_bottom := viewport.y - 44.0 - hand_height
	var field_top := head_y + rival_base_height + 4.0
	var field_height := maxf(35.0, hand_bottom - field_top - 4.0)
	var base_width := (viewport.x - 2.0 * margin) * (0.245 if wide else 0.31)
	var hand_width := viewport.x - 2.0 * margin - base_width - gap
	var far_hand := Rect2(margin + base_width + gap, -rival_card_height * 0.68, hand_width, rival_card_height)
	var near_hand := Rect2(margin, hand_bottom, hand_width, hand_height)
	location_rects = {}
	unit_areas.clear()
	unit_visuals.clear()
	shop_sources.clear()
	order_tops.clear()
	order_meshes.clear()
	base_badges.clear()
	field_cards.clear()
	hand_meshes = [[], []]
	location_rects[Rules.BASES[1]] = Rect2(margin, head_y, base_width, rival_base_height)
	location_rects[Rules.BASES[0]] = Rect2(near_hand.end.x + gap, hand_bottom, base_width, hand_height)
	for location in 3:
		location_rects[location] = Rect2(Vector2((viewport.x - field_span) * 0.5 + location * (cell + gap), field_top), Vector2(cell, field_height))
	on_map = viewport.x >= 900 and viewport.y >= 500
	# A drafted Pipewalker needs only its field choice, with the board unobstructed.
	var draft_deploy: bool = rules.state.order.get("action") == "Draft" and not rules.state.deployment.is_empty()
	if not on_map or rules.state.phase != "shop" or draft_deploy: merchant.open = false
	if on_map:
		var camera: Dictionary = hover_preview.tuning.camera
		board.hand_facing = camera.get("hand_face",hover_preview.tuning.CAMERA.hand_face) * 0.01
		var board_scale := clampf(camera.get("board_scale",100.)*.01,.85,1.)
		var side_inset := clampf(camera.get("side_inset",0.)*.01,0.,.025)
		table.set_map_camera(camera.angle, camera.height, board_scale)
		tabletop.begin(self, board_scale, side_inset)
		# Keep the status panel and controls clear of the player's centered fan.
		near_hand = tabletop.rect(Vector2(1344, 755), Vector2(332, 134))
		dock_rect = tabletop.rect(Vector2(1295, 771), Vector2(490, 132))
	var top_bar := HBoxContainer.new()
	_at_rect(content, top_bar, Rect2(margin, 4 if on_map else 9, viewport.x - 2 * margin, 41))
	var menu := button(top_bar, "Game", _menu)
	Hud.apply(menu, "surface", not wide)
	var market_button := button(top_bar, "Market", _public_market)
	Hud.apply(market_button, "surface", true)
	var title := label(top_bar, "Round %d  ·  First to %d VP" % [rules.state.round_number, rules.state.target], 18 if wide else 14)
	if on_map:
		# Keep the opponent's cards clear of the score and round.
		if viewport.x < 1120:
			title.text = "Round %d  ·  %d VP" % [rules.state.round_number, rules.state.target]
			title.add_theme_font_size_override("font_size", 14)
		top_bar.add_spacer(false)
	else:
		title.clip_text = true
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM if not on_map and rules.state.phase == "planning" else VERTICAL_ALIGNMENT_CENTER
	_ink(title)
	score_label = label(top_bar, _score_text(rules.state.scores), 18 if wide else 13)
	score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ink(score_label)
	if on_map:
		for item in [title, score_label]:
			item.add_theme_stylebox_override("normal", _style(Color("#211e18e8"), Color("#99774899"), 7))
			item.add_theme_constant_override("outline_size", 0)
	for location in [4, 0, 1, 2, 3]: _location(location, location_rects[location])
	if rules.state.phase == "formation":
		_formation(staged)
		return
	active_order.bind_hit(self)
	if not on_map: dock_rect = near_hand
	if wide and not on_map:
		var centered_width := viewport.x * 0.5
		var left_edge := (viewport.x - centered_width) * 0.5
		var rival_width := centered_width * 0.70
		far_hand = Rect2((viewport.x - rival_width) * 0.5, far_hand.position.y, rival_width, far_hand.size.y)
		near_hand = Rect2(left_edge, near_hand.position.y, centered_width, near_hand.size.y)
	if rules.state.phase == "draft":
		title.text = "Opening draft"
		merchant.draft(self)
	elif on_map and rules.state.phase == "planning":
		_order_hand(0, near_hand, card_height * Tabletop.L.HAND_SCALE)
		far_hand = Rect2((viewport.x - near_hand.size.x) * 0.5, -card_height * 0.82, near_hand.size.x, card_height)
		_order_hand(1, far_hand)
	elif rules.state.phase == "planning":
		var player_card_height := card_height
		near_hand.position.y = viewport.y - 49.0 - player_card_height
		near_hand.size.y = player_card_height
		_order_hand(1, far_hand, rival_card_height)
		_order_hand(0, near_hand, player_card_height)
	if rules.state.order.get("action") == "Draft":
		title.text = "Opening draft" if draft_deploy or rules.state.active != 0 else "Opening draft · " + rules.state.market.offer_source
	_decision_panel(near_hand)
	if on_map and rules.state.phase == "shop" and not draft_deploy:
		merchant.build(self)
	if not order_cue.is_empty(): _show_location_cue(order_cue)
	if rules.state.active == 0:
		match rules.state.phase:
			"move", "produce_move":
				var panel := PanelContainer.new()
				panel.add_theme_stylebox_override("panel", _style(Color("#221f18ef"), Color("#9d8155"), 10))
				var decision := dock_rect
				decision.size = Vector2(minf(dock_rect.size.x - 8, 505.0), 108.0)
				if on_map:
					var bowl: Rect2 = tabletop.bowl_areas[0]
					# With narrow gutters, place the text above the bowl rather than
					# wrapping into the sliver of wood outside the mat.
					decision.size.x = clampf(viewport.x - bowl.end.x - 22.0,225.0,410.0)
					panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
					decision.position = Vector2(viewport.x - decision.size.x - 12, viewport.y - decision.size.y - 10)
					if decision.intersects(bowl): decision.position.y = bowl.position.y - decision.size.y - 12
				elif rules.state.phase == "move":
					var field_at: Rect2 = location_rects[rules.state.order.at]
					decision.position.x = clampf(field_at.get_center().x - decision.size.x * 0.5, dock_rect.position.x, dock_rect.end.x - decision.size.x)
				_at_rect(content, panel, decision)
				var actions := VBoxContainer.new()
				panel.add_child(actions)
				_move_controls(actions)
			"shop":
				if not on_map and not draft_deploy: ShopView.build(self)
	confirmation.refresh(self,true)
	if not prepare_motion: _continue_map()

func _score_text(values: Array) -> String:
	return "You %d  ·  Rival %d VP" % values

func _orders_placed() -> int:
	var left := 0
	for count in rules.state.players[0].orders.values(): left += int(count)
	return Rules.ACTIONS.size() * Rules.COPIES_PER_ACTION - left

func _decision_panel(hand: Rect2) -> void :
	if rules.state.phase in ["move", "produce_move", "shop", "score", "draft"]: return
	var compact := size.x < 700
	var width := minf(hand.size.x, 460.0)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(Color("#211e18e4"), Color.TRANSPARENT, 5))
	var y := get_viewport_rect().size.y - 31.0 if on_map or rules.state.phase == "planning" else hand.position.y + 32
	_at_rect(content, panel, Rect2(hand.get_center().x - width * 0.5, y, width, 30))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var heading := "Planning" if rules.state.phase == "planning" else "Resolve orders"
	var title := label(row, heading, 13 if compact else 16)
	title.add_theme_color_override("font_color", Hud.BRASS)
	if rules.state.phase == "planning":
		var progress := label(row, "%d / %d" % [_orders_placed(), Rules.ORDERS_PER_ROUND], 12 if compact else 14)
		progress.add_theme_color_override("font_color", COLORS[0])
		progress.tooltip_text = "%d of %d orders placed" % [_orders_placed(), Rules.ORDERS_PER_ROUND]
	var hint := label(row, "Drag an order" if rules.state.phase == "planning" and rules.state.active == 0 else ("Rival is planning" if rules.state.phase == "planning" else _instruction()), 12 if compact else 14)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.clip_text = true
	hint.tooltip_text = _instruction()
func _continue_map() -> void :
	if rules.state.active == 0 and not rules.state.deployment.is_empty():
		var sheet := _overlay("Deploy Pipewalker")
		for id in rules.state.deployment.options:
			button(sheet, rules.location_name(id), _deploy_pipewalker.bind(id))
		button(sheet, "Stay here", _deploy_pipewalker.bind(-1))
		return
	if rules.state.phase == "score":
		focused_field = -1
		_score()
	else:
		if focused_field >= 0: _show_focus()
		if rules.state.active == 1:
			if battle_lab.active() and rules.state.phase in ["resolve","move"]:
				if rules.state.phase == "resolve": battle_lab.rival_turn(self)
			else: _schedule_ai()

func _deploy_pipewalker(site: int) -> void:
	var previous := unit_visuals.duplicate()
	if rules.deploy_pipewalker(site): _present_unit_changes(previous)

func _instruction() -> String:
	if rules.state.phase == "score": return "Round %d scoring" % rules.state.round_number
	if rules.state.phase == "planning":
		var progress := "%d/%d orders placed" % [_orders_placed(), Rules.ORDERS_PER_ROUND]
		return progress + "  ·  " + ("Drag an order onto a destination." if rules.state.active == 0 else "Rival is planning…")
	if rules.state.active == 1: return "Rival is resolving an order…"
	match rules.state.phase:
		"resolve": return "Choose an exposed order to resolve."
		"move": return "Drag units to %s, then confirm." % rules.location_name(rules.state.order.at)
		"produce_move": return "Pack Beasts · Move up to two units together to an adjacent location."
		"shop": return "Draw two units twice." if not rules.state.market.ready() else "Drag a purchase onto %s." % rules.location_name(rules.state.order.at)
	return ""

func _location(location: int, rect: Rect2) -> void :
	var owner := rules.control(location)
	var highlight: bool = rules.state.active == 0 and ((rules.state.phase == "produce_move" and not selected.is_empty() and rules.can_produce_shift(selected[0], location)) or (rules.state.phase in ["move", "shop"] and rules.state.order.at == location)
		or (rules.state.phase == "planning" and not choice.is_empty() and rules.can_place_order(0, choice, location)))
	var target := Control.new()
	target.mouse_filter = Control.MOUSE_FILTER_STOP
	_at_rect(content, target, rect)
	_location_receiver(target, location)
	if location >= 3:
		target.gui_input.connect(func(event):
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
				_location_click(location))
	if location < 3:
		var field: Dictionary = rules.state.board.fields[location]
		var field_rect := _field_footprint(location)
		var card := board.place_battlefield(field_rect, field.art) if on_map else board.place_card(field_rect, field.art, 0.09)
		if on_map:
			Tabletop.L.TileStock.expose(card,field.art,location,false)
			if wear_history(): WearFinish.apply(card,match_wear.profile(-100-location))
		field_cards[location] = {"mesh": card, "rect": field_rect}
		var open_field := _physical_hit(content, field_rect, card, func():
			if rules.state.active == 0 and rules.state.phase == "planning" and not choice.is_empty(): _location_click(location)
			elif rules.state.active == 0 and (rules.state.phase == "produce_move" and not selected.is_empty() or rules.state.phase == "resolve" and location in rules.exposed(0)): _location_click(location))
		open_field.accessibility_name = field.name
		hover_preview.register(open_field, card, FIELD_RATIO)
		_location_receiver(open_field, location)
	elif on_map:
		tabletop.base(self, owner)
	else:
		var heading_rect := Rect2(rect.position + Vector2(4, 3), Vector2(rect.size.x - 8, 29))
		var heading := _base_heading(owner, rules.state.players[owner].water)
		var head := _plate_button(content, heading, heading_rect, _location_click.bind(location))
		base_badges[owner] = head
		head.add_theme_font_size_override("font_size", 16 if rect.size.x > 240 else 11)
		_location_receiver(head, location)
		var holdings := _plate_button(content, "Holdings", Rect2(rect.position.x + 4, rect.end.y - 25, minf(78, rect.size.x - 8), 22), _holdings.bind(owner))
		holdings.add_theme_font_size_override("font_size", 11)
	if highlight and not (on_map and rules.state.phase == "shop"):
		var guide := _make_guide(content, location, true)
		if rules.state.phase == "planning": choice_guides.append(guide)
	var units := rules.at(0, location) + rules.at(1, location)
	var ready_units := units.size()
	if location >= 3: units += rules.state.players[owner].recover
	var unit_rect: Rect2
	if on_map:
		unit_rect = tabletop.group_area(location, maxi(0,owner)) if location < 3 else tabletop.card_rect(Tabletop.L.pile(owner,true))
		if location < 3 and ready_units: tabletop.flag(self,location)
	elif location < 3:
		unit_rect = _field_unit_area(location)
	else:
		unit_rect = Rect2(rect.position + Vector2(5, 27), Vector2(maxf(24, rect.size.x - 10), minf(card_height, rect.size.y - 46)))
	unit_areas[location] = unit_rect
	_units(units, ready_units, unit_rect, location)
	if not on_map or rules.state.phase != "formation": _orders(location)

func _base_heading(seat: int, water: int) -> String:
	if on_map: return str(water)
	return "%s  ·  %d water" % [rules.location_name(Rules.BASES[seat]), water]

func _show_location_cue(cue: Dictionary) -> void :
	var site: Rect2 = location_rects[cue.at]
	var viewport := get_viewport_rect().size
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", _style(Color("#211e18f5"), COLORS[cue.seat].darkened(0.26), 6))
	var title := label(chip, cue.text, 13 if viewport.x > 700 else 11)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var width := minf(viewport.x - 16, title.get_minimum_size().x + 20)
	var co := Vector2(clampf(site.get_center().x - width * 0.5, 8, viewport.x - width - 8), maxf(42, site.position.y - 32))
	_at_rect(content, chip, Rect2(co, Vector2(width, 28)))
	chip.z_index = 3
	order_cue = {}
	var fade := Motion.tween(chip)
	chip.modulate.a = 0.0
	chip.position.y += 6.0
	fade.tween_property(chip, "modulate:a", 1.0, 0.16)
	fade.parallel().tween_property(chip, "position:y", co.y, 0.16)
	fade.tween_interval(1.65)
	fade.tween_property(chip, "modulate:a", 0.0, 0.24)
	fade.tween_callback(chip.queue_free)

func _field_footprint(location: int) -> Rect2:
	if on_map: return location_rects[location]
	var cell: Rect2 = location_rects[location]
	var top := maxf(0, (cell.size.y - 2.0 * card_height - 25.0) * 0.5)
	return _fit_card(Rect2(cell.position + Vector2(6, top), Vector2(cell.size.x - 12, card_height)), FIELD_RATIO)

func _field_unit_area(location: int) -> Rect2:
	if on_map: return tabletop.group_area(location, 0)
	var cell: Rect2 = location_rects[location]
	return Rect2(cell.position.x + 5, _field_footprint(location).end.y + 27, cell.size.x - 10, card_height)

func _order_height(location: int, index: int) -> float:
	if not on_map: return 0.42 + index * 0.035
	return Tabletop.L.layer(index) + (Tabletop.L.TileStock.FIELD_THICKNESS + 0.001 if location < 3 else Tabletop.L.MAT_THICKNESS)

func _order_angle(location: int, index: int) -> float:
	return tabletop.stack_angle(location, index) if on_map else 0.0

func _orders(location: int) -> void :
	var stack: Array = rules.state.board.stacks[location]
	if stack.is_empty(): return
	order_meshes[location] = []
	var top_index := stack.size() - 1
	var top: Dictionary = stack.back()
	var available: bool = top.seat == 0 and rules.state.active == 0 and rules.state.phase == "resolve" and active_order.site != location
	for index in stack.size():
		var order_token: Dictionary = stack[index]
		var at := _order_slot(location, index)
		var height := _order_height(location, index)
		var mesh := board.place_card(at, OrderPrints.back(order_token.seat), height)
		mesh.rotation.y = _order_angle(location, index)
		if on_map: board.cast_on_stack(mesh)
		order_meshes[location].append(mesh)
		var hit := _physical_hit(content, at, mesh, _location_click.bind(location) if index == top_index else func(): pass)
		hit.tooltip_text = "%s's facedown order" % Rules.SEATS[order_token.seat]
		_location_receiver(hit, location)
		if order_token.seat == 0:
			hover_preview.register(hit, mesh, UNIT_RATIO, OrderPrints.face(order_token.seat, order_token.action))
		if index == top_index and active_order.site != location:
			order_tops[location] = {"mesh": mesh, "rect": at, "height": height}
			hit.tooltip_text = "%s on top · %d %s" % [Rules.SEATS[top.seat], stack.size(), "order" if stack.size() == 1 else "orders"]
			if available:
				hit.tooltip_text = "Resolve order at " + rules.location_name(location)
				if on_map: SelectionFX.new().attach(self,mesh,hit)
				else: board.outline(at.grow(2), Hud.BRASS)
			hit.accessibility_name = hit.tooltip_text
		if order_token.seat == 0: hit.tooltip_text = ""

func _units(units: Array, ready_count: int, rect: Rect2, location: int) -> void :
	if units.is_empty(): return
	var group := Node3D.new()
	board.root.add_child(group)
	var owner := rules.control(location)
	var slots := tabletop.slots(location, owner, units.size(), ready_count) if on_map else _unit_slots(rect, units.size())
	var staged := _move_preview_slots(selected) if rules.state.phase == "move" and rules.state.active == 0 else {}
	for index in units.size():
		var unit: Dictionary = units[index]
		var card: Dictionary = rules.state.cards[unit.name]
		var home_slot: Rect2 = slots[index]
		var rest: Rect2 = staged.get(unit.id, home_slot)
		var layer := index if index < ready_count else index - ready_count
		var home_height := Tabletop.L.layer(layer) if on_map else 0.16 + index * 0.027
		if on_map and location >= 3: home_height += Tabletop.L.MAT_THICKNESS
		var height := _staged_height(selected.find(unit.id)) if staged.has(unit.id) else home_height
		var ready := index < ready_count
		var face := CardBacks.category(card)
		var mesh := board.place_card(rest, face, height, Color.WHITE, Vector2.ZERO, group)
		if on_map and layer > 0: board.cast_on_stack(mesh,true)
		if on_map and location < 3 and not staged.has(unit.id):
			mesh.rotation.y = deg_to_rad((index - (units.size()-1)*0.5) * -4.0)
		if on_map and location >= 3 and not staged.has(unit.id):
			if not ready: tabletop.turn_defeated(self, mesh, rest)
			if layer > 0: mesh.rotation.y += deg_to_rad(1.8 if layer % 2 else -1.2)
		var item := _physical_hit(content, rest, mesh, _unit_click.bind(unit, location))
		mesh.set_meta("unit_id", unit.id)
		var overlays: Array[Control] = [item]
		var pile_name := ("Ready units" if ready else "Defeated units") if location >= 3 else ("Rival army" if owner else "Inspect army")
		item.tooltip_text = "%s · %d" % [pile_name, ready_count if ready else units.size() - ready_count]
		item.accessibility_name = item.tooltip_text
		unit_visuals[unit.id] = {"rect": rest, "at": location, "ready": ready, "height": height, "mesh": mesh, "overlays": overlays, "art": face,
			"home_rect": home_slot, "home_height": home_height}
		var selling := rules.state.phase == "shop" and rules.state.market.can_sell() and location == Rules.BASES[0]
		_hover_card(item, mesh)
		if owner == 0 and (unit in rules.state.players[0].units or unit in rules.state.players[0].recover):
			if on_map and wear_history(): mesh.set_meta("wear_owner_profile",match_wear.profile(unit.id))
			hover_preview.register(item, mesh, UNIT_RATIO, card.art)
			item.tooltip_text = ""
			_drag(item, {"kind": "sale" if selling else "unit", "id": unit.id}, mesh, location)

func _unit_slots(area: Rect2, count: int) -> Array:
	var width := minf(area.size.x, minf(area.size.y, card_height) * UNIT_RATIO)
	var advance := minf(width * 0.83, (area.size.x - width) / maxi(1, count - 1))
	var start := area.get_center().x - (width + advance * (count - 1)) / 2
	var slots := []
	for index in count:
		slots.append(Rect2(start + advance * index, area.position.y, width, width / UNIT_RATIO))
	return slots

func _fit_card(rect: Rect2, aspect: float) -> Rect2:
	var width := minf(rect.size.x, rect.size.y * aspect)
	var size_card := Vector2(width, width / aspect)
	return Rect2(rect.get_center() - size_card * 0.5, size_card)

func _order_slot(location: int, index: int) -> Rect2:
	if on_map: return tabletop.stack(location, index)
	var area: Rect2 = location_rects[location]
	var width := clampf(minf(area.size.x * 0.2, area.size.y * 0.3), 27.0, 54.0)
	var x := area.end.x - width - 7 - index * minf(5.0, width * 0.11)
	var y := area.position.y + (31 if location >= 3 else 6) + index * 3.0
	if location < 3:
		var field := _field_footprint(location)
		x = maxf(area.position.x, x)
		y = maxf(field.position.y + 5.0, y)
	return Rect2(x, y, width, width / UNIT_RATIO)

func _at_rect(parent: Control, node: Control, rect: Rect2) -> void :
	if node.get_parent() == null: parent.add_child(node)
	node.position = rect.position
	node.size = rect.size

func _ink(node: Label) -> void :
	node.add_theme_color_override("font_color", Color("#fff0d8"))
	node.add_theme_color_override("font_outline_color", Color("#27201b"))
	node.add_theme_constant_override("outline_size", 6)

func _plate_button(parent: Control, text: String, rect: Rect2, action: Callable) -> Button:
	var item := Button.new()
	item.text = text
	item.clip_text = true
	_at_rect(parent, item, rect)
	Hud.apply(item, "surface", true)
	item.custom_minimum_size = Vector2.ZERO
	item.size = rect.size
	item.pressed.connect(action)
	return item

func _hit(parent: Control, rect: Rect2, action: Callable) -> Button:
	var item := Button.new()
	_at_rect(parent, item, rect)
	item.flat = true
	item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	item.pressed.connect(action)
	return item

func _physical_hit(parent: Control, rect: Rect2, mesh: MeshInstance3D, action: Callable) -> Button:
	var item := PhysicalHit.new()
	item.card = mesh
	# Only the projected mesh draws feedback. Even a flat Button can paint
	# its rectangular hover, press or focus style at the resting slot.
	item.self_modulate = Color.TRANSPARENT
	item.focus_mode = Control.FOCUS_ACCESSIBILITY
	item.front_card = _front_card.bind(item)
	item.flat = true
	item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_at_rect(parent, item, rect)
	item.pressed.connect(action)
	card_hits.append(item)
	return item

func _hit_depth(item: PhysicalHit, origin: Vector3, ray: Vector3) -> float:
	if not item.is_visible_in_tree() or not is_instance_valid(item.card) or item.card == drag_mesh or not item.card.is_visible_in_tree():
		return INF
	var pose: Transform3D = hover_preview.visible_pose(item.card) if item.has_meta("fan_card") else item.card.global_transform
	if item.last_pose != pose:
		item.last_pose = pose
		item.inverse_pose = pose.affine_inverse()
	var depth: float = table._ray_hit_depth(item.inverse_pose,origin,ray)
	if item.card == table.hovered_card:
		var rest: Transform3D = table._rest_pose(item.card)
		depth = minf(depth,table._ray_hit_depth(rest.affine_inverse(),origin,ray))
	return depth

func _front_card(point: Vector2, candidate: PhysicalHit = null) -> Button:
	if card_hits.is_empty(): return null
	var camera: Camera3D = table.cam
	var origin := camera.project_ray_origin(point)
	var ray := camera.project_ray_normal(point)
	# Godot probes every button, even outside its 2D rect. A missed print
	# cannot win, so only overlapping candidates need nearest-depth ordering.
	var candidate_depth := INF
	if candidate:
		candidate_depth = _hit_depth(candidate,origin,ray)
		if candidate_depth == INF: return null
	var front: Button
	var closest := INF
	for item in card_hits:
		if not is_instance_valid(item): continue
		var depth := candidate_depth if item == candidate else _hit_depth(item,origin,ray)
		if depth < closest:
			front = item
			closest = depth
	return front

func _can_drop(location: int, drag) -> bool:
	if is_instance_valid(drop_surface): return location >= 0 and location == drop_surface.destination(drag)
	return _legal_drop(location, drag)

func _legal_drop(location: int, drag, deck_cost := 0) -> bool:
	if not drag is Dictionary or rules.state.active != 0 or placing_order or resolving_motion: return false
	var kind: String = drag.get("kind", "")
	if kind == "order": return _legal_order_target(location, drag.get("action", ""))
	if location == DropReceiver.SALE:
		if kind == "support": return rules.can_sell_support(drag.index,drag.title)
		return kind == "sale" and deck_cost > 0 and rules.sale_cost(drag.id) == deck_cost
	if kind == "support": return location == 3 and support_motion.can_move(self,drag)
	if kind == "draft": return location == Rules.BASES[0] and _has_drop_target(drag)
	if kind == "purchase" and drag.has("index"):
		if not rules.can_start_purchase(0, drag.index): return false
		var card: Dictionary = rules.state.cards[rules.shop_offers()[drag.index]]
		return location == (3 if on_map and card.kind != "unit" else rules.state.order.at)
	if kind != "unit" or not drag.has("id"): return false
	if rules.state.phase == "produce_move": return rules.can_produce_shift(drag.id, location)
	return rules.can_stage_move(0, location, selected + [drag.id])

func _drop(location: int, drag: Dictionary) -> void :
	if not _can_drop(location, drag): return
	if drag.kind == "order": _place(drag.action, location, int(drag.get("hand_index", -1)))
	elif drag.kind == "purchase": _buy(drag.index)
	elif drag.kind == "draft": _draft_pick(drag.index)
	elif drag.kind == "support": support_motion.commit(self,drag.index)
	elif rules.state.phase == "produce_move":
		_shift_producer(drag.id, location)
	elif drag.kind == "unit":
		_stage_move(selected + [drag.id])

func _unit_click(unit: Dictionary, location: int) -> void :
	if placing_order or resolving_motion: return
	if rules.control(location) == 1:
		if rules.state.phase == "produce_move" or not choice.is_empty(): _location_click(location)
		return
	if rules.state.phase == "produce_move" and rules.state.active == 0 and unit in rules.state.players[0].units:
		selected = [] if unit.id in selected else [unit.id]
		render()
	elif rules.state.phase == "move" and rules.can_stage_move(0, rules.state.order.at, [unit.id]):
		if unit.id in selected:
			var remaining := selected.duplicate()
			remaining.erase(unit.id)
			_stage_move(remaining)
		elif rules.can_stage_move(0, rules.state.order.at, selected + [unit.id]): _stage_move(selected + [unit.id])
	else:
		var owner := rules.control(location)
		var roster: Array = rules.state.players[owner].recover if owner >= 0 and unit in rules.state.players[owner].recover else rules.at(0, location) + rules.at(1, location)
		var sources: Array[Node3D] = []
		for member in roster:
			var visual: Dictionary = unit_visuals.get(member.id, {})
			if is_instance_valid(visual.get("mesh")): sources.append(visual.mesh)
		_pile(rules.location_name(location), roster.map( func(card): return card.name), sources)

func _location_click(location: int) -> void :
	if rules.state.active != 0 or placing_order or resolving_motion: return
	match rules.state.phase:
		"produce_move":
			if not selected.is_empty(): _shift_producer(selected[0], location)
		"planning":
			if not choice.is_empty(): _place(choice, location)
		"resolve":
			_reveal_order(location)

func _reveal_order(location: int) -> void :
	if resolving_motion or rules.state.phase != "resolve" or location not in rules.exposed(rules.state.active): return
	var seat := rules.state.active
	var token: Dictionary = rules.state.board.stacks[location].back()
	resolving_motion = true
	var blocker := _block_motion_input()
	await active_order.reveal(self,location,token)
	var water: int = rules.state.players[seat].water
	var field_water: bool = token.action == "Produce" and rules.control(0) == seat
	if not rules.reveal(location):
		blocker.queue_free()
		active_order.clear()
		resolving_motion = false
		render()
		return
	var destination: int = rules.state.order.at if token.action == "Shop" else location
	if not on_map or destination != location:
		var title: String = "%s · %s" % [token.action, rules.location_name(destination)]
		if destination != location: title = "Forward Shop lost · " + rules.location_name(destination)
		order_cue = {"at": destination, "seat": seat, "text": title}
	selected.clear()
	if token.action == "Produce" and rules.state.phase != "shop":
		# Keep the active print and input blocker until the water lands.
		# A redraw here would expose the next turn or scoring controls early.
		await _animate_production(seat, water, field_water)
	blocker.queue_free()
	resolving_motion = false
	render()

# Only the visible tokens and counter are staged. Rules have already settled payment.
func _display_water(seat: int, amount: int) -> void:
	base_badges[seat].text = _base_heading(seat, amount)
	if not on_map: return
	tabletop.bowls[seat].display(amount, not Motion.skip_visuals())

func _water_change(words: String, color: Color, side: int) -> void:
	var chip := label(content, words, 18)
	_ink(chip)
	chip.modulate = color
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var area: Rect2 = tabletop.bowl_areas[0]
	var extent := chip.get_minimum_size()
	chip.position = Vector2(clampf(area.get_center().x + side * 18 - extent.x * 0.5, 0, rendered_size.x - extent.x), area.position.y - extent.y)
	var motion := chip.create_tween()
	motion.tween_property(chip, "position:y", chip.position.y - 32, 0.72).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	motion.parallel().tween_property(chip, "modulate:a", 0.0, 0.27).set_delay(0.45)
	motion.tween_callback(chip.queue_free)

func _animate_production(seat: int, before: int, field_water: bool) -> void :
	var updated: int = rules.state.players[seat].water
	var base: Button = base_badges[seat]
	var base_center := base.get_global_rect().get_center()
	_display_water(seat, before)
	if field_water:
		var source: Rect2 = field_cards[0].rect
		await _fly_resource("+1 water", source.get_center(), base_center, Color("#8dd8ff"))
		before += 1
		_display_water(seat, before)
	if updated > before and not on_map:
		await _fly_resource("+%d water" % (updated - before), base_center + Vector2(0, 58), base_center, Color("#8dd8ff"))
	_display_water(seat, updated)
	if on_map and not Motion.skip_visuals():
		var bowl = tabletop.bowls[seat]
		# Keep the existing input lock until the last visible coin lands.
		while is_instance_valid(bowl) and bowl.is_inside_tree() and bowl.in_flight():
			await get_tree().process_frame

func _fly_resource(words: String, start: Vector2, end: Vector2, accent: Color) -> void :
	if Motion.skip_visuals(): return
	var chip := label(self, words, 22)
	chip.add_theme_font_override("font", Hud.TYPE)
	_ink(chip)
	chip.modulate = accent
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.z_index = 4
	var offset := chip.get_minimum_size() * 0.5
	chip.position = start - offset
	var tween := Motion.tween(chip)
	tween.tween_interval(0.15)
	tween.tween_property(chip, "position", end - offset, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.parallel().tween_property(chip, "modulate:a", 0.0, 0.18).set_delay(0.27)
	await tween.finished
	chip.queue_free()
func _place(action: String, location: int, hand_index: = -1) -> void :
	var selected_index := hand_index if hand_index >= 0 else choice_index
	_submit_order(action, location, 0, selected_index)

func _submit_order(action: String, location: int, seat: int, index := -1) -> void:
	if placing_order or resolving_motion: return
	if not rules.place_order(seat, action, location):
		if seat == 0 and not choice.is_empty(): _cancel_order_choice()
		return
	# The new token is already on top. Playback never changes the match.
	var depth: int = rules.state.board.stacks[location].size() - 1
	_animate_order(action, location, seat, index, depth)

func _animate_order(action: String, location: int, seat: int, index: int, depth: int) -> void:
	placing_order = true
	_end_drag(false)
	_clear_order_choice()
	var hand: Array = hand_meshes[seat]
	var entry: Dictionary = {}
	if index >= 0 and index < hand.size() and hand[index].action == action: entry = hand[index]
	else:
		for item in hand:
			if seat == 1 or item.action == action: entry = item
	var card: MeshInstance3D = entry.get("mesh")
	if is_instance_valid(card) and focused_field < 0:
		table._show_hover(null)
		table._stop_card_motion(card)
		await board.fly_order(card, _order_slot(location, depth), _order_height(location, depth), seat == 0, _order_angle(location, depth))
	if not is_inside_tree(): return
	var remaining_poses: Array[Transform3D] = []
	if rules.state.phase != "planning":
		await _withdraw_order_hands(card)
	else:
		remaining_poses = HandMotion.survivors(hand, card)
	choice = ""
	choice_index = -1
	placing_order = false
	if remaining_poses.is_empty():
		render()
		return
	resolving_motion = true
	render(true)
	var slide := Motion.tween(self).set_parallel(true)
	HandMotion.reflow(slide, hand_meshes[seat], remaining_poses, HandMotion.Feel.values.order_reflow_ms * 0.001 if on_map else -1.0)
	await slide.finished
	resolving_motion = false
	_continue_map()

func _withdraw_order_hands(played: Node3D) -> void :
	if Motion.skip_visuals(): return
	var motion := Motion.tween(self).set_parallel(true)
	var viewport := get_viewport_rect().size
	for seat in 2:
		for index in hand_meshes[seat].size():
			var entry: Dictionary = hand_meshes[seat][index]
			var card: MeshInstance3D = entry.mesh
			if card == played: continue
			table._stop_card_motion(card)
			var destination: Rect2 = entry.rect
			destination.position.y = viewport.y + 16.0 if seat == 0 else - destination.size.y - 18.0
			board.fly_card(motion, card, destination, card.position.y, HandMotion.Feel.values.order_withdraw_ms * 0.001 if on_map else 0.34, 0.08, index * 0.025, card.rotation, false)
	await motion.finished

func _move_controls(parent: Control) -> void :
	if rules.state.phase == "produce_move":
		label(parent, "Pack Beasts", 16).add_theme_color_override("font_color", Hud.BRASS)
		label(parent, "Move up to two units together to an adjacent location.", 13).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if not on_map: Hud.apply(button(parent, "Finish Produce", _finish_order), "primary", true)
		return
	var destination: int = rules.state.order.at
	var rival_count := rules.at(1, destination).size()
	var heading := ("Mobilize to " if rival_count == 0 else "Attack at ") + rules.location_name(destination)
	var compact_move := on_map and (size.x < 1250 or size.y < 650)
	var destination_label := label(parent, heading, 14 if compact_move else 17)
	destination_label.add_theme_color_override("font_color", Hud.BRASS)
	destination_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	destination_label.tooltip_text = rules.state.board.fields[destination].effect
	var summary: String
	if rules.origins(0, destination).is_empty():
		summary = "No units on a connected route."
	elif rival_count > 0:
		summary = "%d %s · %d %s" % [selected.size(), "attacker" if selected.size() == 1 else "attackers", rival_count, "defender" if rival_count == 1 else "defenders"]
	elif selected.is_empty():
		summary = "Choose or drag units from a linked location."
	else:
		var total := selected.size() + rules.at(0, destination).size()
		summary = "%d staged · %d/%d at destination" % [selected.size(), total, Rules.CAP]
		if total > Rules.CAP: summary += " · Choose who stays"
	label(parent, summary, 13).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if rival_count > 0 and not compact_move:
		var terrain := label(parent, rules.state.board.fields[destination].effect, 12)
		terrain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		terrain.modulate = Color("#d8c5a5")
	var row := FlowContainer.new()
	parent.add_child(row)
	if on_map:
		if not selected.is_empty(): Hud.apply(button(row, "Clear", _stage_move.bind([])), "secondary", true)
		return
	var action_text := "Attack" if rival_count > 0 else "Move"
	var confirm := button(row, action_text if compact_move else "Confirm " + action_text.to_lower(), _confirm_move)
	Hud.apply(confirm, "primary", true)
	confirm.disabled = selected.is_empty()
	var clear_selection := button(row, "Clear", _stage_move.bind([]))
	Hud.apply(clear_selection, "secondary", true)
	clear_selection.disabled = selected.is_empty()
	Hud.apply(button(row, "Skip" if compact_move else "Skip this order", _finish_order), "secondary", true)

func _confirm_move() -> void :
	var destination: int = rules.state.order.at
	var candidates := rules.at(0, destination) + rules.origins(0, destination).filter( func(unit): return unit.id in selected)
	if candidates.size() > Rules.CAP:
		_choose_units("Choose five to stay at " + rules.location_name(destination), candidates,
			"Send the others back to base to recover.", _resolve_move, _stage_move.bind([]))
	else: _resolve_move()

func _staged_height(index: int) -> float:
	if not on_map: return 0.57 + index * 0.026
	return Tabletop.L.layer(rules.at(0, rules.state.order.at).size() + index)

func _move_preview_slots(ids: Array) -> Dictionary:
	var area := _field_unit_area(rules.state.order.at)
	if not on_map: area.position.y -= card_height * 0.64
	var positions := _unit_slots(area, ids.size())
	var slots := {}
	for index in ids.size(): slots[ids[index]] = positions[index]
	return slots

func _stage_move(ids: Array) -> void :
	if resolving_motion or rules.state.phase != "move": return
	_end_drag(false)
	table._show_hover(null)
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
		modal = null
	var affected := selected.duplicate()
	for id in ids:
		if id not in affected: affected.append(id)
	selected = ids.duplicate()
	if not affected.is_empty() and not Motion.skip_visuals():
		resolving_motion = true
		var blocker := _block_motion_input()
		var slots := _move_preview_slots(selected)
		var flight := Motion.tween(self).set_parallel(true)
		for index in affected.size():
			var id = affected[index]
			var entry: Dictionary = unit_visuals[id]
			for overlay in entry.overlays: overlay.hide()
			table._stop_card_motion(entry.mesh)
			var destination: Rect2 = slots.get(id, entry.home_rect)
			var height: float = _staged_height(selected.find(id)) if slots.has(id) else entry.home_height
			board.fly_card(flight, entry.mesh, destination, height, 0.38, 0.4, minf(index * 0.022, 0.09))
		await flight.finished
		blocker.queue_free()
		resolving_motion = false
	render()

func _resolve_move(keep: Array = []) -> void :
	if resolving_motion: return
	var previous := unit_visuals.duplicate()
	if rules.move(selected, keep):
		selected.clear()
		_present_unit_changes(previous)

func _shift_producer(id: int, location: int) -> void :
	var previous := unit_visuals.duplicate()
	if is_instance_valid(drag_mesh):
		previous[id] = previous[id].duplicate()
		previous[id].pose = drag_mesh.global_transform
	if rules.produce_shift(id, location):
		_end_drag(false)
		if rules.state.phase == "move":
			selected = [id]
			render()
			return
		selected.clear()
		_present_unit_changes(previous)

func _present_unit_changes(previous: Dictionary, purchase: Dictionary = {}, preserve_fan: = false, departing: Dictionary = {}) -> void :
	if rules.state.phase == "formation":
		if not on_map: await _animate_attack_departure(previous)
		render()
		return
	resolving_motion = true
	# Build the bowl with the refill, but only credit genuine on-buy rewards.
	var paid_total: int = rules.state.players[0].water
	if shop_lab.active() and purchase.has("after_payment"):
		shop_lab.refill(self)
	# A purchase can also rotate every other unit in the formation. Preserve
	# their actual poses before render replaces the pile with its new fan.
	if on_map and purchase.has("name"):
		for id in previous:
			var entry: Dictionary = previous[id]
			if not entry.has("pose") and is_instance_valid(entry.get("mesh")):
				previous[id] = entry.duplicate()
				previous[id].pose = entry.mesh.global_transform
	render(true, preserve_fan)
	if purchase.has("support_poses"): support_motion.land(self,purchase)
	var flights := [] if departing.is_empty() else [departing]
	for id in unit_visuals:
		var landing: Dictionary = unit_visuals[id]
		var origin: Dictionary = previous.get(id, purchase)
		if not origin.has("rect"): continue
		var same_place: bool = origin.get("at", -1) == landing.at and origin.get("ready") == landing.ready
		if same_place and origin.rect.is_equal_approx(landing.rect) and is_equal_approx(origin.height, landing.height):
			if not origin.has("pose") or origin.pose.is_equal_approx(landing.mesh.global_transform): continue
		if origin.has("ready") and not origin.ready and landing.ready:
			var recovering: Rect2 = origin.rect
			recovering.position += Vector2(0, 18 if landing.at == Rules.BASES[0] else -18)
			origin = origin.duplicate()
			origin.rect = recovering
		_set_unit_visible(landing, false)
		flights.append({"start": origin, "landing": landing, "slide": same_place})
	if purchase.has("name") and rules.state.cards[purchase.name].kind != "unit" and purchase.has("rect"):
		var area: Rect2 = location_rects[purchase.at]
		var landing := {"rect":Rect2(area.position.x + 12, area.end.y - 34, 28, 28 / UNIT_RATIO),"height":0.24}
		if on_map:
			var slots: Dictionary = tabletop.latest_gear if rules.state.cards[purchase.name].kind == "gear" else tabletop.latest_support
			landing = slots.get(purchase.seat, landing).duplicate()
		landing.art = "oasis-back" if purchase.get("hidden",false) else rules.state.cards[purchase.name].art
		_set_unit_visible(landing, false)
		flights.append({"start": purchase, "landing": landing})
	var feedback := on_map and purchase.has("after_payment") and not Motion.skip_visuals()
	if feedback:
		_display_water(0, purchase.after_payment)
		if purchase.price > 0: _water_change("-%d" % purchase.price, Color("#ffe1a6"), -1)
	await _fly_units(flights, purchase)
	# A purchase with no visible destination still releases the carried sheet.
	if is_instance_valid(purchase.get("carried")) and purchase.carried.get_parent() == board:
		purchase.carried.queue_free()
	for flight in flights: _set_unit_visible(flight.landing, true)
	if feedback:
		var total: int = rules.state.players[0].water
		_display_water(0, total)
		var reward: int = paid_total - purchase.after_payment
		if reward > 0:
			var sources: Array[String] = []
			for effect in rules.state.effect_log:
				if effect.type == "GAIN_WATER" and effect.seat == 0 and effect.source not in sources:
					sources.append(effect.source)
			if purchase.name == "Dew Collector": sources.push_front(purchase.name)
			_water_change("+%d  %s" % [reward, " / ".join(sources)], Color("#a1e4ff"), 1)
	resolving_motion = false
	_continue_map()

func _animate_attack_departure(previous: Dictionary) -> void :
	var destination: int = rules.state.battle.at
	var army: Array = rules.state.battle.armies[rules.state.battle.attacker]
	var area: Rect2 = unit_areas[destination]
	area.position.y -= card_height * 0.28
	var slots := _unit_slots(area, army.size())
	var flights := []
	for index in army.size():
		var unit: Dictionary = army[index]
		if not previous.has(unit.id): continue
		var start: Dictionary = previous[unit.id]
		_set_unit_visible(start, false)
		flights.append({"start": start, "landing": {"rect": slots[index], "height": 0.54 + index * 0.025, "art": start.art}})
	resolving_motion = true
	await _fly_units(flights)
	resolving_motion = false

func _set_unit_visible(entry: Dictionary, showing: bool) -> void :
	if is_instance_valid(entry.get("mesh")): entry.mesh.visible = showing
	for overlay in entry.get("overlays", []): overlay.visible = showing

func _fly_units(flights: Array, purchase := {}) -> void :
	if flights.is_empty() or Motion.skip_visuals(): return
	var blocker := _block_motion_input()
	var motion := Motion.tween(self).set_parallel(true)
	var flight_seconds: float = hover_preview.tuning.shop.purchase_flip * 0.001 if on_map else 0.0
	if purchase.has("survivors"):
		# Our support row is directly behind our hand. Keep that lane clear
		# until the print touches the mat, then let the hand rise over it.
		var over_hand: bool = purchase.seat == 0 and rules.state.cards[purchase.name].kind == "support"
		HandMotion.reflow(motion, hand_meshes[purchase.get("hand_seat",purchase.seat)], purchase.survivors, -1.0, flight_seconds if over_hand else 0.0)
	var flying := []
	var traveling := 0
	var returns := [0,0]
	for index in flights.size():
		var start: Dictionary = flights[index].start
		var landing: Dictionary = flights[index].landing
		var tint := Color.WHITE if landing.get("ready", true) else RECOVERING_TINT
		var bought: bool = on_map and start.has("name") and is_instance_valid(landing.get("mesh"))
		var flip: bool = bought and not start.get("hidden",false) and rules.state.cards[start.name].kind in ["unit","gear"]
		var face: String = rules.state.cards[start.name].art if flip else start.get("turn_art",landing.art)
		var card: MeshInstance3D = start.get("carried")
		if is_instance_valid(card):
			card.reparent(board.root)
			HeldFinish.set_held(card, false, flight_seconds)
		else:
			card = board.place_card(start.rect, face, float(start.get("height", 0.28)), tint)
		if start.has("pose"):
			card.global_transform = start.pose
		flying.append(card)
		if bought:
			var goal: Transform3D = landing.mesh.global_transform
			if flip: goal.origin.y += Tabletop.L.TileStock.BACK_OFFSET + Tabletop.L.TileStock.rim_lift(card)
			merchant.flight(motion,card,card.global_transform,goal,false,0.0,flip,flight_seconds)
			if start.has("carried"):
				motion.tween_callback(_land_purchase.bind(card, landing)).set_delay(flight_seconds)
		elif start.has("battle_return"):
			var delay: float = returns[start.seat] * 0.026
			returns[start.seat] += 1
			var home: Transform3D = landing.mesh.global_transform
			if start.has("turn_art"): home.origin.y += Tabletop.L.TileStock.BACK_OFFSET
			preload("res://map/card_flight.gd").play(motion,card,card.global_transform,home,
				hover_preview.tuning.battle.home_ms * 0.001,0.82,start.has("turn_art"),false,delay)
		elif on_map and is_instance_valid(landing.get("mesh")):
			var sliding: bool = flights[index].get("slide", false)
			preload("res://map/card_flight.gd").play(motion, card, card.global_transform, landing.mesh.global_transform,
				0.24 if sliding else 0.49, 0.04 if sliding else 0.7, false, false, 0.0 if sliding else minf(traveling * 0.05,0.3))
			if not sliding: traveling += 1
		elif flights[index].get("slide", false):
			board.fly_card(motion, card, landing.rect, landing.height, 0.24, 0.04)
		else:
			board.fly_card(motion, card, landing.rect, landing.height, 0.49, 0.7, minf(traveling * 0.05, 0.3))
			traveling += 1
	await motion.finished
	blocker.queue_free()
	for card in flying: card.queue_free()

func _land_purchase(card: MeshInstance3D, landing: Dictionary) -> void:
	# A long F6 fade can outlive a quick flight. Continue it on the settled
	# print, including when the purchase flipped onto its back.
	var glow := card.get_node_or_null("SelectionFX")
	if glow and not glow.is_queued_for_deletion():
		glow.reparent(landing.mesh, false)
		glow.position.y = SelectionFX.RIM_Y
	card.hide()
	_set_unit_visible(landing, true)

func _block_motion_input() -> Control:
	var focus := get_viewport().gui_get_focus_owner()
	if is_instance_valid(focus): focus.release_focus()
	var blocker := Control.new()
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(blocker)
	blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return blocker

func _order_hand(seat: int, rect: Rect2, height := 0.0) -> void :
	if rules.state.phase == "score": return
	var moves := []
	for action in Rules.ACTIONS:
		for copy in int(rules.state.players[seat].orders[action]):
			moves.append(action if seat == 0 else "")
	if moves.is_empty(): return
	var can_place := seat == 0 and rules.state.active == 0 and rules.state.phase == "planning"
	var width := minf((height if height > 0.0 else card_height) * UNIT_RATIO, rect.size.x * 0.7)
	var gap := clampf((rect.size.x / width - 1.2) / maxi(1, moves.size() - 1), 0.18, 0.7)
	var local_fan := on_map and seat == 0
	var spread := HandMotion.fan_layout(moves.size(), width) if local_fan else Fan.fan_row(moves.size(), width, gap, 4.0, 0.024, UNIT_RATIO)
	# A fixed pivot keeps the innermost titles level as the hand empties.
	var center := Tabletop.L.hand_center(rendered_size, height) if local_fan else rect.get_center()
	if on_map:
		var camera: Dictionary = hover_preview.tuning.camera
		if local_fan: center.y -= Tabletop.L.hand_offset(camera, "hand_plan_self", height)
		else: center.y += Tabletop.L.hand_offset(camera, "hand_plan_rival", rect.size.y)
	var pivot: Vector2 = Vector2.ZERO if local_fan else spread.bounds.get_center()
	for index in moves.size():
		var action: String = moves[index]
		var offset: Vector2 = spread.centers[index] - pivot
		if seat == 1: offset.y *= -1
		var size_card := Vector2(width, width / UNIT_RATIO)
		var footprint := Rect2(center + offset - size_card * 0.5, size_card)
		var path := OrderPrints.face(seat, action) if seat == 0 else OrderPrints.back(seat)
		var selected_order := seat == 0 and choice == action and choice_index == index and not local_fan
		var height_above_table := Tabletop.L.layer(index) if on_map else 0.14 + index * 0.054
		# Keep the same projected anchors while leaving room for the most
		# strongly bowed sheet at maximum F6 intensity.
		if local_fan: height_above_table = Tabletop.L.CONTACT_Y + 0.12 + index*Tabletop.L.TileStock.FAN_STEP
		var card := board.place_card(footprint, path, height_above_table + (0.24 if selected_order else 0.0),
			Color.WHITE, Vector2.ZERO, null, false, local_fan)
		if local_fan: Tabletop.L.TileStock.expose(card,path,moves.slice(0,index).count(action))
		var angle: float = spread.angles[index] * (1 if seat == 0 else -1)
		if local_fan: card.global_transform = board.hand_pose(card.global_transform,-angle,center.y,index*Tabletop.L.TileStock.FAN_STEP)
		else: card.rotation.y = -angle
		hand_meshes[seat].append({"action": action, "mesh": card, "rect": footprint})
		if seat != 0: continue
		var pick := _physical_hit(content, footprint, card, _choose_order.bind(action, index))
		pick.accessibility_name = action
		if local_fan:
			card.set_meta("planning_order",true)
			HandMotion.bind_card(pick, card, index)
		else: _hover_card(pick, card)
		if can_place: _drag(pick, {"kind": "order", "action": action, "hand_index": index}, card)
	if local_fan and choice_index >= 0 and choice_index < moves.size():
		var chosen: MeshInstance3D = hand_meshes[0][choice_index].mesh
		_retract_order_hand(chosen)
		HandMotion.select_card(self, chosen)

func _retract_order_hand(played: Node3D) -> void:
	if on_map: HandMotion.retract(self, played)

func _restore_order_hand(played: Node3D) -> void:
	if not on_map: return
	for entry in hand_meshes[0]:
		var card: MeshInstance3D = entry.mesh
		if card != played: HandMotion.return_card(self, card)

func _clear_order_choice() -> void:
	choice = ""
	choice_index = -1
	for guide in choice_guides: guide.fade_out()
	choice_guides.clear()

func _cancel_order_choice() -> void:
	_clear_order_choice()
	if on_map: _restore_order_hand(null)
	else: render()

func _choose_order(action: String, index: int) -> void:
	if has_meta("returning_hand") or placing_order or resolving_motion or rules.state.active != 0 or rules.state.phase != "planning": return
	if choice_index == index and choice == action:
		_cancel_order_choice()
		return
	choice = action
	choice_index = index
	render()

func _draft_pick(index: int) -> void:
	if resolving_motion or rules.state.phase != "draft": return
	if index < 0 or index >= rules.state.draft.size(): return
	var seat: int = rules.state.active
	var previous := unit_visuals.duplicate()
	var pickup := _purchase_source(seat,index,rules.state.draft[index])
	# Both players choose from the same visible fan, even on the rival's turn.
	pickup.hand_seat = 0
	if on_map and pickup.has("pose"): pickup.survivors = HandMotion.survivors(hand_meshes[0],pickup.mesh)
	if seat == 0:
		pickup.price = 0
		pickup.after_payment = rules.state.players[seat].water
	if not rules.pick_draft(seat,index): return
	if rules.state.phase != "draft": pickup.erase("survivors")
	if on_map and is_instance_valid(drag_mesh):
		_carry_purchase(pickup)
		_end_drag(false)
		table._show_hover(null)
		hover_preview.reset()
	if on_map and pickup.has("pose"): _present_unit_changes(previous,pickup)
	else: render()

func _draw_units(cost: int) -> void:
	if resolving_motion or is_instance_valid(modal): return
	if on_map and rules.state.market.can_draw(cost): merchant.prepare_draw(self,cost)
	if rules.draw_units(0, cost): render()

func _skip_fence() -> void:
	if not resolving_motion and rules.skip_fence(): render()

func _public_market() -> void:
	if resolving_motion or placing_order: return
	_pile("Support & Gear   ·   Harvester always available", rules.state.market.public_cards())

func _show_fan(heading: String, names: Array, region: Rect2, group: Node3D, home: Vector3, sources: Array[Node3D] = []) -> void:
	var fan := Fan.new()
	fan.map_inspection = true
	board.root.add_child(fan)
	var art := names.map( func(name): return rules.state.cards[name].art)
	fan.build(table, art, art, group, home, heading, "", region, sources)
	board_fan = fan
	# The inspector uses the same title strip as the hand. Restore just the
	# visible offers when closing, retaining their original slots.
	if merchant.open:
		for entry in hand_meshes[0]:
			var offer: Node3D = entry.mesh
			if offer.visible:
				offer.hide()
				fan.closed.connect(offer.show, CONNECT_ONE_SHOT)
	var parent: Control = modal if is_instance_valid(modal) else content
	for index in names.size():
		var name: String = names[index]
		var card: Dictionary = rules.state.cards[name]
		var pose: Dictionary = fan.poses[index]
		var footprint := Rect2(pose.center - pose.size * 0.5, pose.size)
		var mesh: Node3D = fan.cards[index].node
		var item := _physical_hit(parent, footprint, mesh, func(): pass)
		item.tree_exiting.connect(func(): card_hits.erase(item), CONNECT_ONE_SHOT)
		item.accessibility_name = card.name
		HandMotion.bind_card(item, mesh, index, true)
		# Unit names may repeat. Only sell the exact physical source inspected.
		if on_map and merchant.open and sources.size() == names.size():
			var id: int = sources[index].get_meta("unit_id", -1)
			if id >= 0 and rules.sale_cost(id) > 0:
				_drag(item, {"kind":"sale", "id":id}, mesh)

func _purchase_source(seat: int, index: int, name: String) -> Dictionary:
	var source: Dictionary = shop_sources.get(index, {}).duplicate()
	source.seat = seat
	source.name = name
	source.at = Rules.BASES[seat]
	if is_instance_valid(source.get("mesh")):
		source.pose = source.mesh.global_transform
		if on_map: source.survivors = HandMotion.survivors(hand_meshes[seat], source.mesh)
	return source

func _carry_purchase(pickup: Dictionary) -> void:
	# Keep the held sheet outside the root that render replaces. Opponent
	# and click purchases still use viewer-safe temporary art.
	if not on_map or not is_instance_valid(drag_mesh) or drag_mesh != pickup.get("mesh") or Motion.skip_visuals(): return
	pickup.carried = drag_mesh
	var glow := drag_mesh.get_node_or_null("SelectionFX")
	if glow: glow.fade_out()
	drag_mesh.reparent(board)

func _buy(index: int, replace_id: = -1) -> void :
	if resolving_motion or not rules.can_start_purchase(0, index): return
	var previous := unit_visuals.duplicate()
	var name: String = rules.shop_offers()[index]
	var pickup := _purchase_source(0,index,name)
	pickup.price = rules.shop_price(name)
	pickup.after_payment = rules.state.players[0].water - pickup.price
	if rules.buy(index, replace_id):
		if on_map and rules.state.cards[name].kind == "support":
			support_motion.prepare_purchase(self,pickup,replace_id)
		_carry_purchase(pickup)
		_end_drag(false)
		table._show_hover(null)
		hover_preview.reset()
		_present_unit_changes(previous, pickup)
		return
	var card: Dictionary = rules.state.cards[name]
	var menu := _overlay("Make room for " + name)
	if card.kind == "unit":
		for unit in rules.at(0, rules.state.order.at):
			button(menu, "Replace " + unit.name, _buy.bind(index, unit.id))
	elif card.kind == "support":
		for spot in rules.state.players[0].support.size():
			var old: String = rules.state.players[0].support[spot]
			button(menu, "Replace " + old, _buy.bind(index, spot))
	button(menu, "Back", render)

func _sell_support(data: Dictionary, destination: int) -> void:
	if resolving_motion or rules.state.active != 0 or not is_instance_valid(drag_mesh): return
	if not rules.sell_support(data.index,data.title): return
	var card := drag_mesh
	support_motion.restore(self)
	_end_drag(false)
	resolving_motion = true
	await merchant.finish_sale(self,card,destination)
	resolving_motion = false
	render()

func _sell(id: int, deck_rect: Rect2, cost: int) -> void :
	if resolving_motion or rules.state.active != 0: return
	var previous := unit_visuals.duplicate()
	var origin: Dictionary = unit_visuals.get(id, {}).duplicate()
	if is_instance_valid(drag_mesh): origin.mesh = drag_mesh
	if is_instance_valid(origin.get("mesh")):
		origin.pose = origin.mesh.global_transform
	if not rules.sell(id,cost): return
	_end_drag(false)
	var departing := {}
	if merchant.open and is_instance_valid(origin.get("mesh")):
		# A redraw would fold the tray before the outgoing card could reach it.
		resolving_motion = true
		await merchant.finish_sale(self,origin.mesh,cost)
		_close_sold_pile()
		resolving_motion = false
	elif origin.has("rect"):
		var destination := {"rect": deck_rect, "height": 0.18, "art": origin.art}
		departing = {"start": origin, "landing": destination}
	await _present_unit_changes(previous, {}, is_instance_valid(board_fan), departing)

func _finish_order() -> void :
	if resolving_motion: return
	if rules.state.phase == "move" and not selected.is_empty(): await _stage_move([])
	if merchant.open and rules.state.phase == "shop":
		resolving_motion = true
		await merchant.leave(self)
		resolving_motion = false
	if shop_lab.active():
		shop_lab.restore(self)
		return
	rules.finish_order()
	render()

func _holdings(seat: int) -> void :
	if placing_order or resolving_motion: return
	var player: Dictionary = rules.state.players[seat]
	var names: Array = player.support + player.gear
	var heading := "%s’s holdings  ·  %d Might  ·  %d Shield" % [Rules.SEATS[seat], player.arm, player.sh]
	if names.is_empty():
		var sheet := _overlay(heading)
		label(sheet, "No support cards or spare Gear.", 16)
		if not player.discard.is_empty(): button(sheet, "Discard pile", _pile.bind("Discard pile", player.discard))
		button(sheet, "Close", render)
	else:
		_pile(heading, names)
		if seat == 0 and rules.can_reorder_supports(0):
			var x := 129 if player.discard.is_empty() else 239
			if x + 122 > get_viewport_rect().size.x:
				_plate_button(modal, "Reorder", Rect2(14, 56, 110, 38), _arrange_supports)
			else:
				_plate_button(modal, "Reorder", Rect2(x, 11, 110, 38), _arrange_supports)
		if not player.discard.is_empty():
			var button_rect := Rect2(129, 13, 105, 37)
			_plate_button(modal, "Discard pile", button_rect, _pile.bind("Discard pile", player.discard))

func _arrange_supports(selected := -1) -> void:
	if not rules.can_reorder_supports(0): return
	if is_instance_valid(board_fan):
		board_fan.close(false)
		board_fan = null
	var sheet := _overlay("Support order")
	var row: Array = rules.state.players[0].support
	var hint := "Resolve left to right. Pick a card to move."
	if selected >= 0: hint = "%s · Choose its new position." % row[selected]
	var instructions := label(sheet, hint, 15)
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var preview := SupportRow.new()
	sheet.add_child(preview)
	preview.build(rules.state.cards, row, selected, get_viewport_rect().size)
	preview.moved.connect(func(from_slot, to_slot):
		if from_slot < 0:
			_arrange_supports(to_slot)
		else:
			rules.reorder_support(0, from_slot, to_slot)
			_arrange_supports())
	button(sheet, "Done", render)

func _pile(heading: String, names: Array, sources: Array[Node3D] = []) -> void :
	HandMotion.release_focus(self)
	hover_preview.begin_inspection()
	if is_instance_valid(board_fan):
		board_fan.close(false)
		board_fan = null
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
	content.hide()
	modal = Control.new()
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var viewport := get_viewport_rect().size
	modal.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_close_map_pile())
	_plate_button(modal, "Back to map", Rect2(14, 10, 110, 40), _close_map_pile)
	if names.is_empty():
		_at_rect(modal, label(modal, heading, 22), Rect2(125, 12, viewport.x - 250, 40))
		return
	var home: Vector3 = table._project(viewport * Vector2(0.5, 0.6), 0.1)
	_show_fan(heading, names, Rect2(), null, home, sources)

func _retract_inspector(retracted: bool, held: Node3D = null) -> void:
	if not is_instance_valid(board_fan) or board_fan.retracted == retracted: return
	HandMotion.release_focus(self)
	if not is_instance_valid(held): hover_preview.suspend_until_motion()
	var feel := preload("res://map/feel.gd").values
	var duration: float = (feel.hand_retract_ms if retracted else feel.return_ms) * 0.001
	board_fan.retract_inspection(retracted, held, duration)

func _close_sold_pile() -> void:
	# The sale has already landed. A normal close would fly the sold
	# sheet back into its original pile just before the board redraw.
	if not is_instance_valid(board_fan): return
	HandMotion.release_focus(self)
	hover_preview.suspend_until_motion()
	board_fan.close(false)
	board_fan = null

func _close_map_pile() -> void:
	if is_instance_valid(drag_mesh) or resolving_motion: return
	board_access.inspector_closed()
	HandMotion.release_focus(self)
	hover_preview.suspend_until_motion()
	if is_instance_valid(board_fan):
		if board_fan.closing: return
		board_fan.close(true)
		await board_fan.closed
		board_fan = null
		hover_preview.suspend_until_motion()
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
		modal = null
	if is_instance_valid(content): content.show()
	if rendered_size != get_viewport_rect().size: render()
	else: _continue_map()

func _return_to_map() -> void :
	render()

func _score() -> void :
	if battle_lab.active():
		battle_lab.complete(self)
		return
	if animated_score_round != rules.state.round_number:
		animated_score_round = rules.state.round_number
		if not Motion.skip_visuals() and rules.state.round_points.any( func(entry): return entry.points > 0):
			await _animate_points()
	var sheet := _overlay("Round %d scoring" % rules.state.round_number)
	for points in rules.state.round_points:
		label(sheet, "%s  ·  %s" % [rules.location_name(points.at),
			"%s +%d VP" % [Rules.SEATS[points.seat], points.points] if points.seat >= 0 else "Unoccupied"], 17)
	label(sheet, _score_text(rules.state.scores), 22)
	if rules.state.winner >= 0:
		label(sheet, "You win" if rules.state.winner == 0 else "Rival wins", 24)
		button(sheet, "New Map match", func(): open(rules.state.target))
		button(sheet, exit_label, func(): exited.emit())
		return
	var chooser := rules.first_chooser()
	if chooser == 0:
		label(sheet, "You trail in VP. Choose who starts next round.", 17)
		var choices := HBoxContainer.new()
		sheet.add_child(choices)
		for seat in 2:
			var choice := button(choices, "Go first" if seat == 0 else "Go second", _start_next_round.bind(chooser, seat))
			Hud.apply(choice, "primary", get_viewport_rect().size.x <= 640)
			choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return
	var starter := -1
	if chooser == 1:
		var score_modal := modal
		var state := rules.state
		await ai.think(rules, get_tree())
		if not is_inside_tree() or state != rules.state or not is_instance_valid(score_modal) or score_modal != modal: return
		starter = ai.choose_starter(rules)
		label(sheet, "Rival chose to go first." if starter == 1 else "Rival chose to go second. You start.", 17)
	else:
		label(sheet, "Tied score. You start next round." if rules.automatic_starter() == 0 else "Tied score. Rival starts next round.", 17)
	var advance := _start_next_round.bind(chooser, starter)
	if on_map: confirmation.offer(modal, "Next round", advance)
	else: button(sheet, "Recover units and start next round", advance)

func _animate_points() -> void :
	resolving_motion = true
	var blocker := _block_motion_input()
	var tally := rules.state.scores.duplicate()
	for entry in rules.state.round_points:
		if entry.seat >= 0: tally[entry.seat] -= entry.points
	score_label.text = _score_text(tally)
	await get_tree().process_frame
	for entry in rules.state.round_points:
		if entry.points <= 0: continue
		var field: Rect2 = field_cards[entry.at].rect
		var badge := label(self, "+%d VP" % entry.points, 23)
		badge.add_theme_font_override("font", Hud.TYPE)
		_ink(badge)
		badge.modulate = COLORS[entry.seat].lightened(0.22)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.z_index = 3
		badge.position = field.get_center() - badge.get_minimum_size() * 0.5
		var score_rect := score_label.get_global_rect()
		var end := Vector2(score_rect.position.x + score_rect.size.x * (0.1 if entry.seat == 0 else 0.62), score_rect.get_center().y)
		var motion := Motion.tween(self)
		motion.tween_interval(0.13)
		motion.tween_property(badge, "position", end - badge.get_minimum_size() * 0.5, 0.48).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		motion.parallel().tween_property(badge, "modulate:a", 0.0, 0.17).set_delay(0.34)
		await motion.finished
		tally[entry.seat] += entry.points
		score_label.text = _score_text(tally)
		badge.queue_free()
	blocker.queue_free()
	resolving_motion = false

func _start_next_round(chooser: int, starter: int) -> void :
	var home := rules.recovering(0)
	if home.size() > Rules.CAP:
		_choose_units("Choose five units to keep at base", home,
			"The remaining units are discarded. Their Gear returns to your supply.", _resolve_recovery.bind(chooser, starter), _score)
	else: _resolve_recovery([], chooser, starter)

func _resolve_recovery(keep: Array, chooser: int, starter: int) -> void :
	if resolving_motion: return
	var previous := unit_visuals.duplicate()
	if rules.next_round(keep, chooser, starter): _present_unit_changes(previous)

func _choose_units(title: String, units: Array, detail: String, done: Callable, cancel: = Callable()) -> void :
	var sheet := _overlay(title)
	label(sheet, detail, 15)
	var retained := []
	var confirm := Button.new()
	for unit in units:
		var check := CheckButton.new()
		check.text = unit.name + ((" · " + unit.gear) if not unit.gear.is_empty() else "")
		sheet.add_child(check)
		check.toggled.connect( func(on):
			if on: retained.append(unit.id)
			else: retained.erase(unit.id)
			confirm.disabled = retained.size() != Rules.CAP)
	confirm.text = "Confirm five"
	confirm.disabled = true
	confirm.pressed.connect( func(): done.call(retained))
	sheet.add_child(confirm)
	if on_map:
		confirm.hide()
		confirmation.offer(modal,"Keep five",done.bind(retained),func(): return retained.size() == Rules.CAP)
	button(sheet, "Cancel", cancel if cancel.is_valid() else render)

func _formation(staged := {}) -> void:
	focused_field = -1
	var sources := {}
	if on_map:
		sources = battle_transition.prepare(self)
		for id in sources:
			if staged.has(id): sources[id] = staged[id].rect
		battle_transition.backdrop(self)
	else:
		table._reset_zoom()
		board.reset()
		_legacy_overlay()
	var player: Dictionary = rules.state.players[0]
	var bonus := rules.battle_bonuses(0)
	var draft := Draft.new()
	draft.configure_map(rules.state.combat, rules.state.battle.armies[0],
		{"arm": player.arm + bonus.arm, "sh": player.sh + bonus.sh}, player.gear)
	var screen = FormationView.new() if on_map else Editor.new()
	content.add_child(screen)
	if on_map: screen.present_map(self,draft,sources)
	else: screen.present(draft, "Battle at " + rules.location_name(rules.state.battle.at), "Your lineup", "Fight", false, "", map_glossary)
	screen.locked.connect(_launch_battle.bind(screen, draft))
	confirmation.formation = screen
	confirmation.refresh(self,true)

func _launch_battle(editor, draft: Draft) -> void:
	if resolving_motion or rules.state.phase != "formation": return
	resolving_motion = true
	if ai.difficulty == "hard":
		var state := rules.state
		await ai.think(rules,get_tree(),1)
		if not is_inside_tree() or state != rules.state or not is_instance_valid(editor) or state.phase != "formation":
			resolving_motion = false
			return
	var sources := {}
	if on_map:
		sources = editor.gather_sources()
	elif not Motion.skip_visuals():
		await editor.gather()
		if not is_instance_valid(editor) or not is_inside_tree(): return
		if is_instance_valid(editor.gather_face):
			sources[0] = editor.gather_face.get_global_rect()
	var formations := [draft.deck, ai.formation(rules, 1)]
	resolving_motion = false
	var result := rules.enter_battle(formations)
	if on_map and wear_history():
		match_wear.commit_gear(editor.extras)
		wear_sequence += 1
		match_wear.record("%s/%s" % [rules.state.rng.seed,wear_sequence],result.battle.frames,
			rules.state.battle.at,hover_preview.tuning.lighting)
	_playback(result, sources)

func _legacy_overlay() -> void:
	clear()
	content = ColorRect.new()
	content.color = Color("#211d18bc")
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _playback(state: Dictionary, sources := {}) -> void:
	if on_map: battle_transition.backdrop(self)
	else: _legacy_overlay()
	var screen = BattleView.new() if on_map else Playback.new()
	content.add_child(screen)
	if on_map:
		screen.present_map(self,state,sources)
	else: screen.present(state, Rules.SEATS, rules.state.combat, map_glossary)
	confirmation.playback = screen
	if on_map and not attack_lab.active() and not battle_lab.active(): attack_lab.remember(self,state)
	confirmation.refresh(self,true)
	screen.proceed.connect( func():
		if resolving_motion or rules.state.phase != "battle": return
		if attack_lab.active():
			attack_lab.restore(self)
			return
		resolving_motion = true
		if on_map:
			await screen.showdown.finish(state.battle)
			if not is_instance_valid(screen) or not screen.is_inside_tree() or not is_inside_tree(): return
			await battle_transition.release(self,screen.showdown)
			if not is_instance_valid(screen) or not is_inside_tree(): return
		var previous := battle_transition.capture(self,screen) if on_map else unit_visuals.duplicate()
		var field: int = rules.state.battle.at
		var armies: Array = rules.state.battle.armies[0] + rules.state.battle.armies[1]
		var before_recovery: Array = rules.state.players.map( func(player): return player.recover.size())
		var slots := _unit_slots(unit_areas[field], armies.size()) if not on_map else []
		for index in slots.size():
			var unit: Dictionary = armies[index]
			previous[unit.id] = {"at": field, "rect": slots[index], "height": 0.23, "ready": true}
		var last_id: int = rules.state.board.next_id
		rules.finish_battle(state.battle)
		var winner: int = state.battle.winner
		if on_map and wear_history() and winner in [0,1] and rules.state.board.next_id > last_id:
			var spawned := rules.at(winner,field).filter(func(unit): return unit.id > last_id and unit.name == "Drifter")
			match_wear.adopt_summons(state.battle.frames.back().snap[winner],spawned)
		var owner := rules.control(field)
		if on_map and owner>=0:
			tabletop.flags[field] = {"board":rules.state.board.get_instance_id(),"seat":owner,"elapsed":-1.}
		var held_line: String = ["You hold", "Rival holds"][owner] if owner >= 0 else "Unoccupied"
		var recovery := int(rules.state.players[0].recover.size()) - int(before_recovery[0])
		var battle_line: String = "%s · %s" % [rules.location_name(field), held_line]
		if recovery > 0: battle_line += " · %d recovering at base" % recovery
		order_cue = {"at": field, "seat": owner if owner >= 0 else 0, "text": battle_line}
		_present_unit_changes(previous))
	if not on_map: screen.play_entrance(sources)

func _schedule_ai() -> void :
	if pending_ai or placing_order or resolving_motion or focused_field >= 0 or is_instance_valid(modal): return
	pending_ai = true
	await get_tree().create_timer(0.73 if merchant.open else 0.37).timeout
	# Redraws can replace a tween before it signals completion.
	while is_inside_tree() and merchant.open and merchant.slide and merchant.slide.is_valid() and merchant.slide.is_running():
		await get_tree().process_frame
	if not is_inside_tree():
		pending_ai = false
		return
	if rules.state.active != 1 or focused_field >= 0 or is_instance_valid(modal) or rules.state.phase in ["formation", "battle", "score"]:
		pending_ai = false
		return
	var current := rules
	var thinking_rival := ai
	await ai.think(rules,get_tree())
	pending_ai = false
	if not is_inside_tree() or current != rules or rules.state.active != 1 or focused_field >= 0 or is_instance_valid(modal): return
	if thinking_rival != ai:
		_schedule_ai()
		return
	if rules.state.phase == "draft":
		_draft_pick(ai.pick_draft(rules))
	elif rules.state.phase == "planning":
		var next := ai.plan_order(rules)
		_submit_order(next.action, next.at, 1)
	elif rules.state.phase == "resolve":
		_reveal_order(ai.reveal_at(rules))
	else:
		var previous := unit_visuals.duplicate()
		var rival := location_rects[Rules.BASES[1]] as Rect2
		var card_size := Vector2(card_height * UNIT_RATIO, card_height)
		var source := Rect2(Vector2(rival.end.x + 10, rival.position.y + 24), card_size)
		var old_count: int = rules.state.market.hand.size()
		var old_costs := merchant.hand_costs(self) if merchant.open else []
		var offers: Array = rules.shop_offers()
		var committed := ai.resolve_action(rules)
		var pickup := {"rect":source}
		if merchant.open and not committed.is_empty() and committed[0] == "buy":
			pickup = _purchase_source(1,committed[1],offers[committed[1]])
		if merchant.open and rules.state.phase == "shop" and rules.state.market.hand.size() > old_count:
			var cost: int = rules.state.cards[rules.state.market.hand[old_count]].cost
			merchant.prepare_draw(self,cost)
			merchant.first_new = old_count
		elif merchant.open and rules.state.phase != "shop":
			resolving_motion = true
			await merchant.leave(self,1,old_costs)
			resolving_motion = false
		_present_unit_changes(previous, pickup)

func _new_map() -> void:
	choice = ""
	choice_index = -1
	selected.clear()
	focused_field = -1
	open(rules.state.target, table)

func _reset_fixture(full: bool) -> void:
	choice = ""
	choice_index = -1
	selected.clear()
	focused_field = -1
	open(10, table, preload("res://map_lab/positions.gd").create(full))

func _menu() -> void :
	if placing_order or resolving_motion: return
	var sheet := _overlay("Map match")
	button(sheet, "Resume", _return_to_map)
	var strength := OptionButton.new()
	strength.name = "MapDifficulty"
	for level in Rival.LEVELS: strength.add_item("Rival · " + level.capitalize())
	strength.select(Rival.LEVELS.find(ai.difficulty))
	Hud.apply(strength, "secondary", get_viewport_rect().size.x <= 640)
	sheet.add_child(strength)
	strength.item_selected.connect(func(index): ai = Rival.new(Rival.LEVELS[index]))
	if battle_lab.active():
		button(sheet, "Return to match", battle_lab.restore.bind(self))
	elif shop_lab.active():
		button(sheet, "Return to match", shop_lab.restore.bind(self))
	elif fixture:
		button(sheet, "Reset · Three units", _reset_fixture.bind(false))
		button(sheet, "Reset · Five units", _reset_fixture.bind(true))
		button(sheet, "New Map match", _new_map)
	button(sheet, exit_label, func(): exited.emit())

func _overlay(title: String, dock_to_bottom: = false) -> VBoxContainer:
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
	var cover := ColorRect.new()
	cover.color = Color(0.02, 0.02, 0.02, 0.18 if dock_to_bottom else 0.67)
	modal = cover
	add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center: Container
	if dock_to_bottom:
		var dock := VBoxContainer.new()
		dock.alignment = BoxContainer.ALIGNMENT_END
		center = dock
		cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else: center = CenterContainer.new()
	modal.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = minf(get_viewport_rect().size.x - 28, 744)
	if dock_to_bottom: panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel", _style(Color("#27241d"), Color("#94744c"), 14))
	center.add_child(panel)
	var sheet := VBoxContainer.new()
	sheet.add_theme_constant_override("separation", 7)
	panel.add_child(sheet)
	label(sheet, title, 22)
	return sheet

func _aim_drop(location: int, data) -> bool:
	var valid := _can_drop(location, data)
	if on_map and is_instance_valid(drag_mesh):
		table.map_drag_target = location_rects[location].get_center() if valid else Vector2.INF
	return valid

func _location_receiver(target: Control, location: int) -> void :
	target.set_drag_forwarding(Callable(), func(_position, value): return _aim_drop(location, value),
		func(_position, value): _drop(location, value))

func _hover_card(source: Control, mesh: MeshInstance3D, pop := 18.0) -> void :
	if not mesh.has_meta("slot_pose"): mesh.set_meta("slot_pose", mesh.global_transform)
	# Board cards retain their slot and stack order. Mirage tilts exposed prints.
	if on_map: return
	source.mouse_entered.connect( func():
		if not placing_order and not resolving_motion and not get_viewport().gui_is_dragging():
			table._show_hover(mesh, pop))
	source.mouse_exited.connect( func():
		if table.hovered_card == mesh: table._show_hover(null))

func _drag(source: Control, payload: Dictionary, mesh: MeshInstance3D, location: = -1) -> void :
	# Rearranging owned supports is optional even when a phase asks for another action.
	var actionable: bool = payload.kind != "support" or rules.can_sell_support(payload.index,payload.title)
	if on_map and actionable and (_has_drop_target(payload) or (payload.kind == "unit" and payload.id in selected)):
		SelectionFX.new().attach(self,mesh,source,payload)
	var start := func(_position):
		if mesh.has_meta("inspector_slot") and (not is_instance_valid(board_fan) or not board_fan.ready_for_input or board_fan.retracted): return null
		if placing_order or resolving_motion or has_meta("returning_hand") or mesh.has_meta("returning_to_slot") or (source is Button and source.disabled): return null
		if not _has_drop_target(payload):
			table.reject_card_drag(mesh)
			return null
		hover_preview.pickup()
		if mesh.has_meta("inspector_slot"): _retract_inspector(true, mesh)
		board_access.pickup(payload.kind)
		# Identify the highest print once at pickup. While held, the low edge
		# must clear even a full stack as the card follows a fast pointer.
		var clearance := 0.0
		if on_map:
			clearance = board.standard_clearance()
			# Folded shop decks have no card hit controls but still rise under the drag.
			if payload.kind == "sale" or (payload.kind == "support" and merchant.open):
				for height in merchant.deck_heights.values():
					clearance = maxf(clearance, height + Tabletop.L.TileStock.CARD_THICKNESS)
			for hit in card_hits:
				if is_instance_valid(hit) and is_instance_valid(hit.card) and hit.card != mesh and hit.card.is_visible_in_tree() and not hit.card.has_meta("hand_slot"):
					clearance = maxf(clearance, hit.card.global_position.y + Tabletop.L.TileStock.CARD_THICKNESS)
		var lift_ms: float = hover_preview.tuning.shop.tray_pickup_ms if on_map and mesh.has_meta("tray_slot") else -1.0
		table.begin_map_drag(mesh, pointer, clearance, card_height * Tabletop.L.HAND_SCALE if on_map and payload.kind in ["order","purchase","draft"] else 0.0, lift_ms)
		if on_map: HeldFinish.set_held(mesh, true)
		drag_mesh = mesh
		if on_map and payload.kind == "unit" and rules.state.phase == "produce_move" and payload.id not in selected:
			for at in location_rects:
				if rules.can_produce_shift(payload.id, at):
					drag_guides[at] = _make_guide(self, at, true)
		if on_map and payload.kind == "purchase": merchant.start_purchase(self,mesh,payload.index)
		if on_map and payload.kind == "draft":
			HandMotion.retract(self,mesh)
			drag_guides[Rules.BASES[0]] = _make_guide(self,Rules.BASES[0],false)
			_receive_guides(payload)
		if on_map and payload.kind in ["support","sale"]:
			if payload.kind == "support" and rules.can_reorder_supports(0):
				drag_guides[3] = _make_guide(self,3,false)
			if payload.kind == "sale" or rules.can_sell_support(payload.index,payload.title):
				merchant.start_sale(self,payload)
			else:
				_receive_guides(payload)
		if payload.kind == "order":
			if on_map and not choice.is_empty(): _clear_order_choice()
			_retract_order_hand(mesh)
			_show_order_targets(payload.action)
		source.set_drag_preview(Control.new())
		return payload
	if location < 0: source.set_drag_forwarding(start, Callable(), Callable())
	else: source.set_drag_forwarding(start, func(_position, value): return _aim_drop(location, value),
		func(_position, value): _drop(location, value))

func _has_drop_target(payload: Dictionary) -> bool:
	if rules.state.active != 0: return false
	match payload.kind:
		"order": return location_rects.keys().any( func(at): return _legal_order_target(at, payload.action))
		"purchase": return rules.can_start_purchase(0, payload.index)
		"draft":
			var index: int = payload.get("index",-1)
			return rules.state.phase == "draft" and index >= 0 and index < rules.state.draft.size() and rules.state.draft[index] == payload.get("title")
		"support": return choice.is_empty() and (rules.can_reorder_supports(0) or rules.can_sell_support(payload.index,payload.title))
		"sale": return rules.sale_cost(payload.id) > 0
		"unit":
			if rules.state.phase == "produce_move":
				return location_rects.keys().any( func(at): return rules.can_produce_shift(payload.id, at))
			return rules.state.phase == "move" and _can_drop(rules.state.order.at, payload)
	return false

func _legal_order_target(location: int, action: String) -> bool:
	return rules.can_place_order(0, action, location)

func _order_target_quad(location: int) -> PackedVector2Array:
	if location < 3:
		var card: Node3D = field_cards[location].mesh
		return table._face_quad(card.global_transform)
	if on_map:
		var hem := PackedVector2Array()
		for point in tabletop.rug_corners[location - 3]:
			hem.append(table.cam.unproject_position(point))
		return hem
	var rect: Rect2 = location_rects[location]
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])

func _make_guide(parent: Control, location: int, follow_pointer: bool) -> OrderGuide:
	var guide := OrderGuide.new()
	parent.add_child(guide)
	guide.setup(self, location, _order_target_quad(location), follow_pointer)
	return guide

func _show_order_targets(action: String) -> void :
	drag_action = action
	for location in location_rects:
		if not _legal_order_target(location, action): continue
		drag_guides[location] = _make_guide(self, location, false)

	_receive_guides({"kind":"order", "action":action})

func _receive_guides(payload: Dictionary, deck := Rect2(), cost := 0) -> void:
	drop_surface = DropReceiver.new()
	add_child(drop_surface)
	drop_surface.setup(self, payload, deck, cost)

func _end_drag(return_home: = true) -> Tween:
	if on_map and is_instance_valid(drag_mesh): HeldFinish.set_held(drag_mesh, false)
	var motion: Tween
	if is_instance_valid(table): motion = table.end_map_drag(return_home)
	if return_home and on_map: support_motion.restore(self)
	if return_home and is_instance_valid(drag_mesh) and drag_mesh.has_meta("inspector_slot"):
		_retract_inspector(false, drag_mesh)
	if return_home and merchant.open and is_instance_valid(drag_mesh) and is_instance_valid(drop_surface) and (drop_surface.expected.kind != "support" or drag_guides.has(DropReceiver.SALE)):
		merchant.cancel(self,drag_mesh,motion)
	if is_instance_valid(drag_mesh):
		# A release isn't a fresh hover, even if a redraw replaces the hit control.
		hover_preview.resume_from = pointer
		if return_home and (not drag_action.is_empty() or (is_instance_valid(drop_surface) and drop_surface.expected.kind == "draft")):
			hover_preview.suspend_until_motion()
			if on_map: HandMotion.restore(self, drag_mesh, motion)
	drag_mesh = null
	drag_action = ""
	hovered_destination = -1
	if is_instance_valid(drop_surface):
		drop_surface.hide()
		drop_surface.queue_free()
	drop_surface = null
	for guide in drag_guides.values(): guide.fade_out()
	drag_guides.clear()
	return motion

func _style(fill: Color, border: Color, margin: = 6) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	for edge in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]: style.set_content_margin(edge, margin)
	return style

func label(parent: Control, words: String, size_px: int) -> Label:
	var node := Label.new()
	node.text = words
	node.add_theme_font_size_override("font_size", size_px)
	if node.get_parent() == null: parent.add_child(node)
	return node

func button(parent: Control, words: String, action: Callable) -> Button:
	var node := Button.new()
	node.text = words
	Hud.apply(node, "secondary", get_viewport_rect().size.x <= 640)
	if node.get_parent() == null: parent.add_child(node)
	node.pressed.connect(action)
	return node

func _process(delta: float) -> void:
	lighting.tick(delta)
	if on_map and is_instance_valid(board) and board.is_inside_tree(): board.stir_standards(delta)
	if opening.running:
		opening.tick(self,delta)
		return
	board_access.tick(self,delta)
	confirmation.refresh(self)

func _input(event: InputEvent) -> void :
	if event is InputEventKey and get_viewport().gui_get_focus_owner() is LineEdit:
		return
	if opening.running:
		if event is InputEventMouse and hover_preview.tuning.contains_point(event.position): return
		if event is InputEventKey and event.keycode in [KEY_F6, KEY_F7, KEY_F8]: return
		if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_SPACE,KEY_ESCAPE]):
			opening.finish(self)
		get_viewport().set_input_as_handled()
		return
	if confirmation.shortcut(self,event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouse and hover_preview and hover_preview.tuning.contains_point(event.position) and not get_viewport().gui_is_dragging(): return
	if event is InputEventMouse or event is InputEventScreenDrag or event is InputEventScreenTouch:
		pointer = event.position
		if is_instance_valid(table) and is_instance_valid(table.map_drag_card):
			table.map_drag_target = Vector2.INF
			table._track_drag(pointer)
		if is_instance_valid(drop_surface): drop_surface.aim()
	var click: bool = event is InputEventMouseButton and event.pressed
	if get_viewport().gui_is_dragging() and is_instance_valid(drag_mesh) and (event.is_action_pressed("ui_cancel") or (click and event.button_index == MOUSE_BUTTON_RIGHT)):
		get_viewport().gui_cancel_drag()
		get_viewport().set_input_as_handled()
		return
	if click and board_access.press(self,event.button_index):
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(modal) and is_instance_valid(board_fan) and not board_fan.dock.has_area():
		if event.is_action_pressed("ui_cancel"):
			_close_map_pile()
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			board_fan.scroll(-72 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 72)
			get_viewport().set_input_as_handled()
		return
	if placing_order or resolving_motion or not drag_action.is_empty() or is_instance_valid(modal) or not rules: return
	if not choice.is_empty() and event.is_action_pressed("ui_cancel"):
		_cancel_order_choice()
		get_viewport().set_input_as_handled()
		return
	if rules.state.phase == "move" and not selected.is_empty() and event.is_action_pressed("ui_cancel"):
		_stage_move([])
		get_viewport().set_input_as_handled()
		return
	if focused_field >= 0 and event.is_action_pressed("ui_cancel"):
		_unfocus()
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or not event.pressed: return
	if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and focused_field >= 0:
		_unfocus()
		get_viewport().set_input_as_handled()
	elif event.button_index == MOUSE_BUTTON_WHEEL_UP and not merchant.open and focused_field < 0 and rules.state.phase in ["planning", "resolve", "move", "shop"]:
		for location in 3:
			if location_rects.has(location) and location_rects[location].has_point(event.position):
				_focus_field(location)
				get_viewport().set_input_as_handled()
				return

func _focus_field(location: int) -> void :
	if placing_order or resolving_motion or not field_cards.has(location): return
	focused_field = location
	render()

func _unfocus() -> void :
	focused_field = -1
	render()

func _close_focus_panel() -> void :
	if is_instance_valid(focus_panel):
		remove_child(focus_panel)
		focus_panel.queue_free()
	focus_panel = null

func _show_focus() -> void :
	var focus: Dictionary = field_cards[focused_field]
	var card: MeshInstance3D = focus.mesh
	var area: Rect2 = focus.rect
	var viewport := get_viewport_rect().size
	var scale_to := clampf(minf(viewport.x * 0.77 / area.size.x, viewport.y * 0.7 / area.size.y), 1.32, 2.85)
	table._zoom_at(area.get_center(), Vector2(viewport.x * 0.5, viewport.y * 0.48), scale_to)
	content.hide()
	focus_panel = Control.new()
	focus_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(focus_panel)
	focus_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back := _plate_button(focus_panel, "Full map", Rect2(15, 12, 112, 37), _unfocus)
	back.tooltip_text = "Return to the full map (Escape or scroll down)"
	var field: Dictionary = rules.state.board.fields[focused_field]
	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel", _style(Color("#29251eee"), Color("#d4b57d"), 8))
	_at_rect(focus_panel, info, Rect2(viewport.x * 0.1, viewport.y - 55, viewport.x * 0.8, 44))
	var rule := label(info, field.effect, 16 if viewport.x > 600 else 12)
	rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var corners: PackedVector2Array = table._face_quad(card.global_transform)
	var hit_rect := Rect2(corners[0], Vector2.ZERO)
	for point in corners: hit_rect = hit_rect.expand(point)
	var read_card := _hit(focus_panel, hit_rect, func(): pass)
	read_card.accessibility_name = "Inspect " + field.name
	hover_preview.register(read_card, card, FIELD_RATIO)
