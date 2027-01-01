extends SceneTree
## A root can choose well while never sampling the same move in a future
## round. Measure each independently. Mirrors and hidden twins are controls,
## not additional matches. --tree selects the candidate, --strict gates it.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Policy = preload("res://map/ai_policy.gd")
const TreeSearch = preload("res://map/ai_tree.gd")
const Memory = preload("res://map/battle_memory.gd")
const World = preload("res://map/ai_world.gd")
const Gear = preload("res://map/equipment.gd")
const DRUMS := "War Drums"
const SWORD := "Zweihander"
const MASTER := "Master Swordsman"
const WARRIOR := "Namaki Warrior"
const BLADE := "Heirloom Blade"
const VISITS := 128
const GEAR_VISITS := 32
var failures := 0
var candidate := false
var strict := false

# Capture the actual equipment commitment before a defeated token is
# removed. Otherwise a naked defeat could masquerade as keeping War Drums.
class ObservedRules extends Rules:
	var committed := []

	func enter_battle(formations: Array, capture_frames := true) -> Dictionary:
		committed = formations.duplicate(true)
		return super.enter_battle(formations,capture_frames)

func check(ok: bool, label: String) -> void:
	if ok: return
	printerr("FAIL projection ",label)
	failures += 1

func _take(pool: Array, title: String) -> void:
	check(title in pool,"physical copy " + title)
	pool.erase(title)

func _position(seat: int, scenario: String, twin := false, boundary := "") -> Rules:
	var r := Rules.new(10,1849,false)
	var s := r.state
	var other := 1-seat
	s.first = seat
	s.active = seat
	s.round_number = 9
	s.scores = [9,9]
	match boundary:
		"quiet": s.scores = [6,6]
		"near": s.scores = [7,7]
		"tie": s.scores[seat] = 8
	s.board.fields.reverse()
	s.players[seat].units.clear()
	s.players[other].units.clear()
	var m := s.market
	# A concealed, uninvolved rival back. Vary its identity within tier.
	var hidden := "Sellsword" if twin else "Pipewalker"
	_take(m.unit_decks[0],hidden)
	var home: int = Rules.BASES[other]
	r.add_unit(other,hidden,home if scenario == "decline" else (0 if scenario == "hold" else 1))
	if scenario == "hold":
		r.add_unit(seat,"Drifter",1)
		r.add_unit(seat,"Drifter",2)
	elif scenario == "defend":
		# The search viewer is the attacker. The projected defender knows its
		# own inventory but only sees the attacking unit's back unless revealed.
		r.add_unit(seat,"Drifter",0)
		var title := WARRIOR if boundary == "blind_warrior" else MASTER
		_take(m.unit_decks[2],title)
		var attacker := r.add_unit(seat,title,Rules.BASES[seat])
		if boundary == "known":
			s.battle = {"armies":[[],[]]}
			s.battle.armies[seat].append(attacker)
			Memory.reveal(s,seat,[attacker.at])
			s.battle.clear()
		var guard := r.add_unit(other,"Drifter",2)
		guard.gear = DRUMS
		Memory.reveal_tokens(s,other,[2],[guard])
		s.players[other].gear = [SWORD]
		s.seen_gear[other] = [SWORD]
		var gear_supply: Array = m.row + m.stock
		_take(gear_supply,DRUMS)
		_take(gear_supply,SWORD)
		m.row = gear_supply.slice(0,4)
		m.stock = gear_supply.slice(4)
	else:
		r.add_unit(seat,"Drifter",0)
		if scenario == "march":
			_take(m.unit_decks[0],"Sellsword")
			r.add_unit(seat,"Sellsword",Rules.BASES[seat])
			r.add_unit(other,"Drifter",2)
		elif scenario == "decline":
			# This lone garrison could attack but cannot beat a known Master.
			r.add_unit(seat,"Drifter",1)
		else:
			var pool: Array = m.row + m.stock
			_take(pool,DRUMS)
			_take(pool,SWORD)
			if boundary == "reply":
				_take(pool,BLADE)
				s.players[other].gear = [BLADE]
				s.seen_gear[other] = [BLADE]
			m.row = pool.slice(0,4)
			m.stock = pool.slice(4)
			var fighter := r.add_unit(seat,"Drifter",Rules.BASES[seat])
			fighter.gear = DRUMS if scenario == "swap" else SWORD
			s.players[seat].gear = [SWORD if scenario == "swap" else DRUMS]
	if scenario in ["decline","swap","keep"]:
		_take(m.unit_decks[2],MASTER)
		var enemy := r.add_unit(other,MASTER,2)
		# Previously revealed survivor, alone and never mixed.
		s.battle = {"armies":[[],[]]}
		s.battle.armies[other].append(enemy)
		Memory.reveal(s,other,[2])
		s.battle.clear()
	var stack := ["Mobilize","Shop","Produce","Shop"]
	var cover := ["Shop","Shop","Produce","Produce"]
	var sites := [home,home,home,2]
	var reveals := [home,home,home,2,2,2,2,2]
	if boundary == "pending":
		# The rival still has a face-down order over our last Shop.
		stack = ["Shop","Mobilize","Produce","Shop"]
		cover = ["Produce","Shop","Shop","Produce"]
		sites = [2,home,home,2]
		reveals = [home,home,2,2,2,2]
	var packs := 2 if boundary == "pack_more" else int(boundary == "pack_end")
	if packs > 0:
		stack = ["Produce","Shop","Mobilize","Shop"]
		var supply: Array = m.row + m.stock
		for i in packs:
			_take(supply,"Pack Beasts")
			s.players[seat].support.append("Pack Beasts")
		m.row = supply.slice(0,4)
		m.stock = supply.slice(4)
	if boundary == "inverted":
		# Each Rules fixture loads its own local catalog. Mirror both representations.
		for title in [DRUMS,SWORD]:
			var power := 3 if title == DRUMS else 0
			s.cards[title].power = power
			s.combat[title].lv = [power]
	if twin:
		for deck in m.unit_decks: deck.reverse()
		m.stock.reverse()
		s.rng.randi()
	for i in 4:
		check(r.place_order(seat,stack[i],2),"stack")
		check(r.place_order(other,cover[i],sites[i]),"cover")
	for at in reveals:
		check(r.reveal(at),"legal prefix")
		if s.phase == "shop" or (packs > 0 and s.phase == "move"): r.finish_order()
	if packs > 0:
		check(s.phase == "produce_move" and s.produce_moves == 2*packs,"Pack Beasts production")
		check(r.produce_shift(r.origins(seat,2)[0].id,2) and s.order.has("pack_home"),"Pack Beasts attack")
	check(s.phase == "move" and s.active == seat and r.origins(seat,2).size() == 1,"lone origin")
	if scenario in ["swap","keep","defend"]:
		check(r.move([r.origins(seat,2)[0].id]) and s.phase == "formation","stage gear choice")
	return r

