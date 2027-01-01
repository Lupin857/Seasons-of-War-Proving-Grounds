extends "res://tests/map_ai_market_denial_test.gd"
## Compare fixed projections from the two sides of a Shop reveal.
## --strict is an opt-in quality gate, not a gameplay or legality test.
const TreeSearch = preload("res://map/ai_tree.gd")

func _probe(seat: int, bad: bool, purchase: int, revealed: bool, strict: bool) -> void:
	var source := _position(seat,bad)
	_close(source,YARD if purchase > 0 else "",purchase == 2)
	if revealed: _reply(source,seat)
	var rival_wins := 0
	var unknown := 0
	var rival_expected := bad == (purchase > 0)
	var tree := TreeSearch.new()
	tree._enabled = true
	tree._base = source.state
	tree.viewer = seat
	tree.root_round = source.state.round_number
	var stats := {"invalid":0}
	var n := 16
	for i in n:
		var world := World.sample(source.state,977+197*i,seat)
		tree.game = Rules.new(10,1,false,world)
		tree.bot.begin_rollout(8087+197*i)
		tree.tasks = [[null,stats,1,false,i]]
		tree.advance_round()
		check(not tree._invalid and tree.game.state.phase == "score","legal reply")
		rival_wins += int(tree.game.state.winner == 1-seat)
		unknown += int(tree.game.state.winner < 0)
	print("REPLIES ",JSON.stringify([seat,bad,purchase,revealed,rival_expected,rival_wins,unknown,stats]))
	check(unknown == 0 and stats.invalid == 0,"resolved samples")
	if strict:
		check(rival_wins == (n if rival_expected else 0),"fight outcome")

func _initialize() -> void:
	for seat in 2:
		for bad in [false,true]:
			_controls(seat,bad)
			if failures:
				quit(1)
				return
	var strict := "--strict" in OS.get_cmdline_user_args()
	for seat in 2:
		for bad in [false,true]:
			for purchase in 3:
				for exposed in [false,true]:
					_probe(seat,bad,purchase,exposed,strict)
	if not failures: print("PASS reply diagnostics")
	quit(int(failures > 0))
