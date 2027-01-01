extends "res://tests/map_ai_shop_visit_test.gd"
## --yard compares a second deal with public support resale. Otherwise,
## one development deal, four fixed command sequences, one free Tree visit.
## --budget=1, --budget=2 or --budget=4. The policy after closing is the
## common rollout, not either player's full search. No validation seeds.
const DEAL := 1796279
const TWIN := "Twin Drifters"
const ORACLE := "Dowser Oracle"
const RECRUIT := "Spineless Recruit"
const KATANA := "Katana"
const LINES := ["observed","omit_recruit","omit_oracle","short"]
const STEPS := [
	["sell_twin","oracle","sell_oracle","katana","recruit","sell_recruit"],
	["sell_twin","oracle","sell_oracle","katana"],
	["sell_twin","katana","recruit","sell_recruit"],
	["sell_twin","katana"]
]
var multiplier := 1
var starting_id := 0
var origin_stamps := {}
var ledger_count := 0
var follow_checked := false

# Compare the resulting rules state, never use this data as AI input.
# Exclude only the actor's bank and the fresh ID counter (checked separately),
# the cosmetic note, and immutable catalog data shared across these forks.
func _substance(s) -> PackedByteArray:
	var players: Array = s.players.duplicate(true)
	players[0].erase("water")
	var m = s.market
	return var_to_bytes([players,s.board.fields,s.board.stacks,s.phase,s.first,s.active,s.round_number,
		s.scores,s.winner,s.target,s.round_points,s.order,s.unrevealed_orders,s.draft,s.battle,
		s.produce_moves,s.pack_route,s.workshop_buys,s.deployment,s.effect_log,s.sightings,s.seen_gear,
		s.rng.seed,s.rng.state,m.stock,m.row,m.unit_decks,m.gear_names,m.hand,m.draws,m.unit_buys,
		m.market_buys,m.fallback,m.workshop,m.fence_count,m.offer_source,m.pending_offers,m.fence_offers])

func _script(r: Rules, steps: Array) -> Array:
	var s := r.state
	var minted := {}
	var commands := []
	for step in steps:
		var action := []
		if step == "sell_twin":
			for u in r.recovering(0):
				if u.name == TWIN and u.id <= starting_id: action = ["sell",u.id]
		elif step.begins_with("sell_"):
			var title := ORACLE if step == "sell_oracle" else RECRUIT
			action = ["sell",minted.get(title,-1)]
		else:
			var card := ORACLE if step == "oracle" else (KATANA if step == "katana" else RECRUIT)
			action = ["buy",r.shop_offers().find(card),-1]
		var menu := Search.choices(r,true)
		check(s.active == 0 and s.phase == "shop" and ["pass"] in menu and action in menu,"voluntary " + step)
		if failures: return []
		var before: int = s.board.next_id
		check(Search.apply(r,action),"legal " + step)
		if failures: return []
		if step in ["oracle","recruit"]:
			check(s.board.next_id == before+1,"one fresh unit")
			minted[ORACLE if step == "oracle" else RECRUIT] = s.board.next_id
		check(s.effect_log.is_empty() and s.deployment.is_empty() and s.market.pending_offers.is_empty() and s.market.fence_offers.is_empty(),"no bonus from " + step)
		commands.append(action)
	return commands

func _controls(world, key: int, log_example: bool) -> Array:
	var reference := PackedByteArray()
	var scores := []
	var states := []
	var closing_worlds := []
	for index in STEPS.size():
		var r := Rules.new(10,1,false,World.fork(world))
		var s := r.state
		_script(r,STEPS[index])
		if failures: return []
		var quota: int = s.market.unit_buys
		closing_worlds.append(World.fork(s))
		check(Search.apply(r,["pass"]) and s.phase == "resolve","control closed")
		var packed := _substance(s)
		if index == 0: reference = packed
		check(packed == reference,"same post-close state, including exact deck order and knowledge " + LINES[index])
		var player: Dictionary = s.players[0]
		var minted: int = s.board.next_id - starting_id
		check(minted == [2,1,1,0][index] and quota == 2-minted,"spent quotas and ID counter")
		check(player.water == [1,1,2,2][index],"bank " + LINES[index])
		check(player.units.size() == 1 and player.units[0].name == RECRUIT and player.units[0].id <= starting_id,"original Recruit kept")
		check(player.gear == [KATANA] and s.seen_gear[0] == [KATANA],"same public Katana")
		states.append({"line":LINES[index],"water":player.water,"new_ids":minted,
			"remaining_unit_buys_before_close":quota,"commands":STEPS[index].size()+1})
	if failures: return []
	if log_example: print("RESALE_CONTROL ",JSON.stringify(states))
	for before in closing_worlds:
		scores.append(rollout(before,["pass"],key))
		if failures: return []
	return scores

