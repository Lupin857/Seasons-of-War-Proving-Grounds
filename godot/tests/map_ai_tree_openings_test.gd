extends "res://tests/map_ai_convergence_test.gd"
## Diagnostic only. Both engines pick one action, then identical independent
## policy streams play out each line. Positions, not rollouts, are the units.
const Search = preload("res://map/ai_search.gd")
const World = preload("res://map/ai_world.gd")
const FRESH := [261713, 346607, 508229, 716789]
# Development fixtures. Keep both sets and derived streams out of validation.
const SECOND_DEALS := [1357103, 1796279, 2162009, 2644081]

func rollout(world, action: Array, key: int) -> int:
	var sim := Search.new()
	sim.game = Rules.new(10,1,false,World.fork(world))
	sim._match_search = true
	sim.bot.begin_rollout(key)
	sim.tasks.append([null,{"invalid":0}])
	check(Search.apply(sim.game,action),"legal held-out action")
	for i in Search.MATCH_LIMIT:
		sim.advance_round()
		if sim._invalid:
			check(false,"invalid continuation")
			return -1
		if sim.game.state.winner >= 0: return sim.game.state.winner
		if i+1 < Search.MATCH_LIMIT: check(sim.project_next_round(),"round transition")
	return -1

func compare(key: int, phase: String, reverse: int) -> void:
	var game := _position(key,phase)
	var seat := game.state.active
	var stamp := _stamp(game.state)
	var actions := [[],[]]
	var usec := [0,0]
	var depth := 0
	for index in [reverse,1-reverse]:
		var ai := AI.new("hard")
		ai.use_tree = index == 1
		var tick := Time.get_ticks_usec()
		actions[index] = ai._choose(game)
		usec[index] = Time.get_ticks_usec() - tick
		check(_stamp(game.state) == stamp,"unchanged paired opening")
		check(not actions[index].is_empty(),"search action")
		for row in ai.last_report:
			check(row.invalid == 0 and row.has("tree_depth") == ai.use_tree,"active path")
			depth = maxi(depth,row.get("tree_depth",0))
	if failures: return
	var won := [0,0]
	var unresolved := [0,0]
	var paired := {"both":0,"hard_only":0,"tree_only":0,"neither":0,"unfinished":0}
	for i in 16:
		var trial := key*100 + i + 90000000
		var world := World.sample(game.state,trial,seat)
		var results := []
		for j in 2:
			var winner := rollout(world,actions[j],trial+12345)
			results.append(winner)
			won[j] += int(winner == seat)
			unresolved[j] += int(winner == -1)
		if actions[0] == actions[1]: check(results[0] == results[1],"identical policy replay")
		if -1 in results: paired.unfinished += 1
		elif results[0] == seat and results[1] == seat: paired.both += 1
		elif results[0] == seat: paired.hard_only += 1
		elif results[1] == seat: paired.tree_only += 1
		else: paired.neither += 1
	print("TREE_OPEN ",JSON.stringify({"seed":key,"phase":phase,"actions":actions,"us":usec,
		"max_depth":depth,"wins":won,"unresolved":unresolved,"paired":paired}))

func _stamp(s) -> int:
	return hash([s.players,s.board.fields,s.board.stacks,s.board.next_id,s.market.unit_decks,
		s.market.stock,s.market.row,s.market.hand,s.draft,s.phase,s.active,s.rng.state,
		s.order,s.scores,s.first,s.round_number,s.sightings,s.seen_gear,s.unrevealed_orders])

# One engine per process. The launcher can separately measure whole-process CPU.
# Keep fixture construction, verification and hashing outside the choice timer.
func _cost(key: int, phase: String, tree: bool) -> void:
	var game := _position(key,phase)
	var s := game.state
	var before := _stamp(s)
	var seat := s.active
	var ai := AI.new("hard")
	ai.use_tree = tree
	var tick := Time.get_ticks_usec()
	var action := ai._choose(game)
	var elapsed := Time.get_ticks_usec()-tick
	check(_stamp(s) == before and s.phase == phase,"unchanged fixture")
	var ledger := ai.last_report
	check(ledger.size() > 1 and ledger.any(func(b): return b.action == action),"real decision")
	var stats := {"samples":0,"probe_trials":0,"tree_reserve":0,"unresolved":0,"work":0,
		"pass_probes":0,"pass_wins":0,"pass_unresolved":0,
		"gear_probes":0,"gear_worlds":0,"gear_combats":0,"gear_wins":0,"gear_unresolved":0,"gear_decisive":0}
	for b in ledger:
		check(b.invalid == 0 and b.has("tree_depth") == tree and b.samples > 0,"valid branch")
		check(b.wins + b.losses == b.terminal and b.terminal + b.unresolved == b.samples,"accounted outcomes")
		check(b.get("pass_wins",0) + b.get("pass_unresolved",0) <= b.get("pass_probes",0),"distinct pass probe outcomes")
		var probes: int = b.get("gear_probes",0)
		var combats: int = b.get("gear_combats",0)
		check(b.get("gear_worlds",0) <= probes*2 and combats <= probes*8,"bounded gear checks")
		check(b.get("gear_wins",0) + b.get("gear_unresolved",0) <= combats and b.get("gear_decisive",0) <= probes,"gear accounting")
		for k in stats: stats[k] += b.get(k,0)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes([action,ledger]))
	check(not action.is_empty() and Search.apply(game,action),"move applies")
	print("TREE_COST ",JSON.stringify({"seed":key,"stamp":before,"phase":phase,"seat":seat,
		"tree":tree,"action":action,"branches":ledger.size(),"stats":stats,"us":elapsed,
		"digest":digest.finish().hex_encode()}))

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var costs := "--cost-only" in args
	var deals := SECOND_DEALS if "--fresh" in args else FRESH
	for i in deals.size():
		for phase in ["draft","planning","shop"]:
			if costs: _cost(deals[i],phase,"--tree" in args)
			else: compare(deals[i],phase,i%2)
			if failures:
				quit(1)
				return
	print("PASS opening decision workload" if costs else "PASS paired opening decisions and independent continuations")
	quit(0)
