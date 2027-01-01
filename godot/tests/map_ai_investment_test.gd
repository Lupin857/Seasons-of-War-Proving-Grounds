extends SceneTree
## Diagnostic, not match evidence. The offers are identical. Control of
## Namak River and public reserves differ. The rival always attacks when
## able, even though it could pass. These controls do not prove uniqueness.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Policy = preload("res://map/ai_policy.gd")
const World = preload("res://map/ai_world.gd")
const Memory = preload("res://map/battle_memory.gd")
const Search = preload("res://map/ai_search.gd")
const WARRIOR := "Namaki Warrior"
const FARM := "Wind Farm"
const SWORD := "Zweihander"
const AXE := "Battle Axe"
const HARVESTER := "Moisture Harvester"
const MASTER := "Master Swordsman"
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok: return
	printerr("FAIL investment ",label)
	failures += 1

func _take(pool: Array, title: String) -> void:
	check(title in pool,"physical copy of " + title)
	pool.erase(title)

func _position(seat: int, rush: bool) -> Rules:
	var r := Rules.new(10,4241,false)
	var s := r.state
	var other := 1-seat
	s.first = seat
	s.active = seat
	s.round_number = 9
	s.scores = [9,9]
	s.board.fields.reverse()
	check(s.board.fields[0].name == "Namak River" and s.board.fields[1].name == "The Ribs","terrain")
	var home: int = Rules.BASES[other]
	var m := s.market
	var pool: Array = m.row + m.stock
	var p: Dictionary = s.players[seat]
	var rival: Dictionary = s.players[other]
	p.units.clear()
	rival.units.clear()
	r.add_unit(seat,"Drifter",1)
	r.add_unit(other,"Drifter",2)
	if rush:
		# Two previously exposed survivors, each alone in its visible pile.
		# Record faces through the battle-memory owner, not by hidden ID.
		s.battle = {"armies":[[],[]]}
		for owner in [seat,other]:
			_take(m.unit_decks[2],WARRIOR)
			var unit := r.add_unit(owner,WARRIOR,0 if owner == seat else home)
			if owner == other:
				_take(pool,"Heirloom Blade")
				unit.gear = "Heirloom Blade"
			s.battle.armies[owner].append(unit)
			Memory.reveal(s,owner,[unit.at])
		s.battle.clear()
	else:
		r.add_unit(other,"Drifter",0)
		rival.arm = 2
		rival.sh = 2

	# Artificial depletion isolates the economic decision. All withdrawn
	# copies are counted in the shopper's own discard. No catalog changes.
	m.row = [FARM,SWORD,AXE,"Altar of Sublimation"]
	for title in m.row: _take(pool,title)
	m.stock.clear()
	p.discard.append_array(pool)
	var supply := [MASTER,"Brawler","Namaki Warleader","Namaki Warleader",MASTER,"Brawler"]
	for title in supply: _take(m.unit_decks[2],title)
	for deck in m.unit_decks:
		p.discard.append_array(deck)
		deck.clear()
	m.unit_decks[2] = supply
	for i in 4:
		check(r.place_order(seat,["Mobilize","Shop","Produce","Shop"][i],[0,1,1,1][i]),"own order")
		check(r.place_order(other,["Mobilize","Produce","Produce","Shop"][i],[0,home,home,1][i]),"rival order")
	for site in [home,home,1]:
		check(s.active == other and r.reveal(site),"blocked prefix")
		if s.phase == "shop": r.finish_order()
	check(s.active == seat and r.reveal(1) and not m.fallback,"first forward Shop")
	check(r.draw_units(seat,3) and r.draw_units(seat,3),"visible first hand")
	check(p.water == 2 and Search.choices(r) == [["buy",4,-1],["buy",5,-1],["buy",6,-1],["buy",8,-1],["pass"]],"same legal openings")
	return r

