extends SceneTree
## A lost forward Shop permits just one purchase. Only a complete march
## from home wins now. Compare cash to an equivalent sale in both seats.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Policy = preload("res://map/ai_policy.gd")
const Search = preload("res://map/ai_search.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL sale ",message)

func _position(seat: int, funded: bool, strong_slot := -1, counterpick := false) -> Rules:
	var r := Rules.new(10,437,false)
	var s := r.state
	var rival := 1-seat
	s.round_number = 8
	s.first = rival
	s.active = rival
	s.scores = [9,9]
	s.board.fields.reverse() # Pipe Spigot at 2 permits the forward order.
	s.players[seat].water = int(funded)
	if not funded: s.players[seat].support.append("Moisture Harvester")
	s.players[seat].units.clear()
	s.players[rival].units[0].at = 1
	s.players[rival].units[1].at = 2
	s.players[rival].arm = 1 if strong_slot >= 0 else 2
	if counterpick:
		# Unmodified cards. The same two offers face the same lone Drifter.
		# Only the public inventory changes. The rival commits every token.
		s.players[rival].arm = 2 if strong_slot == 0 else 0
		s.players[rival].sh = 2 if strong_slot == 1 else 0
	r.add_unit(seat,"Drifter",0)
	if strong_slot < 0:
		s.market.unit_decks[0].erase("Sellsword")
		r.add_unit(seat,"Sellsword",Rules.BASES[seat])
	# Rival covers both of our last orders until the first two have passed.
	# Resolve their home orders first, then uncover our march and Shop.
	var base: int = Rules.BASES[seat]
	var enemy: int = Rules.BASES[rival]
	for i in 4:
		check(r.place_order(rival,["Shop","Produce","Shop","Produce"][i],[enemy,enemy,2,2][i]),"place rival")
		check(r.place_order(seat,["Mobilize","Shop","Shop","Mobilize"][i],[2,2,base,0][i]),"place own")
	for location in [enemy,0,enemy,base,2,2]:
		check(r.reveal(location),"reveal prefix")
		if s.phase in ["shop","move"]: r.finish_order()
	check(s.active == seat and r.reveal(2) and s.market.fallback,"lost forward shop")
	# Extract physical copies to make one pair of affordable reinforcements.
	for tier in [1,3]:
		var deck: Array = s.market.unit_decks[tier-1]
		# The defender attacks at full Might even after taking two wounds.
		# The Guardsman's Charge shield blocks its return hit.
		var pair := ["Sump Guardsman","Sump Guardsman"] if tier == 1 else ["Master Swordsman","Master Swordsman"]
		if tier == 1 and counterpick:
			pair = ["Sump Underdog","Namaki Spearfisher"]
		elif tier == 1 and strong_slot >= 0:
			pair = ["Sellsword","Pipewalker"]
			# Every position has its own catalog. The two arms of this test
			# differ only in Might, with unchanged titles, costs and slots.
			for i in 2:
				var power := 3 if i == strong_slot else 1
				s.cards[pair[i]].power = power
				s.combat[pair[i]].p = [power]
		for title in pair:
			check(title in deck,"physical copy " + title)
			deck.erase(title)
		s.market.unit_decks[tier-1] = pair + deck
		check(r.draw_units(seat,tier),"draw pair")
	var pool: Array = s.market.row + s.market.stock
	s.market.row = ["Wind Farm","Training Yard","Heirloom Blade","Altar of Sublimation"]
	for name in s.market.row:
		check(name in pool,"public supply")
		pool.erase(name)
	s.market.stock = pool
	return r

func _battle(r: Rules, actor: AI = null) -> void:
	var bot := Policy.new()
	var seat := r.state.active
	var decks := [[],[]]
	# The rival always spends all public Might on the lone defender.
	decks[1-seat] = bot.formation(r,1-seat)
	decks[seat] = actor.formation(r,seat) if actor != null else bot.formation(r,seat)
	if actor != null:
		check(actor.last_report.any(func(item): return item.action[1] == decks[seat] and item.invalid == 0),"valid formation")
		print("SALE ordered fighters ",decks[seat].map(func(u): return u.name))
	var playback := r.enter_battle(decks,false)
	r.finish_battle(playback.battle)

func _won(r: Rules, seat: int) -> bool:
	var s := r.state
	return s.phase == "score" and s.winner == seat and s.scores[seat] == 11 and s.scores[1-seat] == 10

