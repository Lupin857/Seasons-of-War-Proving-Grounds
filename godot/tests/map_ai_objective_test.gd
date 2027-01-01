extends SceneTree
## Bounded positions only. No unrestricted game runs.
const Rules = preload("res://map_rules.gd")
const Search = preload("res://map/ai_search.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _search(game: Rules) -> Search:
	var search := Search.new()
	var start := Time.get_ticks_usec()
	search.start(game,false,"hard",1)
	var steps := 0
	var trials := 0
	var hits := 0
	var paired := -1
	while not search.tasks.is_empty() and steps < 4000:
		search.step()
		steps += 1
	check(search.tasks.is_empty(),"bounded continuation")
	for branch in search.report:
		trials += int(branch.probe_trials)
		hits += int(branch.probe_hits)
		check(branch.invalid == 0 and branch.screen_samples == 3,"all branches legal, matched screening")
		if branch.finalist:
			if paired < 0: paired = branch.deep
			check(branch.deep == paired,"leaders compared on equal worlds")
		check(branch.samples >= 3 and branch.wins + branch.losses + branch.unresolved == branch.samples,"all options accounted for")
		check(branch.wins == branch.screen_wins + branch.deep_wins and branch.terminal == branch.screen_terminal + branch.deep_terminal,"complete phase ledger")
		var rate: float = float(branch.deep_wins)/branch.deep if branch.deep else float(branch.wins)/branch.samples
		check(is_equal_approx(branch.estimate,rate),"only same-stage match wins")
		if branch.deep == 0: continue
		check(branch.deep == 2 + branch.refinement and branch.refinement in [0,1] and branch.samples == branch.screen_samples + branch.deep,"bounded leader budget")
		check(branch.probe_nodes + branch.probe_hits == branch.replies + branch.adaptations + branch.follow_ons,"every response corresponds to a decision node")
		check(branch.probe_trials <= 3 * Search.PROBE_WIDTH * Search.PROBE_WORLDS * branch.deep,"bounded response work")
	print(game.state.phase, " objective search us ",Time.get_ticks_usec()-start," slices ",steps," probe trials ",trials," hits ",hits)
	return search

# Two actions whose face-down identities differ are one information set
# to the responder. Changing the visible site or actor inventory splits it.
func _reuse() -> void:
	var position := Rules.new(10,51,false)
	var search := Search.new()
	search.start(position,false,"hard")
	var item: Dictionary = search.tasks.back()[1]
	var original := []
	for i in 4:
		var fork := Search.World.sample(position.state, 311, 0)
		search.game.state = fork
		if i == 3: fork.players[1].water += 1
		check(search.game.place_order(0,"Produce" if i == 1 else "Mobilize",1 if i == 2 else 0),"counterfactual order")
		search._answered = false
		check(search._start_probe(),"sample reply node")
		if i == 1:
			check(search._probe == null and item.probe_hits == 1,"masked order reuses exact response")
		else:
			check(search._probe != null,"changed observation must have a separate node")
		while search._probe != null and not search._invalid:
			search._probe_slice(item)
		var response := []
		for stack in fork.board.stacks:
			for order in stack:
				if order.seat == 1: response.append(order)
		if i == 0: original = response
		if i == 1: check(response == original and response.size() == 1,"same reply committed")
	check(item.probe_nodes == 3 and item.probe_hits == 1 and not search._invalid,"three independent observations")
	search.start(position,false,"hard")
	check(search._answers.is_empty(),"new decision has no old state")

func _initialize() -> void:
	_reuse()
	var game := Rules.new(10,51,false)
	var s := game.state
	var stamp := hash([s.players,s.board.stacks,s.market.stock,s.rng.state])
	var search := _search(game)
	var refined := search.report.filter(func(b): return b.deep > 0)
	check(refined.size() == 4,"four finalists in opening planning")
	check(refined.all(func(b): return b.replies == b.deep and b.adaptations == b.deep),"planning answer and counterplay searched in every deep world")
	check(stamp == hash([s.players,s.board.stacks,s.market.stock,s.rng.state]),"no live mutation")
	# Even a very high screening estimate cannot outvote a better deep result.
	var leaders := refined.filter(func(b): return b.finalist)
	for b in leaders:
		b.estimate = 0.0
		b.screen = 0.99
		b.quick_wins = 0
	leaders.back().estimate = 0.5
	leaders.back().screen = 0.01
	check(search.best() == leaders.back().action,"match objective outranks immediate value")
	s.phase = "shop"
	s.order = {"action":"Shop","at":Rules.BASES[0],"seat":0}
	s.market.open(false,0)
	s.players[0].water = 6
	check(game.draw_units(0,1),"legal draw prefix")
	search = _search(game)
	check(search.report.size() == 3 and search.report.all(func(b): return b.follow_ons == b.deep and b.deep > 0),"second draw leads to searched purchases")
	check(s.market.draws == 1,"follow-up search leaves the live hand unchanged")
	s.players[0].support.append("Moisture Harvester")
	var sale := ["sell_support",0,"Moisture Harvester"]
	check(sale in Search.choices(game),"sale before last draw")
	# With a sale and a draw as alternatives, the funded purchase is
	# searched once the remaining units have been drawn.
	s.players[0].water = 0
	s.scores = [9,9]
	s.players[0].units[0].at = 1
	search = _search(game)
	var sales := search.report.filter(func(b): return b.action == sale)
	check(sales.size() == 1 and sales.front().follow_ons == sales.front().deep and sales.front().deep > 0,"sale funding a purchase receives a response search")
	s.market.draws = s.market.DRAW_COUNT
	s.market.unit_buys = 0
	s.market.market_buys = 0
	check(sale in Search.choices(game),"sale after final buy")
	if failures == 0: print("PASS: paired match objective, actor replies, adaptations and correlated purchases")
	quit(int(failures > 0))
