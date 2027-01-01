extends SceneTree
## Independent guards for the experimental player. Never call the balance runner.
const AI = preload("res://map_ai.gd")
const Rules = preload("res://map_rules.gd")
const Search = preload("res://map/ai_search.gd")
const TreeSearch = preload("res://map/ai_tree.gd")
const World = preload("res://map/ai_world.gd")
var failures := 0
var deepest := 0

func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL tree guard ",message)

# Include the hidden truth here only to detect side effects in the original game.
func snapshot(r: Rules) -> PackedByteArray:
	var s := r.state
	var m := s.market
	return var_to_bytes([s.rng.state,s.phase,s.round_number,s.first,s.active,s.scores,s.winner,
		s.players,s.board.stacks,s.board.fields,s.board.next_id,s.order,s.unrevealed_orders,
		s.sightings,s.seen_gear,s.battle,s.draft,s.effect_log,s.deployment,s.pack_route,
		s.round_points,s.produce_moves,s.workshop_buys,s.note,m.row,m.hand,m.unit_decks,
		m.stock,m.draws,m.unit_buys,m.market_buys,m.fence_count,m.fence_offers,
		m.offer_source,m.pending_offers,m.fallback,m.workshop,s.cards,s.combat])

func position(seat: int, phase: String, twin: bool) -> Rules:
	var rival := 1-seat
	var game := Rules.new(10,72091,false)
	var s := game.state
	s.round_number = 5
	s.first = seat
	s.active = seat
	s.scores[seat] = 8
	s.scores[rival] = 9
	s.players[seat].units[0].at = 0
	s.players[rival].units[0].at = 2
	# Two ordinary backs, never substitute a visually distinct Drifter.
	var faces := ["Slinger","Drill Instructor"]
	if twin: faces.reverse()
	for i in 2:
		check(faces[i] in s.market.unit_decks[0],"ordinary unit in supply")
		s.market.unit_decks[0].erase(faces[i])
		game.add_unit(rival,faces[i],2 if i == 0 else Rules.BASES[rival])
	if phase == "score":
		s.phase = "score"
		s.active = rival
		check(game.first_chooser() == seat,"trailing actor even if inactive")
	else:
		var own := ["Mobilize","Produce","Produce","Shop"]
		var theirs := ["Produce","Mobilize","Produce","Shop"]
		if twin: theirs = ["Mobilize","Produce","Mobilize","Shop"]
		for i in (3 if phase == "planning" else 4):
			check(game.place_order(seat,own[i],1 if i == 0 else Rules.BASES[seat]),"own prefix")
			check(game.place_order(rival,theirs[i],2 if i < 3 else Rules.BASES[rival]),"rival prefix")
		if phase == "shop":
			check(game.reveal(Rules.BASES[seat]),"real shop")
			check(game.draw_units(seat,1) and game.draw_units(seat,2),"private draws")
		check(s.phase == phase and s.active == seat,"expected root")
	if twin:
		for deck in s.market.unit_decks: deck.reverse()
		s.market.stock.reverse()
		s.rng.randi()
	return game

func check_information_sets(seat: int) -> void:
	var tree := TreeSearch.new()
	tree.viewer = seat
	var game := position(seat,"shop",false)
	var other := position(seat,"shop",true)
	other.state.players[1-seat].units.reverse()
	var menu := Search.choices(game)
	var key := tree._key(game.state,menu)
	check(menu == Search.choices(other),"identical legal offer menus")
	check(key == tree._key(other.state,menu),"private facts and rival roster order cannot split a node")
	# Even a menu with exactly the same purchase indexes can offer different units.
	var m := game.state.market
	var index: int = m.unit_decks[0].find_custom(func(face): return face != m.hand[0])
	check(index >= 0,"second offer available")
	if index < 0: return
	var first: String = m.hand[0]
	m.hand[0] = m.unit_decks[0][index]
	m.unit_decks[0][index] = first
	check(menu == Search.choices(game),"same cost retains purchase indexes")
	check(key != tree._key(game.state,menu),"private offer change must split our node")

