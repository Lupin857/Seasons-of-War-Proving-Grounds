extends RefCounted
# The Map vs. Rival opponent. Its strength is its thinking budget, like a chess
# engine's: how many rounds it looks ahead, how many futures it imagines per
# option and how many enemy lineups it guesses. The game and the headless
# simulator call the same functions with the same seeds, so a simulated rival
# plays exactly like the one on screen.

const Moves = preload("res://map_moves.gd")
const Search = preload("res://map_search.gd")

# Every rung plays the rest of the current round out, then judges the position.
# Stronger rungs imagine more futures per option (samples: different guesses
# at the other side's face-down orders and the shop shuffle) and test more of
# the other side's possible lineups (guesses).
# horizon: extra rounds played out after the current one (-1: to the end).
# Kept at 0 until the imagined player is good enough for looking further ahead
# to help (with today's imagined player, a longer horizon played worse).
const LEVELS := {
	"novice": {"name": "Novice", "horizon": 0, "samples": 1, "guesses": 1},
	"hasty": {"name": "Hasty", "horizon": 0, "samples": 3, "guesses": 1},
	"steady": {"name": "Steady", "horizon": 0, "samples": 6, "guesses": 2},
	"careful": {"name": "Careful", "horizon": 0, "samples": 12, "guesses": 3},
	"thorough": {"name": "Thorough", "horizon": 0, "samples": 24, "guesses": 4},
	"meticulous": {"name": "Meticulous", "horizon": 0, "samples": 48, "guesses": 6},
}
const ORDER := ["novice", "hasty", "steady", "careful", "thorough", "meticulous"]
const FRAME_MS := 8

var level_id := "novice"
var level: Dictionary
var base_seed := 0
var decisions := 0
var playouts := 0

func _init(id: = "novice", seed_value: = 0) -> void:
	level_id = id if LEVELS.has(id) else "novice"
	level = LEVELS[level_id]
	var custom := RegEx.create_from_string("^h(-?\\d+)s(\\d+)g(\\d+)$").search(id)
	if custom:
		level_id = id
		level = {"name": id, "horizon": int(custom.get_string(1)), "samples": int(custom.get_string(2)),
			"guesses": int(custom.get_string(3))}
	base_seed = seed_value if seed_value != 0 else randi()

func _search(rules, seat: int):
	var search := Search.new()
	search.begin(rules, seat, level, hash([base_seed, decisions]))
	decisions += 1
	return search

func _finish(search):
	playouts += search.playouts
	return search.best()

# The move for rules.active (any phase but formation and score).
func decide(rules) -> Dictionary:
	var search = _search(rules, rules.active)
	while not search.step(): pass
	return _finish(search)

# The lineup for one side of the pending battle (formation phase).
func choose_lineup(rules, seat: int) -> Array:
	var search = _search(rules, seat)
	while not search.step(): pass
	return _finish(search)

# The same searches, spread across frames so the screen stays responsive.
func decide_async(rules, node: Node) -> Dictionary:
	return await _run_async(_search(rules, rules.active), node)

func choose_lineup_async(rules, seat: int, node: Node) -> Array:
	return await _run_async(_search(rules, seat), node)

func _run_async(search, node: Node):
	while true:
		var start := Time.get_ticks_msec()
		while Time.get_ticks_msec() - start < FRAME_MS:
			if search.step(): return _finish(search)
		await node.get_tree().process_frame
	return null

# Plays one step of the match for this rival's seat (simulator use).
func act(rules) -> void:
	if not Moves.apply(rules, decide(rules)): rules.finish_order()