func _control(seat: int, funded: bool, line: String) -> void:
	var r := _position(seat,funded)
	var s := r.state
	if line == "sell_unit":
		check(r.sell(r.at(seat,Rules.BASES[seat])[0].id),"sell attacker")
	elif line == "win" and not funded:
		check(r.sell_support(0,"Moisture Harvester"),"liquidate support")
	if line != "pass": check(r.buy(0),"recruit")
	r.finish_order()
	check(r.reveal(2),"reveal attack")
	check(r.move(r.origins(seat,2).map(func(u): return u.id)),"attack")
	if s.phase == "formation": _battle(r)
	check(_won(r,seat if line == "win" else 1-seat),"control " + line + " " + str(s.scores))

func _sensitivity_controls(seat: int, strong_slot: int, counterpick := false) -> void:
	for slot in [-1,0,1]:
		var r := _position(seat,true,strong_slot,counterpick)
		check(Search.choices(r) == [["buy",0,-1],["buy",1,-1],["pass"]],"unchanged A/B menu")
		if slot >= 0: check(r.buy(slot),"counterfactual purchase")
		r.finish_order()
		check(r.reveal(2),"counterfactual attack")
		if slot < 0:
			check(r.origins(seat,2).is_empty(),"no attacker after pass")
			r.finish_order()
		else:
			check(r.move(r.origins(seat,2).map(func(u): return u.id)),"counterfactual march")
			if r.state.phase == "formation": _battle(r)
		if counterpick:
			print("COUNTERPICK control seat ",seat," defense ",("Might" if strong_slot == 0 else "Shield")," action slot ",slot," winner ",r.state.winner," scores ",r.state.scores)
		check(_won(r,seat if slot == strong_slot else 1-seat),"counterpick control" if counterpick else "Might crossover control")

func _play(seat: int, funded: bool, tree: bool, strong_slot := -1, counterpick := false) -> void:
	var r := _position(seat,funded,strong_slot,counterpick)
	var s := r.state
	var ai := AI.new("hard")
	ai.use_tree = tree
	var path := []
	if counterpick:
		print("COUNTERPICK seat ",seat," defense ",("Might" if strong_slot == 0 else "Shield")," offers ",s.market.hand," expected ",s.market.hand[strong_slot])
	var start := Time.get_ticks_usec()
	for step in 12:
		if s.phase == "score": break
		if s.phase == "formation":
			_battle(r,ai)
			continue
		var options := Search.choices(r)
		var action := ai.resolve_action(r)
		check(not action.is_empty() and action in options,"legal move")
		if action.is_empty(): break
		path.append(action)
		if step == 0:
			var samples := []
			for item in ai.last_report:
				check(item.invalid == 0 and item.samples > 0,"sample valid root")
				samples.append([item.action,item.wins,item.samples,item.unresolved])
			print("SALE root seat ",seat," funded ",funded," tree ",tree," strong_slot ",strong_slot," action/wins/trials/unresolved ",samples)
			check(action[0] == ("buy" if funded else "sell_support"),"funding decision")
			if strong_slot >= 0: check(action == ["buy",strong_slot,-1],"purchase counters public defense" if counterpick else "purchase tracks changed Might")
	print("SALE seat ",seat," funded ",funded," tree ",tree," strong_slot ",strong_slot," path ",path," winner ",s.winner," scores ",s.scores," usec ",Time.get_ticks_usec()-start)
	check(_won(r,seat),"autonomous 11-10 win")

func _initialize() -> void:
	var tree := "--tree" in OS.get_cmdline_user_args()
	if "--counterpick" in OS.get_cmdline_user_args():
		for seat in 2:
			for strong_slot in 2:
				_sensitivity_controls(seat,strong_slot,true)
				_play(seat,true,tree,strong_slot,true)
		if failures == 0: print("PASS counterpicks against public Might and Shields in both seats")
		quit(int(failures > 0))
		return
	for seat in 2:
		for funded in [false,true]:
			for line in ["win","pass","sell_unit"]: _control(seat,funded,line)
			_play(seat,funded,tree)
		for strong_slot in 2:
			_sensitivity_controls(seat,strong_slot)
			_play(seat,true,tree,strong_slot)
	if failures == 0: print("PASS sale, cash and Might crossover across both seats")
	quit(int(failures > 0))
