extends SceneTree
## A synthetic late Shop race. A visible future purchase wins only if the
## shopper keeps the last Water through a Production order. No deck peeking.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Policy = preload("res://map/ai_policy.gd")
const Search = preload("res://map/ai_search.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok: return
	printerr("FAIL saving ",label)
	failures += 1

func _position(seat: int) -> Rules:
	var r := Rules.new(10,1849,false)
	var s := r.state
	var other := 1-seat
	s.round_number = 9
	s.scores = [9,9]
	s.first = seat
	s.active = seat
	s.board.fields.reverse()
	s.players[seat].water = 1
	s.players[seat].units[0].at = 0
	s.players[other].units[0].at = 1
	s.players[other].units[1].at = 2
	s.players[other].arm = 2
	check(s.board.fields[2].name == "Pipe Spigot" and r.control(2) == other,"rival holds Spigot")
	# Artificial exhaustion isolates saving from draw luck. Account for every
	# removed copy in the viewer's own discard, including cheap row refills.
	var m := s.market
	var spent: Array = s.players[seat].discard
	for tier in [0,1]:
		spent.append_array(m.unit_decks[tier])
		m.unit_decks[tier].clear()
	var pool: Array = m.row + m.stock
	m.row = ["War Drums","Zweihander","Heirloom Blade","Altar of Sublimation"]
	for title in m.row:
		check(title in pool,"physical copy " + title)
		pool.erase(title)
	m.stock.clear()
	for title in pool:
		if s.cards[title].cost <= 1: spent.append(title)
		else: m.stock.append(title)
	# The rival covers the entire stack. After clearing its home orders
	# it resolves the cover and the viewer gets Shop, Produce, Shop, attack.
	var home: int = Rules.BASES[other]
	for i in 4:
		check(r.place_order(seat,["Mobilize","Shop","Produce","Shop"][i],2),"place stack")
		check(r.place_order(other,["Shop","Shop","Produce","Produce"][i],2 if i == 3 else home),"place cover")
	for at in [home,home,home,2]:
		check(s.active == other and r.reveal(at),"rival prefix")
		if s.phase == "shop": r.finish_order()
	check(s.active == seat and r.reveal(2) and m.fallback,"first fallback")
	check(r.draw_units(seat,3) and r.draw_units(seat,3),"initial draws")
	check(r.shop_price("War Drums") == 1 and r.shop_price("Zweihander") == 2,"public prices")
	check(Search.choices(r) == [["buy",r.shop_offers().find("War Drums"),-1],["pass"]],"only spend or save")
	return r

func _battle(r: Rules, actor: AI = null) -> void:
	var bot := Policy.new()
	var seat := r.state.active
	var decks := [[],[]]
	decks[1-seat] = bot.formation(r,1-seat)
	decks[seat] = actor.formation(r,seat) if actor != null else bot.formation(r,seat)
	if actor != null: _report(actor,seat,"formation",["formation",decks[seat]])
	check(decks[1-seat].size() == 1 and decks[1-seat][0].arm == 2,"commit public Might")
	var playback := r.enter_battle(decks,false)
	r.finish_battle(playback.battle)

func _won(r: Rules, seat: int) -> bool:
	var s := r.state
	return s.phase == "score" and s.winner == seat and s.scores[seat] == 11 and s.scores[1-seat] == 10

func _control(seat: int, line: String) -> void:
	var r := _position(seat)
	var s := r.state
	if line == "spend": check(r.buy(r.shop_offers().find("War Drums")),"early gear")
	r.finish_order()
	check(r.reveal(2) and s.phase == "resolve","produce")
	check(s.players[seat].water == (1 if line == "spend" else 2),"bank after Produce")
	check(r.reveal(2) and s.market.fallback,"second fallback")
	check(r.draw_units(seat,3) and r.draw_units(seat,3),"second draws")
	var slot := r.shop_offers().find("Zweihander")
	check(slot >= 0 and r.can_start_purchase(seat,slot) == (line != "spend"),"later affordability")
	if line == "spend": check(Search.choices(r) == [["pass"]],"no refund or replacement")
	if line == "save": check(r.buy(slot),"late winning gear")
	r.finish_order()
	check(r.reveal(2) and r.move(r.origins(seat,2).map(func(u): return u.id)),"attack with Drifter")
	if s.phase == "formation": _battle(r)
	print("SAVING control seat ",seat," line ",line," scores ",s.scores)
	check(_won(r,seat if line == "save" else 1-seat),"control " + line)

func _report(ai: AI, seat: int, stage: String, action: Array) -> void:
	if ai.last_report.size() < 2: return
	var branches := []
	var spent := 0
	var reserve := 0
	for row in ai.last_report:
		spent += row.samples
		reserve += row.get("tree_reserve",0)
		branches.append([row.action,row.wins,row.samples,row.unresolved,row.get("tree_depth",0),row.get("tree_reserve",0)])
	if ai.use_tree:
		var initial: int = ai.last_report[0].tree_budget
		check(spent == initial + reserve and reserve <= initial,"one bounded reserve")
		if ai.budget_multiplier == 4: check(reserve == 0,"maximum budget respected")
	print("SAVING choice seat ",seat," budget ",ai.budget_multiplier," stage ",stage," chose ",action," branches ",branches.size()," action/wins/trials/unresolved/depth/reserve ",branches)

func _play(seat: int, tree: bool, budget: int) -> void:
	var r := _position(seat)
	var s := r.state
	var ai := AI.new("hard")
	ai.use_tree = tree
	ai.budget_multiplier = budget
	var path := []
	var purchases := []
	var start := Time.get_ticks_usec()
	for step in 18:
		if s.phase == "score": break
		check(s.active == seat,"no unscripted rival decision")
		if s.phase == "formation":
			_battle(r,ai)
			continue
		var offers := r.shop_offers()
		var stage := s.phase + (" draw " + str(s.market.draws) if s.phase == "shop" else "")
		var action := ai.resolve_action(r)
		_report(ai,seat,stage,action)
		if action.is_empty():
			check(false,"no legal choice")
			break
		path.append(action)
		if action[0] == "buy": purchases.append(offers[action[1]])
		if step == 0:
			var branches := []
			for row in ai.last_report:
				check(row.invalid == 0 and row.samples > 0 and row.unresolved == 0,"terminal root samples")
				branches.append([row.action,row.wins,row.samples,row.unresolved])
			print("SAVING seat ",seat," tree ",tree," action/wins/trials/unresolved ",branches)
			check(ai.last_report.any(func(row): return row.action == ["pass"] and row.wins > 0),"discover a winning saving line before choosing")
			check(action == ["pass"],"save first Water")
	print("SAVING path ",path," purchases ",purchases," winner ",s.winner," scores ",s.scores," usec ",Time.get_ticks_usec()-start)
	check(purchases == ["Zweihander"] and _won(r,seat),"find the winning purchase and attack")

func _initialize() -> void:
	var budget := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--budget="):
			if arg not in ["--budget=1","--budget=2","--budget=4"]:
				printerr("FAIL saving budget must be 1, 2 or 4")
				quit(1)
				return
			budget = arg.trim_prefix("--budget=").to_int()
	for seat in 2:
		for line in ["spend","save","skip"]: _control(seat,line)
		_play(seat,"--tree" in OS.get_cmdline_user_args(),budget)
	if failures == 0: print("PASS saving through Produce and the second Shop in both seats")
	quit(int(failures > 0))