func _knowledge(r: Rules, seat: int, rush: bool) -> void:
	var other := 1-seat
	var legal := []
	for order in Rules.ACTIONS:
		if r.state.unrevealed_orders[other][order] > 0 and Rules.Orders.legal_order(r.state,other,order,0):
			legal.append(order)
	check(legal == ["Mobilize"],"remaining River order deducible from spent copies")
	for seed_value in [57,106,389]:
		var observed := World.sample(r.state,seed_value,seat)
		check(observed.board.stacks[0].back().action == "Mobilize","sampled legal reply")
		var reserves := observed.board.at(other,Rules.BASES[other])
		if rush:
			check(reserves.size() == 1 and reserves[0].name == WARRIOR and reserves[0].gear == "Heirloom Blade","remembered lone threat")
		else:
			check(reserves.is_empty() and observed.players[other].arm == 2 and observed.players[other].sh == 2,"public defenders")

func _record(ai: AI, stage: String, selected: Array, named: Array, evidence: Array) -> void:
	var chosen := {}
	var unresolved := 0
	var invalid := 0
	for row in ai.last_report:
		if row.action == selected: chosen = row
		unresolved += int(row.unresolved)
		invalid += int(row.invalid)
	check(not chosen.is_empty() and invalid == 0,"valid committed action in " + stage)
	# A single forced choice is applied without simulating alternatives.
	if chosen.is_empty() or ai.last_report.size() == 1: return
	evidence.append({"stage":stage,"choice":named,"options":ai.last_report.size(),
		"wins":chosen.wins,"samples":chosen.samples,"depth":chosen.get("tree_depth",0),
		"reserve":chosen.get("tree_reserve",0),"unresolved_all":unresolved,"invalid_all":invalid})

func _battle(r: Rules, seat: int, ai: AI = null, evidence: Array = []) -> void:
	var policy := Policy.new()
	var decks := [[],[]]
	decks[1-seat] = policy.formation(r,1-seat)
	decks[seat] = ai.formation(r,seat) if ai != null else policy.formation(r,seat)
	if ai != null:
		var action := ["formation",decks[seat].duplicate(true)]
		_record(ai,"formation",action,action,evidence)
	var result := r.enter_battle(decks,false)
	r.finish_battle(result.battle)

func _reply(r: Rules, seat: int, rush: bool) -> void:
	check(r.state.active == 1-seat and r.reveal(0) and r.state.phase == "move","expose rival order")
	var forces := r.origins(1-seat,0)
	check(forces.size() == int(rush),"visible invasion force")
	if forces.is_empty(): r.finish_order()
	else: check(r.move([forces[0].id]) and r.state.phase == "formation","committed invasion")

func _buy(r: Rules, title: String) -> void:
	var index := r.shop_offers().find(title)
	check(index >= 0 and r.buy(index),"buy " + title)

func _control(seat: int, rush: bool, first: String, liquidate := true) -> void:
	var r := _position(seat,rush)
	var s := r.state
	var p: Dictionary = s.players[seat]
	if first != "pass": _buy(r,first)
	r.finish_order()
	_reply(r,seat,rush)
	if s.phase == "formation": _battle(r,seat)
	check(r.reveal(1) and s.phase == "resolve","Produce after reply")
	var produced: int = p.water
	check(r.reveal(1) and s.phase == "shop" and not s.market.fallback,"second forward Shop")
	check(r.draw_units(seat,3) and r.draw_units(seat,3),"second recruitment")
	if liquidate and not p.support.is_empty(): check(r.sell_support(0,p.support[0]),"sell after production")
	if not p.recover.is_empty(): check(r.sell(p.recover[0].id),"sell casualty")
	var funded: int = p.water
	if first == FARM:
		check(produced == 3 and funded == 3 + int(liquidate) + int(rush),"investment and sale proceeds")
	var kit := []
	if r.control(0) != seat and funded >= 3:
		_buy(r,MASTER)
		kit.append(MASTER)
		if funded >= 4:
			var gear := SWORD if funded >= 5 else AXE
			_buy(r,gear)
			kit.append(gear)
	r.finish_order()
	check(r.reveal(0) and s.phase == "move","countermarch")
	var troops := r.origins(seat,0).filter(func(u): return u.name == MASTER)
	if troops.is_empty(): r.finish_order()
	else:
		check(r.move([troops[0].id]),"retain center and march recruit")
		if s.phase == "formation": _battle(r,seat)
	var expected := seat if ((rush and first == SWORD) or (not rush and first == FARM and liquidate)) else 1-seat
	print("INVEST control ",JSON.stringify([seat,rush,first,liquidate,produced,funded,kit,s.winner,s.scores]))
	check(s.phase == "score" and s.winner == expected and s.scores[expected] == 11 and s.scores[1-expected] == 10 and r.control(1) == seat,"control outcome " + first)