func check_continuations(source: Rules, label: String) -> void:
	var game := Rules.new(10,1,false,World.sample(source.state,18013,source.state.active))
	var tree := TreeSearch.new()
	tree.game = game
	var before := snapshot(game)
	var menu := Search.choices(game,true)
	var seen := []
	var draws := {}
	check(not menu.is_empty(),label + " has choices")
	for seed_value in 512:
		tree.bot.begin_rollout(seed_value)
		var picked := tree._sample_continuation(menu)
		check(picked in menu,label + " only samples legal actions")
		if picked.is_empty(): return
		draws[picked[0]] = draws.get(picked[0],0) + 1
		if picked not in seen:
			seen.append(picked)
			# Dispatch the same seed through the real continuation hook.
			var expected := Rules.new(10,1,false,World.fork(game.state))
			tree.game = Rules.new(10,1,false,World.fork(game.state))
			tree._enabled = true
			tree.bot.begin_rollout(seed_value)
			if game.state.phase == "shop":
				# Replay every command of the unrestricted visit independently.
				var replay := TreeSearch.new()
				replay.game = expected
				replay.bot.begin_rollout(seed_value)
				check(replay._sample_continuation(menu) == picked,"first action replay")
				check(Search.apply(expected,picked),label + " reference dispatch")
				for step in 119:
					if expected.state.phase != "shop": break
					var next := replay._sample_continuation(Search.choices(expected,true))
					check(Search.apply(expected,next),"replay visit")
				check(tree._project_shop(false),label + " unrestricted visit")
			else:
				check(Search.apply(expected,picked),label + " reference dispatch")
				check(tree._resolve_turn(),label + " dispatch")
			check(snapshot(expected) == snapshot(tree.game),label + " command parity")
			tree.game = game
		tree.bot.begin_rollout(seed_value)
		tree.bot.rollout_index(1-game.state.active,7)
		check(tree._sample_continuation(menu) == picked,label + " independent rival stream")
	check(menu.size() == seen.size(),label + " reaches every legal choice")
	check(before == snapshot(game),label + " sampling cannot change the game")
	print("TREE_MENU ",label," seat ",game.state.active," reached ",seen.size(),"/",menu.size()," draws ",draws)

# Log actual commands rather than inferring a sale from net roster size.
class ShopLog extends Rules:
	var bought := false
	var sold := false
	var early := false
	var protected_slot := -1
	var sold_copy := false

	func buy(index: int, replace_id := -1) -> bool:
		if not super.buy(index,replace_id): return false
		bought = true
		return true

	func sell(unit_id: int, deck_cost := -1) -> bool:
		if not super.sell(unit_id,deck_cost): return false
		sold = true
		return true

	func sell_support(index: int, title: String) -> bool:
		if not super.sell_support(index,title): return false
		if index == protected_slot: sold_copy = true
		if index < protected_slot: protected_slot -= 1
		sold = true
		return true

	func finish_order() -> void:
		early = not state.market.ready()
		super.finish_order()

func check_projected_shop(source: Rules) -> void:
	var actor := source.state.active
	var tree := TreeSearch.new()
	tree._enabled = true
	# Reproduce the original 256-seed probe, then vary rows and sampled decks.
	# Drifters alone cannot be sold. Every sale is a resale.
	for sample_id in 9:
		var seed_value := 23911 if sample_id == 0 else 418669 + sample_id*7039
		var world := World.sample(source.state,seed_value,actor)
		world.players[actor].water = 3
		world.players[actor].support.clear()
		if sample_id:
			world.market.stock.append_array(world.market.row)
			world.market.row.clear()
			world.market.refill()
		var early := 0
		var purchases := 0
		var sales := 0
		var count := 256 if sample_id == 0 else 64
		for key in count:
			tree.bot.begin_rollout(key + sample_id*271)
			var visit := ShopLog.new(10,1,false,World.fork(world))
			tree.game = visit
			for step in 120:
				if visit.state.phase != "shop": break
				if not tree._resolve_turn():
					check(false,"projection rejected")
					return
			check(visit.state.phase == "resolve" and visit.state.active != actor,"visit stops before rival turn")
			check(not visit.sold or visit.bought,"unsellable opening roster")
			purchases += int(visit.bought)
			sales += int(visit.sold)
			early += int(visit.early)
		print("TREE_SHOP ",JSON.stringify({"seat":actor,"deal":sample_id,"visits":count,
			"early":early,"purchases":purchases,"resales":sales}))

