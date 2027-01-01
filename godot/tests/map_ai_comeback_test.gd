extends SceneTree
## 0-7, last planning decision. The rival's three fields score exactly 10.
## Two home Shops are buried under Produce, no attackers are already queued.
## Evaluate legal command lines independently of the search value.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL comeback ",label)

func position(seat: int, twin: bool) -> Rules:
	var r := Rules.new(10,1,false)
	var s := r.state
	var rival := 1-seat
	s.round_number = 4
	s.first = rival
	s.active = rival
	s.scores[rival] = 7
	for player in s.players: player.water = 0
	for site in 2: s.players[rival].units[site].at = site
	r.add_unit(rival,"Drifter",2)
	# No movement support in the public market. The only way to open a
	# field for Pipewalker before scoring would itself require an attack.
	var pool := s.market.row + s.market.stock
	s.market.row = ["Heirloom Blade","Heirloom Blade","Altar of Sublimation","Training Yard"]
	for title in s.market.row:
		check(title in pool,"finite copy of " + title)
		pool.erase(title)
	s.market.stock = pool
	var hidden := ["Produce","Produce","Shop","Shop"]
	if twin:
		hidden.reverse()
		for deck in s.market.unit_decks: deck.reverse()
		s.market.stock.reverse()
		s.rng.randi()
	for i in 4:
		check(r.place_order(rival,hidden[i],Rules.BASES[rival]),"legal rival prefix")
		if i < 3: check(r.place_order(seat,["Shop","Shop","Produce"][i],Rules.BASES[seat]),"legal own prefix")
	check(s.active == seat and s.phase == "planning","last slot")
	return r

# Both sides decline shopping. One reserve alone can trade with a flank
# defender. Sending both captures the field instead, preventing the 10th VP.
func control(seat: int, twin: bool, order: String, site: int, autonomous := false) -> void:
	var r := position(seat,twin)
	var s := r.state
	var ai := AI.new("hard")
	ai.use_tree = "--tree" in OS.get_cmdline_user_args()
	check(r.place_order(seat,order,site),"legal final order")
	for i in 8:
		var actor := s.active
		var location: int = site if actor == seat and site in r.exposed(seat) else Rules.BASES[actor]
		if autonomous and actor == seat: location = ai.reveal_at(r)
		check(r.reveal(location),"exposed order")
		match s.phase:
			"shop": r.finish_order()
			"move":
				if autonomous:
					var action := ai.resolve_action(r)
					print("FOLLOW ",seat," ",action)
					check(s.phase == "formation","AI executes its planned attack")
				else:
					var ids := r.at(seat,Rules.BASES[seat]).map(func(u): return u.id)
					check(r.move(ids) and s.phase == "formation","reachable attack")
				if s.phase != "formation": return
				var decks := [[],[]]
				for side in 2:
					for unit in s.battle.armies[side]:
						decks[side].append({"map_id":unit.id,"name":unit.name,"arm":0,"sh":0})
				if autonomous: decks[seat] = ai.formation(r,seat)
				var result := r.enter_battle(decks)
				r.finish_battle(result.battle)
	check(s.phase == "score","entire stack scored")
	if order == "Produce":
		check(s.winner == 1-seat and s.scores[1-seat] == 10,"no attack loses this round")
	elif autonomous:
		print("SCORE ",s.scores," control ",r.control(site))
		check(s.winner == -1 and s.scores[1-seat] == 9 and r.control(site) != 1-seat,"attack denies match point")
	else:
		check(s.winner == -1 and s.scores[1-seat] == 9 and r.control(site) == seat,"attack buys another round")

func check_rescue() -> void:
	var search := preload("res://map/ai_search.gd").new()
	search.start(position(0,false),false)
	search.tasks.clear()
	for b in search.report: b.samples = 3
	var losing: Dictionary = search.report[0]
	var surviving: Dictionary = search.report[1]
	losing.quick_losses = 3
	search._refine()
	check(search.tasks.size() == 3 * search.report.size(),"one extra matched block for every action")
	for b in search.report: check(b.rescue == 3,"uniform rescue allocation")
	check(search._better(surviving,losing),"survival breaks zero ties")
	losing.estimate = 0.01
	check(search._better(losing,surviving),"a win chance outranks survival")
	var safe := position(0,false)
	safe.state.scores[1] = 0
	search.start(safe,false)
	check(search._rescue_worlds.is_empty() and search._planning_tie == 0,"no carryover outside scoring threat")

func _initialize() -> void:
	check_rescue()
	for seat in 2:
		for twin in [false,true]:
			control(seat,twin,"Produce",Rules.BASES[seat])
			for site in [0,2]: control(seat,twin,"Mobilize",site)
		var ai := AI.new("hard")
		ai.use_tree = "--tree" in OS.get_cmdline_user_args()
		var chosen := ai.plan_order(position(seat,false))
		var report := ai.last_report.duplicate(true)
		check(ai.plan_order(position(seat,true)) == chosen and ai.last_report == report,"hidden order and supply invariance")
		var rows := []
		var total_wins := 0
		for b in report:
			if ai.use_tree:
				check(b.invalid == 0 and b.samples >= 3 and b.has("tree_depth"),"legal tree exploration")
			else:
				check(b.invalid == 0 and b.screen_samples == 3 + b.rescue and b.rescue == report[0].rescue,"valid paired screen")
			total_wins += b.wins
			rows.append([b.action,b.wins,b.samples,b.get("quick_losses",-1),b.deep_wins,b.deep,b.get("deep_quick_losses",-1)])
		print("COMEBACK ",JSON.stringify({"seat":seat,"chosen":chosen,"zero_wins_everywhere":total_wins==0,"columns":["action","wins","trials","immediate_losses","deep_wins","deep_trials","deep_immediate_losses"],"rows":rows}))
		check(chosen.action == "Mobilize" and chosen.at in [0,2],"must contest a reachable field at 0-7")
		if chosen.action == "Mobilize" and chosen.at in [0,2]:
			control(seat,false,chosen.action,chosen.at,true)
	if failures == 0: print("PASS comeback, viable counterattack and hidden twins on both seats")
	quit(int(failures > 0))