# Record the actual alternatives for every newly observed choice. The parent
# isolates the memo by observation and policy and verifies hidden twins.
func _decide(engine: Dictionary, r: Rules, history: Array, verify := false) -> Array:
	var key := _observation(r,history)
	var cached: bool = engine.memo.has(key)
	if cached and not verify and history.size() == 1 and not follow_checked and origin_stamps[key] != _stamp(r.state):
		super._decide(engine,r,history,true)
		follow_checked = true
		if failures: return []
	var selected := super._decide(engine,r,history,verify)
	if failures or cached or verify: return selected
	origin_stamps[key] = _stamp(r.state)
	var choices := []
	for b in engine.ai.last_report:
		choices.append([_label(r,b.action,starting_id),b.wins,b.samples,b.unresolved,b.tree_depth,b.tree_reserve])
	ledger_count += 1
	print("RESALE_BRANCH ",JSON.stringify({"decision":ledger_count,"stage":engine.stage,
		"prefix":history,"water":r.state.players[0].water,"chosen":_label(r,selected,starting_id),
		"branches_action_wins_samples_unresolved_depth_reserve":choices}))
	return selected

# Even if doubling the budget changes the very first command, retest the
# actual decision to sell the Oracle in a separately labelled fixed prefix.
func _anchor(engine: Dictionary, world) -> void:
	var r := Rules.new(10,1,false,World.fork(world))
	var prefix := _script(r,["sell_twin","oracle"])
	if failures: return
	engine.stage = "fixed_after_oracle"
	var key := _observation(r,prefix)
	var reused: bool = engine.memo.has(key)
	var action := _decide(engine,r,prefix)
	if failures: return
	print("RESALE_ANCHOR ",JSON.stringify({"budget":multiplier,"reused_free_visit":reused,
		"chosen":_label(r,action,starting_id),"digest":engine.memo[key].ledger}))

func _exam() -> void:
	var game := _position(DEAL,"shop")
	var s := game.state
	starting_id = s.board.next_id
	check(s.active == 0 and s.phase == "shop" and s.market.ready() and s.market.unit_buys == 2,"ordinary ready Shop")
	check(s.players[0].water == 2 and s.players[0].support.is_empty(),"no support trigger")
	if failures: return
	var engine := _engine(true)
	engine.ai.budget_multiplier = multiplier
	engine.stage = "free_visit"
	var matched := {}
	for label in ["observed","omit_recruit","omit_oracle","free_visit"]:
		matched[label] = {"wins":[0,0],"unresolved":[0,0],"paired":[0,0,0,0,0]}
	var anchor_world
	for i in VISITS:
		var trial := DEAL*100+i+90000000
		var key := trial+12345
		var world := World.sample(s,trial,0)
		var before := _stamp(world)
		var controls := _controls(world,key,i == 0)
		if failures: return
		if i == 0:
			anchor_world = world
			_decide(engine,game,[])
			check(before != _stamp(s),"changed hidden twin")
			_decide(engine,Rules.new(10,1,false,World.fork(world)),[],true)
			if failures: return
		var free := _visit(engine,world,key,false)
		if failures: return
		check(_stamp(world) == before,"continuations leave source unchanged")
		for idx in 3: _tally(matched[LINES[idx]],[controls[idx],controls[3]],0)
		_tally(matched.free_visit,[free,controls[3]],0)
	check(engine.lines.values().reduce(func(n,line): return n+line.count,0) == VISITS,"all paired visits completed")
	var free_calls: int = engine.calls
	var free_us: int = engine.us
	_anchor(engine,anchor_world)
	if failures: return
	print("RESALE ",JSON.stringify({"seed":DEAL,"budget":multiplier,"worlds":VISITS,
		"pairs_vs_short":["both","line_only","short_only","neither","unfinished"],"matched":matched,
		"free_paths":engine.lines.values(),"free_searches_including_checks":free_calls,
		"free_us_including_checks":free_us,"root_and_followup_checks":engine.checks,"branch_ledgers":ledger_count}))

