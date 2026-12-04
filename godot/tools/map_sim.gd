extends SceneTree
# Headless Map vs. Rival simulator. Plays rival against rival with the exact
# code the game uses and writes one JSON line per match.
#
#   godot --headless --script tools/map_sim.gd -- --a novice --b heuristic --games 100 --seed 1 --out res.jsonl
#   options: --goal 10  --features rows.jsonl (win-chance training rows)
# Seats alternate every match. "heuristic" is the original fixed-score player,
# "imagined" the smart imagined player alone; h<horizon>s<samples>g<guesses>
# (e.g. h1s12g3) is a custom search budget for experiments.

const Rules = preload("res://map_rules.gd")
const Moves = preload("res://map_moves.gd")
const Rival = preload("res://map_rival.gd")
const Imagined = preload("res://map_ai.gd")
const Eval = preload("res://map_eval.gd")
const ROUND_CAP := 40

class HeuristicAgent:
	var player
	func _init(smart: bool) -> void: player = preload("res://map_ai.gd").new(smart)
	var level_id := "heuristic"
	var playouts := 0
	func act(rules) -> void: player.resolve(rules)
	func choose_lineup(rules, seat: int) -> Array: return player.formation(rules, seat)

static func make_agent(id: String, seed_value: int):
	if id == "heuristic": return HeuristicAgent.new(false)
	if id == "imagined": return HeuristicAgent.new(true)
	return Rival.new(id, seed_value)

# Plays one match. Returns its record; adds win-chance rows when asked.
static func play(goal: int, rules_seed: int, ids: Array, agent_seed: int, rows = null) -> Dictionary:
	var rules = Rules.new(goal, rules_seed)
	var agents := [make_agent(ids[0], agent_seed * 2 + 1), make_agent(ids[1], agent_seed * 2 + 2)]
	var start := Time.get_ticks_msec()
	var states := []
	while rules.winner < 0 and rules.round_number <= ROUND_CAP:
		match rules.phase:
			"formation":
				var lineups := [agents[0].choose_lineup(rules, 0), agents[1].choose_lineup(rules, 1)]
				var state: Dictionary = rules.enter_battle(lineups, true)
				rules.finish_battle(state.battle)
			"score":
				if rows != null: states.append(Eval.features(rules, 0))
				rules.next_round(Moves.round_keep(rules, 0))
			_:
				agents[rules.active].act(rules)
	if rows != null and rules.winner >= 0:
		for f in states:
			rows.append({"f": f, "won": rules.winner == 0})
			rows.append({"f": f.map(func(x): return -x), "won": rules.winner == 1})
	return {"seed": rules_seed, "seats": ids, "winner": rules.winner, "rounds": rules.round_number,
		"scores": rules.scores, "ms": Time.get_ticks_msec() - start,
		"playouts": [agents[0].playouts, agents[1].playouts]}

func _init() -> void:
	var args := {"a": "novice", "b": "heuristic", "games": "10", "seed": "1", "goal": "10", "out": "", "features": ""}
	var raw := OS.get_cmdline_user_args()
	for index in range(0, raw.size() - 1, 2): args[raw[index].trim_prefix("--")] = raw[index + 1]
	var out: FileAccess = FileAccess.open(args.out, FileAccess.WRITE) if args.out != "" else null
	var rows = [] if args.features != "" else null
	var wins := {args.a: 0, args.b: 0, "draw": 0}
	for game in int(args.games):
		var ids := [args.a, args.b] if game % 2 == 0 else [args.b, args.a]
		var record := play(int(args.goal), int(args.seed) * 100003 + game, ids, int(args.seed) * 7919 + game, rows)
		if record.winner < 0: wins.draw += 1
		elif ids[0] == ids[1]: wins[ids[record.winner]] += 1
		else: wins[ids[record.winner]] += 1
		if out: out.store_line(JSON.stringify(record))
	if rows != null:
		var file := FileAccess.open(args.features, FileAccess.WRITE)
		for row in rows: file.store_line(JSON.stringify(row))
	print(JSON.stringify({"games": int(args.games), "wins": wins}))
	quit()