func _battle(r: Rules, seat: int, lineup: Array) -> void:
	var decks := [[],[]]
	decks[seat] = lineup
	decks[1-seat] = Policy.new().formation(r,1-seat)
	var playback := r.enter_battle(decks,false)
	r.finish_battle(playback.battle)

func _result(r: Rules, seat: int, scenario: String) -> String:
	var s := r.state
	check(s.phase == "score","round reached score")
	if scenario in ["swap","keep"]:
		var pool: Array = s.players[seat].gear.duplicate()
		for unit in s.players[seat].units: pool.append_array(Gear.items(unit))
		pool.sort()
		check(pool == [DRUMS,SWORD],"one physical copy of each gear")
		if s.winner == seat:
			check(r.control(2) == seat and Gear.items(r.at(seat,2)[0]) == [SWORD],"winning fighter wears sword")
	if s.winner == seat:
		check(s.scores[seat] == 11 and s.scores[1-seat] == 10,"11-10 victory")
		check(r.control(2) == (1-seat if scenario == "decline" else seat),"Spigot ownership")
		if scenario in ["hold","decline"]: check(r.control(1) == seat,"held center")
		return "win"
	if scenario in ["hold","decline"]:
		check(s.winner == -1 and s.scores == [10,10] and r.control(1) == -1,"10-10 overtime")
		if scenario == "decline": check(r.control(2) == 1-seat and s.players[seat].units.size() == 1,"losing attack")
		return "overtime"
	check(s.winner == 1-seat and s.scores[seat] == 10 and s.scores[1-seat] == 11,"10-11 loss")
	return "loss"

func _control(seat: int, scenario: String, favorable: bool) -> void:
	var r := _position(seat,scenario)
	if r.state.phase == "move":
		if favorable == (scenario in ["hold","decline"]): r.finish_order()
		else: check(r.move([r.origins(seat,2)[0].id]),"control march")
	if r.state.phase == "formation":
		var lineup := Policy.new().formation(r,seat)
		if scenario in ["swap","keep"]: Gear.assign(lineup[0],[SWORD if favorable else DRUMS])
		_battle(r,seat,lineup)
	var expected := "win" if favorable else ("overtime" if scenario in ["hold","decline"] else "loss")
	check(_result(r,seat,scenario) == expected,scenario + " control " + expected)

