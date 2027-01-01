extends RefCounted
## Private player controller. Search receives only a seat and a session stamp.
## No synchronous fallback. An obsolete answer cannot trigger a new command.
const LEVELS := ["easy","normal","hard"]
var difficulty: String
var _owner
var _revision := -1
var _reply := []
var _ticket := 0

func _init(level := "hard") -> void:
	difficulty = level

func cancel() -> void:
	_ticket += 1
	_reply = []
	_revision = -1
	if _owner != null: _owner.cancel_choice()
	_owner = null

func bind_match(rules) -> bool:
	if not rules.is_ready() or difficulty not in LEVELS: return false
	if not rules.client.configure(1,difficulty): return false
	cancel()
	_owner = rules.client
	return true

func think(rules, tree: SceneTree, formation_seat := -1) -> bool:
	if not rules.is_ready() or rules.client != _owner: return false
	if rules.state.phase == "formation":
		if formation_seat != 1: return false
	elif formation_seat != -1: return false
	var host = _owner
	var token := _ticket
	_reply = []
	_revision = host.revision
	if not host.begin_choice(1): return false
	while host.choice_running(): await tree.process_frame
	var answer: Array = host.finish_choice()
	if token != _ticket or not rules.is_ready() or _owner != host or host.revision != _revision: return false
	_reply = answer
	return not answer.is_empty()

func take(rules, kind := "") -> Array:
	var reply := _reply
	_reply = []
	if reply.is_empty() or not rules.is_ready() or rules.client != _owner: return []
	if _owner.revision != _revision or (kind != "" and reply[0] != kind): return []
	return reply

func formation(rules,seat: int) -> Array:
	if seat != 1: return []
	var action := take(rules,"formation")
	return [] if action.is_empty() else action[1]

func plan_order(rules) -> Dictionary:
	var action := take(rules,"plan")
	return {} if action.is_empty() else {"action":action[1],"at":action[2]}

func choose_starter(rules) -> int:
	var action := take(rules,"starter")
	return -1 if action.is_empty() else action[1]

func pick_draft(rules) -> int:
	var action := take(rules,"draft")
	return -1 if action.is_empty() else action[1]

func reveal_at(rules) -> int:
	var action := take(rules,"reveal")
	return -1 if action.is_empty() else action[1]

func resolve_action(rules) -> Array:
	var action := take(rules)
	if action.is_empty() or not rules._command(1,action): return []
	return action