func check_visit_boundaries(source: Rules) -> void:
	var actor := source.state.active
	var tree := TreeSearch.new()
	tree._enabled = true
	var world := World.sample(source.state,69551,actor)
	for variant in ["funding","fallback","bonus","workshop","fresh","duplicate"]:
		var financed := 0
		for key in 64:
			var visit := ShopLog.new(10,1,false,World.fork(world))
			var s := visit.state
			var p: Dictionary = s.players[actor]
			var m := s.market
			tree.game = visit
			tree.bot.begin_rollout(key)
			if variant == "fallback": m.open(true,0)
			if variant == "bonus":
				m.open(false,1)
				p.water = 3
			if variant == "workshop":
				m.open_workshop(1)
				s.produce_moves = 1
				p.water = 3
			var entry := tree._shop_entry(s)
			if variant in ["fresh","duplicate"]:
				p.support.clear()
				if variant == "duplicate":
					for i in Rules.CAP: p.support.append("Moisture Harvester")
				check(visit.draw_units(actor,1) and visit.draw_units(actor,1),"pre-buy draws")
				entry = tree._shop_entry(s)
				var action := ["buy",0,-1]
				if variant == "duplicate": action = ["buy",visit.shop_offers().find("Moisture Harvester"),1]
				p.water = visit.shop_price(m.offer_at(action[1]))
				tree._shop_track(entry,s,action)
				check(Search.apply(visit,action),"prefix purchase")
				if variant == "duplicate":
					visit.protected_slot = Rules.CAP - 1
					check(entry.supports == visit.protected_slot,"replacement shortens old support prefix")
			check(tree._project_shop(true,entry),"planned visit " + variant)
			if variant == "workshop":
				check(s.phase == "produce_move" and s.active == actor,"stop before Produce movement")
			else:
				check(s.phase == "resolve" and s.active != actor,"stop before rival")
			if variant == "fresh": check(not visit.sold,"protect prefix recruit")
			if variant == "duplicate": check(not visit.sold_copy,"keep new copy despite identical names")
			if variant in ["funding","fallback"] and visit.sold:
				check(visit.bought,"complete a purchase after selling")
				financed += 1
		if variant in ["funding","fallback"]: check(financed > 0,"exercise planned sale " + variant)

func check_funding(source: Rules) -> void:
	var seat := source.state.active
	var tree := TreeSearch.new()
	tree._enabled = true
	for bonus in [false,true]:
		var s := World.sample(source.state,831999,seat)
		var p: Dictionary = s.players[seat]
		var m := s.market
		m.open(true,0)
		m.draws = m.DRAW_COUNT
		m.stock.append_array(m.row)
		m.row.clear()
		var title := "Altar of Sublimation" if bonus else "War Drums"
		m.stock.erase(title)
		m.row.append(title)
		for i in (2 if bonus else 1):
			s.board.add_unit(seat,m.unit_decks[0].pop_front(),Rules.BASES[seat])
		if bonus:
			p.support = ["The Bazaar"]
			m.stock.erase("The Bazaar")
		var via_support := 0
		var via_unit := 0
		var funded := 0
		for seed_value in 96:
			tree.bot.begin_rollout(seed_value)
			var visit := ShopLog.new(10,1,false,World.fork(s))
			tree.game = visit
			var before := snapshot(visit)
			var entry := tree._shop_entry(visit.state)
			var menu := tree._search_choices(visit)
			var plan := {"remaining":1,"slot":-1,"hand":0,"funding":[]}
			var action := tree._planned_shop_action(entry,plan)
			check(snapshot(visit) == before,"funding probe isolated")
			check(action in menu,"funding opens with legal action")
			if action not in menu: return
			for step in 5:
				tree._shop_track(entry,visit.state,action)
				check(Search.apply(visit,action),"funding action")
				if action[0] == "buy" or action[0] == "pass": break
				action = tree._planned_shop_action(entry,plan)
				if action.is_empty():
					check(false,"funding sequence interrupted")
					return
			var after: Dictionary = visit.state.players[seat]
			if title not in after.support and title not in after.gear: continue
			funded += 1
			if bonus:
				check("The Bazaar" in after.support and after.water == 0,"two triggered sales fund four water")
			elif after.support.is_empty(): via_support += 1
			else: via_unit += 1
		check(funded > 0,"expensive target reachable")
		if not bonus: check(via_unit > 0 and via_support > 0,"both sources of financing")
		print("FUNDING seat ",seat," bonus ",bonus," bought ",funded," unit ",via_unit," support ",via_support)