func _visit(source: Rules, viewer: int, k: int) -> TreeSearch:
	var search := TreeSearch.new()
	search._enabled = candidate
	search.viewer = viewer
	search.root_round = source.state.round_number
	search.bot.begin_rollout(hash([viewer,search.root_round,k]))
	search.game = ObservedRules.new(10,0,false,World.sample(source.state,1009+k,viewer))
	# No trial is being backed up by this direct continuation. A pass probe
	# may update diagnostics, never the actual sample and result counts.
	search.tasks = [[null,{"invalid":0,"samples":0,"wins":0,"terminal":0,"losses":0,"unresolved":0,
		"pass_probes":0,"pass_wins":0,"pass_unresolved":0,"gear_probes":0,"gear_worlds":0,
		"gear_combats":0,"gear_wins":0,"gear_unresolved":0,"gear_decisive":0},TreeSearch.MATCH_LIMIT,false,k]]
	return search

func _counters(row: Dictionary, label: String) -> Array:
	var counts := [row.pass_probes,row.pass_wins,row.pass_unresolved]
	if strict:
		var expected := [0,0,0]
		match label:
			"hold","decline","pack_end": expected = [1,1,0]
			"near","tie","pack_more": expected = [1,0,1]
			"march": expected = [1,0,0]
		check(counts == expected,label + " pass probes/wins/unresolved")
		for key in ["samples","wins","terminal","losses","unresolved","invalid"]:
			check(row[key] == 0,label + " no fake " + key)
	return counts

func _gear_counts(row: Dictionary, label: String) -> Array:
	var counts := [row.gear_probes,row.gear_worlds,row.gear_combats,row.gear_wins,row.gear_unresolved,row.gear_decisive]
	if strict:
		check(row.gear_probes <= 1 and row.gear_worlds <= 2*row.gear_probes,label + " bounded actor worlds")
		check(row.gear_wins+row.gear_unresolved <= row.gear_combats and row.gear_combats <= 8*row.gear_probes,label + " bounded combat accounting")
		match label:
			"swap","keep","known","inverted":
				check(counts == [1,2,4,2,0,1],label + " robust 2-world comparison")
			"reply":
				check(counts == [1,2,8,2,0,0],"public Blade counters the sword")
			"quiet": check(counts == [0,0,0,0,0,0],"no comparison outside scoring reach")
			"blind_master","blind_warrior":
				check(row.gear_probes == 1 and row.gear_worlds == 2 and row.gear_combats > 0,"actor resampling exercised")
			"pack_more": check(row.gear_decisive == 0,"pending movement prevents terminal proof")
	return counts

# Only this experiment changes card power, in the test state's two catalog
# views. Force both commands separately to prove the combat result flipped.
func _inversion_controls(seat: int) -> void:
	for item in [DRUMS,SWORD]:
		var r := _position(seat,"swap",false,"inverted")
		var lineup := Policy.new().formation(r,seat)
		Gear.assign(lineup[0],[item])
		_battle(r,seat,lineup)
		var victor := seat if item == DRUMS else 1-seat
		check(r.state.phase == "score" and r.state.winner == victor and r.state.scores[victor] == 11 and r.state.scores[1-victor] == 10,"inverted control " + item)