# A different deal. Selling the support changes both Water and future stock.
# The resale can deny a purchase, so treat this as a probe, never a ban.
func _yard() -> void:
	const KEY := 1357103
	const TITLE := "Training Yard"
	var opening := _position(KEY,"shop")
	var paired := {}
	for comparison in ["resale_vs_pass","resale_vs_keep","keep_vs_pass"]:
		paired[comparison] = {"wins":[0,0],"unresolved":[0,0],"paired":[0,0,0,0,0]}
	var observations := [[],[],[]]
	for i in VISITS:
		var trial := KEY*100+i+90000000
		var world := World.sample(opening.state,trial,0)
		var before := _stamp(world)
		var slot := world.market.row.find(TITLE)
		check(world.active == 0 and slot == 0 and world.market.hand.size() == 4 and not world.market.stock.is_empty() and world.players[0].water == 2 and world.players[0].support.is_empty(),"visible Yard fixture")
		if failures: return
		var results := []
		var normalized := PackedByteArray()
		for option in 3:
			var r := Rules.new(10,1,false,World.fork(world))
			var s := r.state
			var actions := []
			if option != 0: actions.append(["buy",s.market.hand.size()+slot,-1])
			if option == 2: actions.append(["sell_support",0,TITLE])
			for action in actions:
				check(action in Search.choices(r,true) and Search.apply(r,action),"legal Yard transaction")
				if failures: return
			var prior := World.fork(s)
			check(["pass"] in Search.choices(r,true) and Search.apply(r,["pass"]) and s.phase == "resolve","close Yard control")
			var row: Array = world.market.row.duplicate()
			var stock: Array = world.market.stock.duplicate()
			if option != 0:
				row.remove_at(slot)
				if option == 2: stock.append(TITLE)
				row.append(stock.pop_front())
			check(s.market.row == row and s.market.stock == stock,"ordered public refill and bottomed support")
			check(s.players[0].support == ([TITLE] if option == 1 else []),"held support")
			check(s.players[0].water == [2,0,1][option],"Water after trade")
			if failures: return
			# Compare everything else after checking the intended differences.
			check(s.effect_log.is_empty() and s.round_points.is_empty() and s.winner == -1 and s.battle.is_empty(),
				"no other effects, points, winner or combat")
			var copy := World.fork(s)
			copy.market.row = world.market.row.duplicate()
			copy.market.stock = world.market.stock.duplicate()
			copy.players[0].support = []
			if option == 0: normalized = _substance(copy)
			check(_substance(copy) == normalized and s.board.next_id == world.board.next_id,"other state unchanged")
			var result := rollout(prior,["pass"],trial+12345)
			check(result in [0,1],"resolved Yard tail")
			results.append(result)
			observations[option].append(result)
		check(_stamp(world) == before,"untouched Yard world")
		if failures: return
		_tally(paired.resale_vs_pass,[results[2],results[0]],0)
		_tally(paired.resale_vs_keep,[results[2],results[1]],0)
		_tally(paired.keep_vs_pass,[results[1],results[0]],0)
	print("YARD ",JSON.stringify({"seed":KEY,"pass_keep_resell":observations,"pair_order":["both","left_only","right_only","neither","unfinished"],"comparisons":paired}))

func _initialize() -> void:
	if OS.get_cmdline_user_args() == PackedStringArray(["--yard"]):
		_yard()
		if not failures: print("PASS public Yard purchase, resale and pass controls")
		quit(int(failures > 0))
		return
	for arg in OS.get_cmdline_user_args():
		if arg not in ["--budget=1","--budget=2","--budget=4"]:
			printerr("Expected --budget=1, --budget=2 or --budget=4")
			quit(2)
			return
		multiplier = int(arg.trim_prefix("--budget="))
	_exam()
	if not failures: print("PASS paired resale controls and complete Shop decisions")
	quit(int(failures > 0))