func check_shop_access(seat: int) -> void:
	var game := Rules.new(10,72091,false)
	var s := game.state
	s.active = seat
	s.first = seat
	s.players[seat].water = 0
	s.players[seat].support = ["Moisture Harvester"]
	check_continuations(game,"zero-water planning")
	for action in ["Mobilize","Produce","Produce","Shop"]:
		for actor in [seat,1-seat]:
			check(game.place_order(actor,action,actor if action == "Mobilize" else Rules.BASES[actor]),"shop access prefix")
	check(game.reveal(Rules.BASES[seat]),"own Shop exposed")
	check_projected_shop(game)
	check_visit_boundaries(game)
	check_funding(game)
	for tier in [1,2]:
		check(["pass"] not in Search.choices(game),"incumbent menu frozen")
		var tree := TreeSearch.new()
		tree.start(game,false)
		check(tree.report.any(func(item): return item.action == ["pass"]),"can finish before drawing")
		check_continuations(game,"early pass %d" % s.market.draws)
		check(game.draw_units(seat,tier),"complete draw")
	var menu := Search.choices(game)
	check(["pass"] in menu and ["sell_support",0,"Moisture Harvester"] in menu,"pass and funding sale available")
	check_continuations(game,"sale or pass")
	s.players[seat].water = 5
	for i in 3:
		game.add_unit(seat,s.market.unit_decks[0].pop_front(),Rules.BASES[seat])
	check_continuations(game,"purchase and replacement")
	check(game.buy(0,game.at(seat,Rules.BASES[seat])[0].id),"buy into full base")
	if not s.deployment.is_empty(): check(game.deploy_pipewalker(-1),"decline deployment")
	check_continuations(game,"post-purchase choices")

func check_first_visit(seat: int) -> void:
	# One coherent projection on discovery. Re-observing the same offers
	# (even with a different hidden deal) must start growing real edges.
	var tree := TreeSearch.new()
	tree.viewer = seat
	tree._enabled = true
	var root := {"children":{}}
	for i in 2:
		tree.game = position(seat,"shop",i == 1)
		tree.bot.begin_rollout(148)
		tree._trace = [root]
		tree._extend = true
		tree._prefix({"invalid":0}, {})
		check(not tree._invalid and not tree._extend,"complete first Shop projection")
		check(root.children.size() == 1,"one visible Shop node")
		check(tree._trace.size() == 1+i,"next visit searches a real choice")
		check(tree.game.state.phase != "shop" or tree.game.state.active != seat,"projection ends at visit boundary")

func _run() -> void:
	for seat in 2:
		check_first_visit(seat)
		check_shop_access(seat)
		check_information_sets(seat)
		for phase in ["planning","shop","score"]:
			var ai := AI.new("hard")
			ai.use_tree = true
			var expected := []
			var ledger := []
			for attempt in 3:
				var game := position(seat,phase,attempt == 1)
				var before := snapshot(game)
				var menu := Search.choices(game)
				check(menu.size() > 1,"nontrivial menu")
				# Compare an ordinary call, a hidden twin and a sliced live replay.
				if attempt == 2: await ai.think(game,self)
				var action := ai._choose(game)
				check(before == snapshot(game),"live state or RNG changed")
				check(action in menu,"legal root action")
				check(ai.last_report.size() == menu.size(),"complete root ledger")
				var seen := []
				for row in ai.last_report:
					check(row.action in menu and row.action not in seen,"unique legal candidate")
					seen.append(row.action)
					check(row.get("invalid",1) == 0,"valid search")
					check(row.samples > 0 and row.wins >= 0 and row.wins <= row.samples,"bounded observed wins")
					check(row.get("tree_steps",0) > 0,"tree search ran")
					deepest = maxi(deepest,row.get("tree_depth",0))
				if attempt == 0:
					expected = action.duplicate(true)
					ledger = ai.last_report.duplicate(true)
				else:
					check(action == expected and ai.last_report == ledger,"decision and branch statistics invariant on %s seat %d attempt %d" % [phase,seat,attempt])
				if action in menu: check(Search.apply(game,action),"accepted by live rules")
			print("TREE_GUARD ",phase," seat ",seat," action ",expected)
	check(deepest >= 2,"at least one linked continuation was searched")
	if failures == 0: print("PASS tree guards, six paired positions plus six sliced replays, max depth ",deepest)
	quit(int(failures > 0))

func _initialize() -> void:
	call_deferred("_run")