# Observe actual projected commitments. In the blind pair the planner knows
# its own attacker, but the defender can use only the same concealed back.
func _gear_case(seat: int, label: String) -> Dictionary:
	var defend := label in ["known","blind_master","blind_warrior"]
	var viewer := 1-seat if defend else seat
	var source := _position(viewer,"defend" if defend else "swap",false,label)
	var decisions := []
	var wins := 0
	var swords := 0
	var probes := 0
	var combats := 0
	for k in GEAR_VISITS:
		var search := _visit(source,viewer,k)
		var game := search.game as ObservedRules
		var s := game.state
		var row: Dictionary = search.tasks[0][1]
		check(s.battle.attacker == viewer and s.phase == "formation","staged gear comparison")
		check(Gear.items(s.battle.armies[seat][0]) == [DRUMS] and s.players[seat].gear == [SWORD],"actor inventory")
		if defend:
			check(s.battle.armies[viewer][0].name == (WARRIOR if label == "blind_warrior" else MASTER),"outer viewer knows own army")
			check(s.sightings[viewer].is_empty() == (label != "known"),"attacker's public history")
		var prior := var_to_bytes([s.players[seat],s.sightings,s.seen_gear,s.market.row,s.market.unit_decks.map(func(d): return d.size())])
		# Stop at this battle even if another Pack Beasts action remains.
		search._resolve_formation()
		check(not search._invalid and s == game.state,"legal gear projection")
		_counters(row,"gear_" + label)
		var counts := _gear_counts(row,label)
		probes += int(row.gear_probes)
		combats += int(row.gear_combats)
		var kit := Gear.items(game.committed[seat][0])
		check(kit == [DRUMS] or kit == [SWORD],"one real item committed")
		swords += int(kit == [SWORD])
		decisions.append([prior,game.committed[seat],counts])
		if label == "pack_more":
			check(s.phase == "produce_move" and s.produce_moves == 2 and s.winner < 0 and s.scores == [9,9],"gear before Pack Beasts continuation")
			continue
		if label == "quiet":
			check(s.phase == "score" and s.winner == -1 and s.scores[seat] == (8 if kit == [SWORD] else 7),"earlier battle still scores")
			continue
		if label == "reply": check(Gear.items(game.committed[1-seat][0]) == [BLADE],"real counter equipped")
		var won: bool = kit == [DRUMS] if label == "inverted" else (kit == [SWORD] and label not in ["reply","blind_warrior"])
		var victor := seat if won else 1-seat
		check(s.phase == "score" and s.winner == victor and s.scores[victor] == 11 and s.scores[1-victor] == 10,label + " actual battle scores")
		wins += int(s.winner == seat)
	if strict:
		if label in ["known","inverted"]: check(wins == GEAR_VISITS,label + " always select winning item")
		if label in ["quiet","reply","pack_more"]: check(swords > 0 and swords < GEAR_VISITS,label + " fallback explores both")
	print("GEAR seat ",seat," ",label," sword/wins/probes/combats ",[swords,wins,probes,combats]," visits ",GEAR_VISITS)
	return {"decisions":decisions,"wins":wins}

# Stop immediately after the projected choice, before the rollout can
# consume pending orders or the second Pack Beasts movement allowance.
func _boundary(source: Rules, seat: int, label: String) -> Dictionary:
	var passes := []
	var counts := [0,0,0]
	for k in VISITS:
		var search := _visit(source,seat,k)
		var r := search.game
		var s := r.state
		var row: Dictionary = search.tasks[0][1]
		if label == "pending": check(s.board.stacks[2].size() == 2 and s.board.stacks[2].back().seat == 1-seat,"pending cover")
		check(search._resolve_turn() and not search._invalid and s == r.state,label + " legal choice")
		if s.phase == "formation": _battle(r,seat,Policy.new().formation(r,seat))
		var held := r.control(1) == seat
		passes.append(held)
		var measured := _counters(row,label)
		for i in 3: counts[i] += measured[i]
		match label:
			"pending":
				check(s.phase == "resolve" and s.active == 1-seat and s.board.stacks[2].size() == 2,"pending rival still acts")
				check(s.scores == [9,9] and s.winner < 0,"pending no score")
			"pack_more":
				check(s.phase == "produce_move" and s.active == seat and s.produce_moves == 2 and s.order.at == 2,"Pack Beasts continuation")
				check(s.scores == [9,9] and s.winner < 0,"Pack Beasts no early score")
			"pack_end":
				check(_result(r,seat,"decline") == ("win" if held else "overtime"),"last Pack Beasts shift")
			_:
				check(s.phase == "score" and s.scores[seat] == source.state.scores[seat] + 1 + int(held),"controlled field scoring")
				check(s.scores[1-seat] == source.state.scores[1-seat]+1,"rival score")
				check(s.winner == (1-seat if label == "tie" and not held else -1),"no pass victory")
	if strict:
		check(true in passes,label + " pass reachable")
		check((false in passes) == (label != "pack_end"),label + " only a winning pass forces the move")
	return {"passes":passes,"counters":counts}

func _project(source: Rules, seat: int, scenario: String, prefix := false) -> Array:
	var outcomes := []
	var worn := []
	for k in VISITS:
		var rival_turn := prefix and source.state.phase == "move"
		var search := _visit(source,1-seat if rival_turn else seat,k)
		var observed := search.game as ObservedRules
		var sampled := observed.state
		var row: Dictionary = search.tasks[0][1]
		if scenario in ["decline","swap","keep"]:
			check(sampled.board.at(1-seat,2)[0].name == MASTER,"known defender sampled")
		if prefix:
			search._extend = true
			search._prefix(row,{})
		else:
			if sampled.phase == "move":
				check(search._resolve_turn() and sampled.phase in ["score","formation"],"projected move")
			if sampled.phase == "formation": search.advance_round()
		check(not search._invalid and observed.state == sampled,"legal projection")
		_counters(row,scenario)
		if scenario in ["swap","keep"]:
			_gear_counts(row,scenario)
			var items := Gear.items(observed.committed[seat][0])
			check(items.size() <= 1,"one slot on Drifter")
			worn.append_array(items)
		outcomes.append(_result(search.game,seat,scenario))
	if strict:
		check("win" in outcomes,scenario + " projected winning branch")
		if scenario in ["swap","keep"]:
			check(worn.count(SWORD) == VISITS and outcomes.count("win") == VISITS,scenario + " always take proven gear win")
		elif scenario == "march": check("loss" in outcomes,"losing pass remains reachable")
		else: check(outcomes.count("win") == VISITS,scenario + " always accept terminal pass")
	return outcomes

