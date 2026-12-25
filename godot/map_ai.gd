extends "res://map/ai_policy.gd"

const Search = preload("res://map/ai_search.gd")
var fast := false
var last_report := []
var _ready_action := []
var _ready_state
var _stamp := 0

func _version(s) -> int:
	return hash([s.round_number,s.active,s.phase,s.draft,s.players,s.board.stacks,s.order,
		s.scores,s.market.hand,s.market.row,s.market.fence_offers,s.deployment,s.produce_moves])

# Caller waits for this before dispatching a live decision. Headless callers
# can also use the synchronous entry points without any scene tree.
func think(rules, tree: SceneTree) -> void:
	var state = rules.state
	var before := _version(state)
	var search := Search.new()
	search.start(rules,fast)
	var start := Time.get_ticks_usec()
	while not search.tasks.is_empty():
		search.step()
		if Time.get_ticks_usec() - start >= 3000:
			await tree.process_frame
			if rules.state != state or before != _version(state): return
			start = Time.get_ticks_usec()
	last_report = search.report
	_ready_action = search.best()
	_ready_state = state
	_stamp = before

func _choose(rules) -> Array:
	var ready := _ready_action
	_ready_action = []
	var valid: bool = _ready_state == rules.state and _stamp == _version(rules.state)
	_ready_state = null
	if valid and not ready.is_empty(): return ready
	var search := Search.new()
	search.start(rules,fast)
	while not search.tasks.is_empty(): search.step()
	last_report = search.report
	return search.best()

func plan_order(rules) -> Dictionary:
	var action := _choose(rules)
	return {"action":action[1],"at":action[2]}

func pick_draft(rules) -> int:
	return _choose(rules)[1]

func reveal_at(rules) -> int:
	return _choose(rules)[1]

func resolve(rules) -> void:
	resolve_action(rules)

# The viewer uses only the committed slot, never search candidates.
func resolve_action(rules) -> Array:
	if rules.state.phase in ["draft","planning","resolve","move","produce_move","shop"]:
		var action := _choose(rules)
		if Search.apply(rules, action): return action
	return []
