extends "res://tests/map_ai_tree_openings_test.gd"
## Development diagnostic. Compare the original one-command evaluation,
## a policy visit with its tail RNG reset, and a complete acting-AI visit.
## One independent position per deal. Never use these seeds for validation.
## --first or --seed=1357103 selects one deal. --require-baseline checks
## the archived iteration 6 first choices and paired results in fresh.log.
const VISITS := 16
const MAX_COMMANDS := 24
const MAX_SEARCHES := 48
const BASELINE := {
	1357103: [[["buy",7,-1],["sell",1]],[2,7,0,7,0]],
	1796279: [[["pass"],["sell",3]],[3,6,2,5,0]],
	2162009: [[["buy",6,-1],["buy",4,-1]],[5,4,3,4,0]],
	2644081: [[["buy",0,-1],["buy",5,-1]],[2,2,4,8,0]]
}

func _engine(tree: bool) -> Dictionary:
	var ai := AI.new("hard")
	ai.use_tree = tree
	return {"ai":ai,"tree":tree,"memo":{},"us":0,"calls":0,"hits":0,"samples":0,"unresolved":0,
		"checks":0,"lines":{},"root":[],"root_evidence":[]}

# A memo lives only within one policy, budget and deal. Include actual offers
# after every reveal. Never reuse a continuation by command slot alone.
func _observation(r: Rules, history: Array) -> PackedByteArray:
	var s := r.state
	var seat := s.active
	var rival: Dictionary = s.players[1-seat]
	var backs := []
	for zone in ["units","recover"]:
		for u in rival[zone]: backs.append([zone,u.id,u.at,u.name == "Drifter"])
	var orders := []
	for at in s.board.stacks.size():
		for token in s.board.stacks[at]:
			orders.append([at,token.seat,token.action if token.seat == seat else ""])
	var m := s.market
	return var_to_bytes([history,s.round_number,s.first,s.scores,s.phase,seat,s.order,s.players[seat],
		s.board.next_id,s.board.fields,orders,s.unrevealed_orders,s.sightings,s.seen_gear,backs,
		rival.water,rival.arm,rival.sh,rival.support,rival.gear.size(),s.draft,s.deployment,
		s.produce_moves,s.workshop_buys,s.pack_route,m.hand,m.row,m.fence_offers,m.pending_offers,
		m.draws,m.unit_buys,m.market_buys,m.fallback,m.workshop,m.fence_count,m.offer_source,
		m.stock.size(),m.unit_decks.map(func(deck): return deck.size())])

func _decide(engine: Dictionary, r: Rules, history: Array, verify := false) -> Array:
	var key := _observation(r,history)
	var memo: Dictionary = engine.memo
	if not verify and memo.has(key):
		engine.hits += 1
		return memo[key].action
	if engine.calls >= MAX_SEARCHES:
		check(false,"fresh search ceiling, no score for this fixture")
		return []
	var ai: AI = engine.ai
	var before := _stamp(r.state)
	var start := Time.get_ticks_usec()
	var action := ai._choose(r)
	engine.us += Time.get_ticks_usec()-start
	engine.calls += 1
	check(before == _stamp(r.state) and not action.is_empty(),"legal nonmutating choice")
	var selected := {}
	for b in ai.last_report:
		check(b.invalid == 0 and b.has("tree_steps") == engine.tree,"policy provenance")
		check(b.samples == b.terminal + b.unresolved and b.terminal == b.wins + b.losses,"trial ledger")
		if b.action == action: selected = b
		if not verify:
			engine.samples += b.samples
			engine.unresolved += b.unresolved
	check(not selected.is_empty() and action in Search.choices(r,engine.tree),"chosen legal branch")
	if failures: return []
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes([action,ai.last_report]))
	var entry := {"action":action,"ledger":digest.finish().hex_encode()}
	if verify:
		check(memo.get(key) == entry,"hidden twin must choose the same action with the same ledger")
		engine.checks += 1
	else:
		memo[key] = entry
		if history.is_empty():
			engine.root = action
			engine.root_evidence = [selected.wins,selected.samples,ai.last_report.size(),entry.ledger]
	return action

func _label(r: Rules, action: Array, last_id: int) -> Array:
	match action[0]:
		"buy":
			var title: String = r.shop_offers()[action[1]]
			return ["buy",title,r.shop_price(title),action[2]]
		"sell":
			for unit in r.recovering(r.state.active):
				if unit.id == action[1]: return ["sell",unit.name,unit.id > last_id]
			check(false,"missing sale source")
	return action.duplicate()

