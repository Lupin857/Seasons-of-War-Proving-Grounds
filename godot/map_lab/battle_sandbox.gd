extends "res://map_lab/sandbox_session.gd"

const Positions = preload("res://map_lab/positions.gd")
var field: OptionButton
var back: Button
var status: Label
var _running := false

func setup(s, tuning) -> void:
	var rows: GridContainer = tuning.battle_rows
	var controls := [tuning._label(rows,"Mobilize test",tuning.HUD.BRASS)]
	field = OptionButton.new()
	for where in ["Left field","Middle field","Right field"]: field.add_item(where)
	field.select(1)
	rows.add_child(field)
	controls.append(field)
	back = tuning._button(rows,"Back to match",restore.bind(s))
	back.disabled = true
	controls.append(back)
	controls.append(tuning._button(rows,"Attack first",start.bind(s,0)))
	controls.append(tuning._button(rows,"Defend first",start.bind(s,1)))
	status = tuning._label(rows,"Two orders")
	controls.append(status)
	for i in controls.size(): rows.move_child(controls[i],i)

func busy(s) -> bool:
	return _running or s.placing_order or s.resolving_motion or is_instance_valid(s.drag_mesh) or is_instance_valid(s.table.map_drag_card) or s.get_viewport().gui_is_dragging()

func start(s, attacker: int) -> void:
	if s.shop_lab.active():
		status.text = "Exit Shop test"
		return
	if not s.on_map or busy(s) or is_instance_valid(s.board_fan) or s.focused_field >= 0:
		status.text = "Finish action"
		return
	if not active() and (s.rules.state.phase in ["formation","battle","score"] or s.rules.state.active != 0 or is_instance_valid(s.modal) or s.pending_ai):
		status.text = "Wait for turn"
		return
	var game := Positions.create(false)
	var state := game.state
	var first := field.selected
	var second := 2 if first != 2 else 0
	for pile in state.board.stacks: pile.clear()
	# Both fights have their own defenders. Reserve a separate attacking
	# force for the second order so a first-round wipe cannot block it.
	for seat in 2:
		state.players[seat].units = state.players[seat].units.filter(func(u): return u.at < 3)
		for unit in state.players[seat].units:
			unit.at = second if seat == attacker else first
		var site := first if seat == attacker else second
		var origin := 0 if site == 1 else 3 + seat
		for tier in 3:
			game.add_unit(seat,state.market.unit_decks[tier].pop_front(),origin)
		state.board.stacks[site].append({"action":"Mobilize","seat":seat,"at":site})
	# Give the player both a consumable and reusable gear to try on the row.
	state.players[0].sh = 2
	for title in ["Battle Axe","Heirloom Blade"]:
		if title in state.market.stock: state.market.stock.erase(title)
		else: state.market.row.erase(title)
		state.players[0].gear.append(title)
	state.market.refill()
	state.phase = "resolve"
	state.active = attacker
	suspend(s,game)
	back.disabled = false
	status.text = "Test active"
	s.render()

func rival_turn(s) -> void:
	if _running: return
	_running = true
	var game = s.rules
	var where: int = game.exposed(1).front()
	await s.get_tree().create_timer(0.45).timeout
	if not is_instance_valid(s) or not s.is_inside_tree() or s.rules != game:
		_running = false
		return
	await s._reveal_order(where)
	var previous: Dictionary = s.unit_visuals.duplicate()
	var origin := 0 if where == 1 else 4
	var army: Array = game.at(1,origin).map(func(u): return u.id)
	_running = false
	if not game.move(army): game.finish_order()
	s._present_unit_changes(previous)

func complete(s) -> void:
	var panel = s._overlay("Both Mobilize orders complete")
	s.button(panel,"Attack first",start.bind(s,0))
	s.button(panel,"Defend first",start.bind(s,1))
	s.confirmation.offer(s.modal,"Back to match",restore.bind(s))

func restore(s) -> void:
	if not active() or busy(s): return
	back.disabled = true
	status.text = "Two orders"
	resume(s)