func _root(r: Rules, seat: int, scenario: String) -> Dictionary:
	var ai := AI.new("hard")
	ai.use_tree = candidate
	var action := []
	if r.state.phase == "move":
		action = ai.resolve_action(r)
		if r.state.phase == "formation": _battle(r,seat,Policy.new().formation(r,seat))
	else:
		action = ["formation",ai.formation(r,seat)]
		_battle(r,seat,action[1])
	var chosen := {}
	var total := 0
	var reserve := 0
	for row in ai.last_report:
		check(row.invalid == 0,"valid root branch")
		if row.action == action: chosen = row
		total += int(row.samples)
		reserve += int(row.get("tree_reserve",0))
		if strict:
			check(row.samples == row.wins + row.losses + row.unresolved,"root samples reconcile")
			check(row.get("pass_probes",-1) >= row.get("pass_wins",0)+row.get("pass_unresolved",0),"probe accounting")
			check(row.get("gear_combats",-1) >= row.get("gear_wins",0)+row.get("gear_unresolved",0),"root gear probes reconcile")
	check(not chosen.is_empty() and ai.last_report.size() > 1,"real root decision")
	var result := _result(r,seat,scenario)
	if strict:
		check(result == "win" and chosen.get("wins",0) > 0,scenario + " backed root win")
		check(total == chosen.get("tree_budget",0) + reserve,"root budget excludes pass checks")
	return {"action":action,"result":result,"ledger":ai.last_report,"wins":chosen.get("wins",0),"samples":chosen.get("samples",0)}

func _initialize() -> void:
	candidate = "--tree" in OS.get_cmdline_user_args()
	strict = "--strict" in OS.get_cmdline_user_args()
	for seat in 2:
		_inversion_controls(seat)
		for label in ["quiet","reply","pack_more","known","inverted"]: _gear_case(seat,label)
		var master := _gear_case(seat,"blind_master")
		var warrior := _gear_case(seat,"blind_warrior")
		check(master.decisions == warrior.decisions,"defender action and evidence independent of hidden attacker")
		if strict: check(master.wins > warrior.wins,"hidden substitution changes actual battle outcomes")
		for label in ["quiet","near","tie","pending","pack_more","pack_end"]:
			var board := "decline" if label.begins_with("pack") else "hold"
			var stats := _boundary(_position(seat,board,false,label),seat,label)
			check(stats == _boundary(_position(seat,board,true,label),seat,label),label + " hidden twin")
			print("PASS_BOUNDARY seat ",seat," ",label," passes ",stats.passes.count(true),"/",VISITS," probes/wins/unresolved ",stats.counters)
		for scenario in ["hold","decline","march","swap","keep"]:
			_control(seat,scenario,true)
			_control(seat,scenario,false)
			var r := _position(seat,scenario)
			var twin := _position(seat,scenario,true)
			var outcomes := _project(r,seat,scenario)
			check(outcomes == _project(twin,seat,scenario),scenario + " hidden twin projection")
			if candidate and scenario in ["swap","keep"]:
				check(outcomes == _project(r,seat,scenario,true),scenario + " prefix matches rollout")
				check(outcomes == _project(twin,seat,scenario,true),scenario + " hidden twin prefix")
			if candidate and scenario in ["hold","decline"]:
				var opposing := _project(r,seat,scenario,true)
				print("PASS_RIVAL actor ",seat," ",scenario," prefix wins ",opposing.count("win"),"/",VISITS)
			var result := _root(r,seat,scenario)
			check(result == _root(twin,seat,scenario),scenario + " hidden twin action and ledger")
			result.erase("ledger")
			print("PROJECTION seat ",seat," ",scenario," root ",JSON.stringify(result),
				" projected W/L/overtime ",[outcomes.count("win"),outcomes.count("loss"),outcomes.count("overtime")])
	print("PROJECTION tree ",candidate," strict ",strict," failures ",failures)
	quit(int(failures > 0))