# All arms apply the closing command through the same inherited rollout.
# Reset the policy RNG there so a different number of in-Shop random draws
# cannot by itself alter the continuation after the visit.
func _visit(engine: Dictionary, world, key: int, policy_only: bool) -> int:
	var r := Rules.new(10,1,false,World.fork(world))
	var s := r.state
	var actor := s.active
	var starting_id := s.board.next_id
	var history := []
	var labels := []
	var bot := Policy.new()
	bot.begin_rollout(key)
	for step in MAX_COMMANDS:
		if s.phase != "shop" or s.active != actor:
			check(false,"unexpected shop exit")
			return -1
		var before := World.fork(s)
		if policy_only and step > 0:
			bot.resolve(r)
			if s.phase == "shop" and s.active == actor: continue
			# In an ordinary Shop only Finish can exit the visit.
			var closing := Rules.new(10,1,false,World.fork(before))
			check(Search.apply(closing,["pass"]) and _stamp(closing.state) == _stamp(s),"policy finish parity")
			if failures: return -1
			return rollout(before,["pass"],key)
		var action: Array = engine.root if policy_only else _decide(engine,r,history)
		if failures: return -1
		check(action in Search.choices(r,engine.tree),"memoized action still legal")
		if failures: return -1
		var label := _label(r,action,starting_id)
		var water: int = s.players[actor].water
		check(Search.apply(r,action),"apply shop command")
		if failures: return -1
		if action[0] in ["sell","sell_support"]: label.append(int(s.players[actor].water)-water)
		labels.append(label)
		history.append(action)
		if s.phase == "shop" and s.active == actor: continue
		check(s.phase == "resolve" and action == ["pass"],"closed ordinary first visit")
		if failures: return -1
		if not policy_only:
			var line := {"commands":labels,"water":s.players[actor].water,
				"roster":s.players[actor].units.map(func(u): return u.name)}
			var signature := JSON.stringify(line)
			if not engine.lines.has(signature):
				line.count = 0
				engine.lines[signature] = line
			engine.lines[signature].count += 1
		return rollout(before,action,key)
	check(false,"shop command ceiling, no score for this fixture")
	return -1

func _tally(stats: Dictionary, outcomes: Array, seat: int) -> void:
	for i in 2:
		stats.wins[i] += int(outcomes[i] == seat)
		stats.unresolved[i] += int(outcomes[i] < 0)
	var slot := 4 if -1 in outcomes else (0 if outcomes[0] == seat else 2) + int(outcomes[1] != seat)
	stats.paired[slot] += 1

func _shop_exam(deal: int, require_baseline: bool) -> void:
	var game := _position(deal,"shop")
	var seat := game.state.active
	check(seat == 0 and game.state.phase == "shop" and game.state.market.ready(),"ordinary opening")
	var engines := [_engine(false),_engine(true)]
	var actions := []
	var stats := {}
	for arm in ["first","reset","visit"]:
		stats[arm] = {"wins":[0,0],"unresolved":[0,0],"paired":[0,0,0,0,0]}
	for engine in engines:
		actions.append(_decide(engine,game,[]))
		if failures: return
	for i in VISITS:
		var trial := deal*100+i+90000000
		var key := trial+12345
		var world := World.sample(game.state,trial,seat)
		var stamp := _stamp(world)
		if i == 0:
			check(stamp != _stamp(game.state),"changed hidden world")
			for engine in engines: _decide(engine,Rules.new(10,1,false,World.fork(world)),[],true)
			if failures: return
		var values := {"first":[],"reset":[],"visit":[]}
		for engine in engines:
			var first := rollout(world,engine.root,key)
			if failures: return
			var reset := _visit(engine,world,key,true)
			if failures: return
			var full := _visit(engine,world,key,false)
			if failures: return
			if engine.root == ["pass"]: check(first == reset and reset == full,"identical pass continuation")
			check(stamp == _stamp(world),"unmutated paired world")
			values.first.append(first)
			values.reset.append(reset)
			values.visit.append(full)
		for arm in values:
			if actions[0] == actions[1] and arm != "visit": check(values[arm][0] == values[arm][1],"common policy parity")
			_tally(stats[arm],values[arm],seat)
	var parity: bool = [actions,stats.first.paired] == BASELINE[deal]
	if require_baseline: check(parity,"first-command baseline drift")
	var reports := []
	for engine in engines:
		var lines: Array = engine.lines.values()
		check(lines.reduce(func(n,line): return n + line.count,0) == VISITS,"every full visit accounted")
		reports.append({"tree":engine.tree,"budget":engine.ai.budget_multiplier,"root":engine.root,
			"root_wins_samples_options_digest":engine.root_evidence,"lines":lines,
			"cache_hits":engine.hits,"searches":engine.calls,"hidden_checks":engine.checks,
			"search_us_including_checks":engine.us,"samples":engine.samples,"unresolved":engine.unresolved})
	print("SHOP_VISIT ",JSON.stringify({"seed":deal,"seat":seat,"worlds":VISITS,"baseline_parity":parity,
		"offers":game.shop_offers(),"water":game.state.players[seat].water,
		"pair_order":["both","hard_only","tree_only","neither","unfinished"],"results":stats,"policies":reports}))

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var deals := SECOND_DEALS.duplicate()
	for arg in args:
		if arg == "--first": deals = [SECOND_DEALS[0]]
		elif arg.begins_with("--seed=") and arg.trim_prefix("--seed=").is_valid_int():
			deals = [int(arg.trim_prefix("--seed="))]
		elif arg != "--require-baseline": check(false,"unknown option " + arg)
	for deal in deals:
		check(deal in SECOND_DEALS,"development opening seeds only")
		if failures: break
		_shop_exam(deal,"--require-baseline" in args)
		if failures: break
	if not failures: print("PASS opening Shop visits and common policy continuations")
	quit(int(failures > 0))
