extends RefCounted

# A disposable rules instance drives the real merchant, input and animation
# paths. The suspended match never receives a sandbox command.
const Positions = preload("res://map_lab/positions.gd")
const WATER := 12
var _saved := {}
var _army: OptionButton
var _status: Label
var _back: Button
var _replay: Button

func active() -> bool:
	return not _saved.is_empty()

func setup(screen, tuning) -> void:
	var rows: GridContainer = tuning.shop_rows
	tuning._label(rows, "Shop sandbox", tuning.HUD.BRASS)
	_army = OptionButton.new()
	for count in 6:
		_army.add_item("%d starting units" % count)
	_army.select(2)
	rows.add_child(_army)
	_back = tuning._button(rows, "Back to match", restore.bind(screen))
	_back.disabled = true
	tuning._button(rows, "Reset decks", start.bind(screen,0))
	tuning._button(rows, "One draw", start.bind(screen,1))
	tuning._button(rows, "Buy & sell", start.bind(screen,2))
	_replay = tuning._button(rows, "Replay entrance", replay.bind(screen))
	_replay.disabled = true
	_status = tuning._label(rows, "Choose a stage to start")
	tuning._label(rows, "Water refills")

func _available(s) -> bool:
	if not s.on_map or s.resolving_motion or s.placing_order or is_instance_valid(s.drag_mesh) or is_instance_valid(s.modal) or is_instance_valid(s.board_fan) or s.focused_field >= 0:
		_status.text = "Finish the current action"
		return false
	if s.rules.state.active != 0 or s.rules.state.phase in ["battle", "formation", "score"]:
		_status.text = "Wait for your turn"
		return false
	return true

func start(s, draws: int) -> void:
	if not _available(s): return
	var game := Positions.create(false)
	var state := game.state
	state.players[0].units = state.players[0].units.filter(func(u): return u.at != 3)
	state.players[0].water = WATER
	# Recruit from the actual decks so sales and deck counts stay consistent.
	for i in _army.selected:
		game.add_unit(0, state.market.unit_decks[i % 3].pop_front(), 3)
	for stack in state.board.stacks: stack.clear()
	state.active = 0
	state.phase = "resolve"
	state.board.stacks[3].append({"action":"Shop","seat":0,"at":3})
	if not game.reveal(3): return
	for i in draws:
		if not game.draw_units(0,i+1): return
	if not active():
		_saved = {"rules":s.rules, "fixture":s.fixture, "choice":s.choice, "index":s.choice_index,
			"selected":s.selected.duplicate(), "cue":s.order_cue.duplicate(), "round":s.animated_score_round}
	s.choice = ""
	s.choice_index = -1
	s.selected.clear()
	s.order_cue.clear()
	s.fixture = true
	s.rules = game
	s.map_glossary = game.inspection_glossary()
	_back.disabled = false
	_replay.disabled = false
	_status.text = "Sandbox active"
	s.merchant.reset_motion()
	s.render()

func replay(s) -> void:
	if not active() or not _available(s): return
	s.merchant.reset_motion()
	s.render()

func refill(s) -> void:
	var player: Dictionary = s.rules.state.players[0]
	player.water = maxi(WATER, player.water)

func restore(s) -> void:
	if not active() or s.resolving_motion or s.placing_order or is_instance_valid(s.drag_mesh): return
	s.rules = _saved.rules
	s.fixture = _saved.fixture
	s.map_glossary = s.rules.inspection_glossary()
	s.choice = _saved.choice
	s.choice_index = _saved.index
	s.selected = _saved.selected
	s.order_cue = _saved.cue
	s.animated_score_round = _saved.round
	_saved.clear()
	_back.disabled = true
	_replay.disabled = true
	_status.text = "Choose a stage to start"
	s.merchant.reset_motion()
	s.render()