func _play(seat: int, rush: bool, tree: bool, budget: int, strict: bool) -> bool:
	var r := _position(seat,rush)
	_knowledge(r,seat,rush)
	var s := r.state
	var ai := AI.new("hard")
	ai.use_tree = tree
	ai.budget_multiplier = budget
	var start := Time.get_ticks_usec()
	var path := []
	var branches := []
	var evidence := []
	var root := ""
	var projected := false
	var target := SWORD if rush else FARM
	for step in 32:
		if s.phase == "score": break
		if s.phase == "formation":
			_battle(r,seat,ai,evidence)
			continue
		if s.active != seat:
			_reply(r,seat,rush)
			continue
		var offers := r.shop_offers()
		var stage := s.phase + (" draw " + str(s.market.draws) if s.phase == "shop" else "")
		var action := ai.resolve_action(r)
		if action.is_empty():
			check(false,"illegal or empty actor choice")
			break
		var named := action.duplicate()
		if action[0] == "buy": named[1] = offers[action[1]]
		path.append(named)
		_record(ai,stage,action,named,evidence)
		if step == 0:
			root = named[1] if named[0] == "buy" else named[0]
			for row in ai.last_report:
				check(row.invalid == 0 and row.samples > 0,"valid root trial")
				var label: String = offers[row.action[1]] if row.action[0] == "buy" else row.action[0]
				branches.append([label,row.wins,row.samples,row.unresolved,row.get("tree_depth",0),row.get("tree_reserve",0)])
				if label == target: projected = row.wins > 0
			var elapsed := Time.get_ticks_usec()-start
			var twin := _position(seat,rush)
			twin.state.market.unit_decks[2].reverse()
			twin.state.rng.randi()
			var other := AI.new("hard")
			other.use_tree = tree
			other.budget_multiplier = budget
			check(other.resolve_action(twin) == action and other.last_report == ai.last_report,"hidden draw order or RNG affected root")
			start = Time.get_ticks_usec()-elapsed
	check(s.phase == "score","diagnostic ends at scoring")
	var backed: bool = not evidence.is_empty() and evidence.all(func(row):
		return row.wins > 0 and row.samples > 0 and row.unresolved_all == 0 and row.invalid_all == 0)
	var won: bool = s.winner == seat and s.scores[seat] == 11 and s.scores[1-seat] == 10 and r.control(1) == seat
	print("INVEST bot ",JSON.stringify({"seat":seat,"rush":rush,"tree":tree,"budget":budget,"opening":root,"target":target,
		"target_has_win":projected,"branches":branches,"path":path,"winner":s.winner,"scores":s.scores,
		"evidence":evidence,"all_backed":backed,"strict_pass":won and backed,
		"held_center":r.control(1) == seat,"usec":Time.get_ticks_usec()-start}))
	if strict:
		check(won,"strict 11-10 and hold center, seat %d rush %s" % [seat,rush])
		check(backed,"strict positive support at each choice with no unfinished branches, seat %d rush %s" % [seat,rush])
	return s.winner == seat

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var strict := "--strict" in args
	check(not (strict and "--controls" in args),"--strict needs autonomous play")
	var budget := 1
	for arg in args:
		if arg.begins_with("--budget="):
			check(arg in ["--budget=1","--budget=2","--budget=4"],"budget must be 1, 2 or 4")
			budget = arg.trim_prefix("--budget=").to_int()
	for seat in 2:
		for rush in [false,true]:
			for opening in [FARM,SWORD,AXE,HARVESTER,"pass"]: _control(seat,rush,opening)
			_control(seat,rush,FARM,false)
	if failures == 0 and "--controls" not in args:
		var wins := 0
		for seat in 2:
			for rush in [false,true]:
				wins += int(_play(seat,rush,"--tree" in args,budget,strict))
		print("INVEST diagnostic wins ",wins,"/4. Strict checks ",strict)
	if failures == 0: print("PASS investment controls and requested diagnostics")
	quit(int(failures > 0))
