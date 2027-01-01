extends "res://map/ai_policy.gd"

const Search = preload("res://map/ai_search.gd")
const LEVELS := ["easy", "normal", "hard"]
var difficulty: String
var fast := false
# Offline contender. Keep the incumbent on both live and benchmark paths.
var use_tree := false:
	set(value):
		if value != use_tree:
			_ready_action = []
			_ready_state = null
		use_tree = value

func _new_search() -> Search:
	if use_tree and difficulty == "hard" and not fast:
		return preload("res://map/ai_tree.gd").new()
	return Search.new()

# Offline comparisons can increase the sample count separately for each seat.
var budget_multiplier := 1
var last_report := []
var _ready_action := []
var _ready_state
var _ready_formation_seat := -1
var _stamp := 0

func _init(level := "hard") -> void:
	difficulty = level if level in LEVELS else "hard"

func _version(s) -> int:
	return hash([s.round_number,s.active,s.phase,s.draft,s.players,s.board.stacks,s.order,
		s.scores,s.market.hand,s.market.row,s.market.fence_offers,s.deployment,s.produce_moves,s.battle])

# Caller waits for this before dispatching a live decision. Headless callers
# can also use the synchronous entry points without any scene tree.
func think(rules, tree: SceneTree, formation_seat := -1) -> void:
	var state = rules.state
	var before := _version(state)
	var search := _new_search()
	var start := Time.get_ticks_usec()
	search.start(rules,fast,difficulty,budget_multiplier,false,formation_seat)
	while not search.tasks.is_empty():
		search.step()
		if Time.get_ticks_usec() - start >= 3000:
			await tree.process_frame
			if rules.state != state or before != _version(state): return
			start = Time.get_ticks_usec()
	last_report = search.report
	_ready_action = search.best()
	_ready_state = state
	_ready_formation_seat = formation_seat
	_stamp = before

func _choose(rules, formation_seat := -1) -> Array:
	var ready := _ready_action
	_ready_action = []
	var valid: bool = _ready_state == rules.state and _ready_formation_seat == formation_seat and _stamp == _version(rules.state)
	_ready_state = null
	if valid and not ready.is_empty(): return ready
	var search := _new_search()
	search.start(rules,fast,difficulty,budget_multiplier,false,formation_seat)
	while not search.tasks.is_empty(): search.step()
	last_report = search.report
	return search.best()

func formation(rules, seat: int) -> Array:
	if difficulty != "hard" or rules.state.phase != "formation": return super.formation(rules,seat)
	var action := _choose(rules,seat)
	return super.formation(rules,seat) if action.is_empty() else action[1]

func plan_order(rules) -> Dictionary:
	var action := _choose(rules)
	if action.is_empty(): return super.plan_order(rules)
	return {"action":action[1],"at":action[2]}

func choose_starter(rules) -> int:
	if rules.first_chooser() < 0: return -1
	var action := _choose(rules)
	return rules.first_chooser() if action.is_empty() else action[1]

func pick_draft(rules) -> int:
	var action := _choose(rules)
	return 0 if action.is_empty() else action[1]

func reveal_at(rules) -> int:
	var action := _choose(rules)
	return super.reveal_at(rules) if action.is_empty() else action[1]

func resolve(rules) -> void:
	resolve_action(rules)

# The viewer uses only the committed slot, never search candidates.
func resolve_action(rules) -> Array:
	if rules.state.phase in ["draft","planning","resolve","move","produce_move","shop"]:
		var action := _choose(rules)
		if not action.is_empty() and Search.apply(rules, action): return action
	return []
