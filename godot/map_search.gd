extends RefCounted
# One decision by the Map vs. Rival rival. Every legal option is judged by one
# number: the chance of winning the match afterward. For each sample the rival
# imagines what it can't see (the other side's face-down orders and lineup, the
# shuffled supplies), applies each option to the same imagined position, plays
# the future out with the quick imagined player and scores where it stops.
# Clear losers are dropped at checkpoints so close calls get the remaining work.
#
# The search runs one playout per step() call. The game spreads steps across
# frames and the simulator runs them back to back; the work done, and so the
# choice made, is the same either way. Budgets count playouts, never time.

const Moves = preload("res://map_moves.gd")
const Imagined = preload("res://map_ai.gd")
const Eval = preload("res://map_eval.gd")
const STEP_CAP := 4000

var rules
var seat := 0
var seed := 0
var horizon := 0
var samples := 1
var lineup := false
var options := []
var guesses := []
var totals := []
var counts := []
var alive := []
var sample := 0
var cursor := 0
var playouts := 0
var imagined := Imagined.new()
var _base = null

# level: an entry of map_rival.gd LEVELS.
func begin(current_rules, acting_seat: int, level: Dictionary, decision_seed: int) -> void:
	rules = current_rules
	seat = acting_seat
	seed = decision_seed
	horizon = int(level.horizon)
	samples = int(level.samples)
	lineup = rules.phase == "formation"
	if lineup:
		options = Moves.lineups(rules, seat)
		guesses = Moves.lineups(rules, 1 - seat).slice(0, int(level.guesses))
	else:
		options = Moves.legal(rules)
	totals.resize(options.size())
	totals.fill(0.0)
	counts.resize(options.size())
	counts.fill(0)
	alive = range(options.size())

func done() -> bool:
	return alive.size() <= 1 or sample >= samples

# Runs one playout. Returns true when the decision is finished.
func step() -> bool:
	if done(): return true
	if cursor == 0: _base = Moves.sample_hidden(rules, seat, _rng(sample))
	var option: int = alive[cursor]
	totals[option] += _playout(option)
	counts[option] += 1
	playouts += 1
	cursor += 1
	if cursor >= alive.size():
		cursor = 0
		sample += 1
		_prune()
	return done()

func best():
	if alive.is_empty(): return [] if lineup else {"kind": "finish"}
	var pick: int = alive[0]
	for option in alive:
		if _mean(option) > _mean(pick): pick = option
	return options[pick]

func _mean(option: int) -> float:
	return totals[option] / maxf(1.0, counts[option])

# At a quarter and half of the samples, keep the better half (at least two).
func _prune() -> void:
	if samples < 4 or alive.size() <= 2: return
	if sample != int(ceil(samples / 4.0)) and sample != int(ceil(samples / 2.0)): return
	var ranked := alive.duplicate()
	ranked.sort_custom(func(a, b): return _mean(a) > _mean(b) or (_mean(a) == _mean(b) and a < b))
	alive = ranked.slice(0, maxi(2, int(ceil(ranked.size() / 2.0))))
	alive.sort()

func _rng(index: int) -> RandomNumberGenerator:
	var generator := RandomNumberGenerator.new()
	generator.seed = hash([seed, index])
	return generator

func _playout(option: int) -> float:
	var future = _base.clone()
	var start_round: int = future.round_number
	if lineup:
		var lineups := [[], []]
		lineups[seat] = options[option]
		lineups[1 - seat] = guesses[sample % guesses.size()]
		var state: Dictionary = future.enter_battle(lineups, true)
		future.finish_battle(state.battle)
	elif not Moves.apply(future, options[option]):
		push_error("Map rival tried an illegal move: " + str(options[option]))
		return 0.0
	for count in STEP_CAP:
		if future.winner >= 0: break
		if horizon >= 0 and future.phase == "score" and future.round_number >= start_round + horizon: break
		imagined.step(future)
	return Eval.value(future, seat)
