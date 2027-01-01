extends SceneTree
const Evidence = preload("res://tests/map_ai_evidence.gd")

const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Policy = preload("res://map/ai_policy.gd")
const CROSSING := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ", message)
		failures += 1

func position(seat: int, swap: bool, planning := false) -> Rules:
	var game := Rules.new(10, 47, false)
	var s := game.state
	var rival := 1 - seat
	s.active = rival
	s.first = rival
	s.scores = [9, 9]
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map_catalog.json"))
	for field in catalog.fields:
		if field.name == "The Great Crossing": s.board.fields[CROSSING] = field
	for side in 2:
		var player: Dictionary = s.players[side]
		player.units.back().at = 1 + side
		player.water = 0
		player.support.append("Pack Beasts")
		if "Pack Beasts" in s.market.row: s.market.row.erase("Pack Beasts")
		else: s.market.stock.erase("Pack Beasts")
	s.market.refill()
	if planning:
		var orders := ["Shop","Produce","Shop","Mobilize"]
		if swap: orders.reverse()
		for i in 4:
			check(game.place_order(rival, orders[i], CROSSING),"Rival stack")
			if i < 3: check(game.place_order(seat, ["Produce","Shop","Mobilize"][i], CROSSING),"Own stack")
		return game
	# Once both rival Shops turn over, either remaining back can bring
	# the single opposing Drifter to the Crossing, even a Produce.
	var hidden := ["Produce", "Mobilize"]
	if swap: hidden.reverse()
	check(game.place_order(rival, hidden[0], CROSSING), "First rival back")
	check(game.place_order(seat, "Produce", Rules.BASES[seat]), "Keep Produce available")
	check(game.place_order(rival, hidden[1], CROSSING), "Second rival back")
	check(game.place_order(seat, "Shop", CROSSING), "Cover the opposing orders")
	for i in 2:
		check(game.place_order(rival, "Shop", Rules.BASES[rival]), "Place opposing Shop")
		check(game.place_order(seat, "Mobilize", 1), "Place center order")
	for i in 2:
		check(game.reveal(Rules.BASES[rival]) and s.phase == "shop", "Reveal opposing Shop")
		game.finish_order()
		check(game.reveal(1) and s.phase == "move", "Reveal center order")
		game.finish_order()
	check(s.active == seat and game.exposed(rival).is_empty(), "Rival is blocked")
	check(s.unrevealed_orders[rival].Shop == 0 and game.exposed(seat).size() == 2, "Two reveal choices")
	return game

# Compare the same two lines through the round scorer. Both seats try
# to reach the Crossing at the first opportunity and decline purchases.
func resolve_line(game: Rules, seat: int, reveal: int) -> void:
	var s := game.state
	var first := seat if reveal == Rules.BASES[seat] else 1 - seat
	check(game.reveal(reveal), "Commit reveal")
	check(game.exposed(1 - seat).is_empty() == (first == seat), "Only Produce keeps the cover")
	var policy := Policy.new()
	var battles := 0
	for step in 24:
		if s.phase == "score": break
		var reserve := game.at(s.active, Rules.BASES[s.active])
		match s.phase:
			"resolve":
				var sites := game.exposed(s.active)
				check(sites.size() == 1 and game.reveal(sites.front()), "Only one stack available")
			"produce_move":
				if reserve.is_empty(): game.finish_order()
				else: check(game.produce_shift(reserve.front().id, CROSSING), "Use Pack Beasts")
			"move":
				if reserve.is_empty(): game.finish_order()
				else: check(game.move([reserve.front().id]), "March into the Crossing")
			"formation":
				battles += 1
				check(s.battle.attacker == 1 - first, "Late arrival attacks the shielded defender")
				var result := game.enter_battle([policy.formation(game, 0), policy.formation(game, 1)])
				game.finish_battle(result.battle)
			"shop": game.finish_order()
			_:
				check(false, "Unexpected phase " + s.phase)
				return
	check(battles == 1 and game.control(CROSSING) == first, "Defender holds the Crossing")
	check(s.phase == "score" and s.winner == first, "First arrival wins through round scoring")

func _initialize() -> void:
	var tree := "--tree" in OS.get_cmdline_user_args()
	var strict := not tree or "--strict" in OS.get_cmdline_user_args()
	var misses := 0
	for seat in 2:
		var game := position(seat, false)
		var ai := AI.new("hard")
		ai.use_tree = tree
		var chosen := ai.reveal_at(game)
		var report := ai.last_report.duplicate(true)
		for b in report: print("Denial ", seat, " ", b.action, " ", b.wins, "/", b.samples)
		for budget in [1,2,4]:
			var planner := AI.new("hard")
			planner.use_tree = tree
			planner.budget_multiplier = budget
			var planned := position(seat,false,true)
			var start := Time.get_ticks_usec()
			var plan := planner.plan_order(planned)
			Evidence.emit("Tree cover" if tree else "Cover the rival stack",seat,planner,["plan",plan.action,plan.at],start)
			var baseline := planner.last_report.duplicate(true)
			print("Placement ",seat," budget ",budget," ",plan)
			check(plan == planner.plan_order(position(seat,true,true)) and planner.last_report == baseline,"Planning ignores hidden permutation")
			check(planned.place_order(seat,plan.action,plan.at),"Plan accepted through rules")
			var timing := position(seat,false)
			start = Time.get_ticks_usec()
			var reveal := planner.reveal_at(timing)
			Evidence.emit("Tree timing" if tree else "Keep the Crossing covered",seat,planner,["reveal",reveal],start)
			print("Timing ",seat," budget ",budget," ",reveal)
			check(timing.reveal(reveal),"Reveal accepted through rules")
			if tree:
				var ledger := planner.last_report.duplicate(true)
				check(planner.reveal_at(position(seat,true)) == reveal and ledger == planner.last_report,"Timing ignores hidden permutation at every budget")
				for rows in [baseline,ledger]:
					check(rows.size() >= 2 and rows.all(func(b): return b.get("tree_depth",0) > 0 and b.samples > 0 and b.terminal + b.unresolved == b.samples and b.invalid == 0),"legal, accounted tree search")
				var coverage := []
				for rows in [baseline,ledger]:
					var total := 0
					var unfinished := 0
					for b in rows:
						total += b.samples
						unfinished += b.unresolved
					coverage.append([rows.size(),total,unfinished])
				print("TREE_DENIAL ",JSON.stringify({"seat":seat,"budget":budget,"cover":plan.at == CROSSING,"timing":reveal == Rules.BASES[seat],"coverage":coverage}))
				misses += int(reveal != Rules.BASES[seat]) + int(plan.at != CROSSING)
			if strict:
				check(reveal == Rules.BASES[seat],"Keep covered at each budget")
				if tree or budget >= 2: check(plan.at == CROSSING,"Planning covers rival orders")
		if strict: check(chosen == Rules.BASES[seat], "Leave the rival covered and Produce first")
		check(ai.reveal_at(position(seat, true)) == chosen and ai.last_report == report,
			"Swapping the two rival backs cannot change search")
		for swap in [false, true]:
			resolve_line(position(seat, swap), seat, Rules.BASES[seat])
			resolve_line(position(seat, swap), seat, CROSSING)
	if failures == 0:
		if tree: print("PASS tree legal choices, control scoring and hidden-order invariance. Strategic misses out of 12: ",misses)
		else: print("PASS Hard reveal timing, real scoring and hidden-order invariance for both seats")
	quit(int(failures != 0))
