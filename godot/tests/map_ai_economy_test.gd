extends SceneTree
## A two-round crossover. The same purchase faces two distinct replies.
## No omniscient expected move. Assert outcomes of the fixed legal lines
## and check that the AI cannot see the concealed order of future draws.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok: return
	printerr("FAIL economy ",label)
	failures += 1

func _take(deck: Array, title: String) -> void:
	check(title in deck,"missing physical copy of " + title)
	deck.erase(title)

func _position(seat: int, first: int) -> Rules:
	var r := Rules.new(10,239,false)
	var s := r.state
	var rival := 1-seat
	s.round_number = 7
	s.first = first
	s.active = first
	s.scores = [8,8]
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map_catalog.json"))
	s.board.fields.clear()
	for title in ["Namak River","The Yard","The Ribs"]:
		for field in catalog.fields:
			if field.name == title: s.board.fields.append(field)
	s.players[seat].units[0].at = 1
	s.players[rival].units[0].at = 2
	s.players[rival].units[1].at = 2
	for title in ["Shieldbreaker","Outrider Drifter","Sellsword"]:
		_take(s.market.unit_decks[int(s.cards[title].cost)-1],title)
		r.add_unit(rival,title,2 if title == "Sellsword" else Rules.BASES[rival])
	var pool := s.market.row + s.market.stock
	s.market.row = ["Wind Farm","Altar of Sublimation","Heirloom Blade","Training Yard"]
	for title in s.market.row: _take(pool,title)
	s.market.stock = pool
	# Fix the test deck before play. The AI sees only this turn's actual hand.
	var face_up := ["Shieldbreaker","Assassin","Fencer","Marksman"]
	for title in face_up: _take(s.market.unit_decks[1],title)
	s.market.unit_decks[1] = face_up + s.market.unit_decks[1]
	var future := ["Master Swordsman","Master Swordsman","Brawler","Brawler"]
	for title in future: _take(s.market.unit_decks[2],title)
	s.market.unit_decks[2] = future + s.market.unit_decks[2]
	for i in 4:
		for actor in [first,1-first]:
			if actor == rival:
				check(r.place_order(actor,"Shop" if i < 2 else "Produce",Rules.BASES[rival]),"rival prefix")
			else:
				check(r.place_order(actor,"Shop" if i < 2 else "Mobilize",[1,Rules.BASES[seat],2,2][i]),"own prefix")
	for i in 7:
		var actor := s.active
		var site: int = Rules.BASES[rival] if actor == rival else (2 if i < 4 else Rules.BASES[seat])
		if actor == seat and i >= 6: site = 1
		check(r.reveal(site),"prefix reveal")
		if actor == seat and site == 1: break
		if s.phase in ["shop","move"]: r.finish_order()
	if s.phase == "resolve": check(r.reveal(1),"final prefix shop")
	check(s.active == seat and s.order.at == 1 and not s.market.fallback,"held forward shop")
	check(r.draw_units(seat,2) and r.draw_units(seat,2),"opening hand")
	return r

# Use the same explicit formation convention for both lines and both seats.
func _resolve_combat(r: Rules) -> void:
	var s := r.state
	var decks := [[],[]]
	for side in 2:
		var bonus := r.battle_bonuses(side)
		var units := r.strongest(s.battle.armies[side])
		for unit in units:
			decks[side].append({"name":unit.name,"map_id":unit.id,"arm":bonus.arm if decks[side].is_empty() else 0,"sh":0})
	var playback := r.enter_battle(decks)
	r.finish_battle(playback.battle)

func _line(seat: int, first: int, farm: bool, rush: bool) -> int:
	var r := _position(seat,first)
	var s := r.state
	var rival := 1-seat
	var title := "Wind Farm" if farm else "Shieldbreaker"
	check(r.buy(r.shop_offers().find(title)),"opening purchase")
	r.finish_order()
	if s.phase == "resolve":
		check(s.active == rival and r.reveal(Rules.BASES[rival]),"last rival shop")
		r.finish_order()
	check(s.scores == [9,9] and s.winner == -1,"no immediate reward advantage")
	check(r.next_round() and s.first == 1-first,"tie rotates real initiative")
	# Own sequence pays for a second unit only after two Produce orders.
	# Rival covers the empty field first or invades the garrison instead.
	for i in 4:
		for actor in [s.first,1-s.first]:
			if actor == seat:
				check(r.place_order(actor,["Mobilize","Shop","Produce","Produce"][i],0 if i == 0 else Rules.BASES[seat]),"production line")
			else:
				check(r.place_order(actor,["Shop","Shop","Produce","Mobilize"][i],(1 if rush else 0) if i == 3 else Rules.BASES[rival]),"rival reply")
	var turns := [0,0]
	for i in 8:
		var actor := s.active
		var turn: int = turns[actor]
		turns[actor] += 1
		var site: int = Rules.BASES[actor]
		if actor == rival and turn == 0: site = 1 if rush else 0
		if actor == seat and turn == 3: site = 0
		check(r.reveal(site),"response reveal")
		if s.phase == "shop":
			if actor == seat:
				check(s.players[seat].water == (6 if farm else 2),"two production payouts")
				check(r.draw_units(seat,3) and r.draw_units(seat,3),"future offers actually drawn")
				for j in 2:
					var index := r.shop_offers().find("Master Swordsman")
					if r.can_start_purchase(actor,index): check(r.buy(index),"funded recruitment")
			r.finish_order()
		elif s.phase == "move":
			var group := r.at(actor,Rules.BASES[actor])
			if actor == rival and rush: group = r.at(actor,2).filter(func(u): return u.name == "Sellsword")
			check(r.move(group.map(func(u): return u.id)),"committed march")
			if s.phase == "formation": _resolve_combat(r)
	check(s.phase == "score","second round finished")
	return s.winner

func _diagnostic(seat: int, first: int) -> void:
	var r := _position(seat,first)
	var offers := r.shop_offers()
	var ai := AI.new("hard")
	ai.use_tree = "--tree" in OS.get_cmdline_user_args()
	var action := ai.resolve_action(r)
	var report := ai.last_report.duplicate(true)
	var twin := _position(seat,first)
	twin.state.market.unit_decks[2].reverse()
	twin.state.market.stock.reverse()
	twin.state.rng.randi()
	check(ai.resolve_action(twin) == action and ai.last_report == report,"future information changed purchase")
	var samples := {}
	for branch in report:
		if branch.action[0] != "buy": continue
		var title: String = offers[branch.action[1]]
		if title in ["Wind Farm","Shieldbreaker"]:
			samples[title] = [branch.wins,branch.samples,branch.unresolved,branch.deep_wins,branch.deep,branch.estimate,branch.get("tree_depth",0)]
	check(samples.size() == 2,"both opportunities evaluated")
	print("ECONOMY seat ",seat," first ",first," action ",action," wins/trials/unresolved/deepWins/deepTrials/estimate/treeDepth ",samples)

func _initialize() -> void:
	for seat in 2:
		for first in 2:
			for rush in [false,true]:
				for farm in [false,true]:
					var winner := _line(seat,first,farm,rush)
					print("CONTROL seat ",seat," first ",first," rush ",rush," farm ",farm," winner ",winner)
					check(winner == (seat if rush != farm else 1-seat),"purchase payoff changes with reply")
			_diagnostic(seat,first)
	if failures == 0: print("PASS two-round economy crossover, paired hidden draws and both initiatives")
	quit(int(failures > 0))
