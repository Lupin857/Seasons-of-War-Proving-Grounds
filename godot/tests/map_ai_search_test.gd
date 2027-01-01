extends SceneTree
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL " + label)
		failures += 1

func _run() -> void:
	var ai := AI.new()
	var draft := Rules.new(10,7,true)
	var start := Time.get_ticks_msec()
	await ai.think(draft, self)
	var pick := ai.pick_draft(draft)
	check(pick >= 0 and pick < 4 and draft.state.draft.size() == 4,"Legal draft recommendation without committing")
	print("Draft ms ",Time.get_ticks_msec()-start)
	var game := Rules.new(10,7,false)
	var s := game.state
	var initial := hash([s.rng.state,s.market.unit_decks,s.players,s.board.stacks,s.market.stock,s.board.next_id])
	start = Time.get_ticks_msec()
	var frames := Engine.get_process_frames()
	await ai.think(game,self)
	var order := ai.plan_order(game)
	print("Planning ms ",Time.get_ticks_msec()-start," frames ",Engine.get_process_frames()-frames)
	check(game.can_place_order(0,order.action,order.at),"Legal planning recommendation")
	check(initial == hash([s.rng.state,s.market.unit_decks,s.players,s.board.stacks,s.market.stock,s.board.next_id]),"Live match and RNG stay unchanged")
	check(ai.last_report.any(func(item): return item.terminal >= 1),"Search reaches scored victories")
	var first := ai.last_report.duplicate(true)
	for deck in s.market.unit_decks: deck.reverse()
	s.market.stock.reverse()
	ai.plan_order(game)
	check(first == ai.last_report,"Deck order cannot affect planning")
	game = Rules.new(10,7,false)
	s = game.state
	s.active = 1
	s.first = 1
	s.phase = "move"
	s.order = {"action":"Mobilize","at":1,"seat":1}
	s.scores = [9,9]
	for i in 2: game.add_unit(1,"Drill Instructor",0)
	s.players[1].units[0].at = 0
	var defender := game.add_unit(0,"Namaki Fishmonger",1)
	s.players[0].units[0].at = 2
	await ai.think(game,self)
	first = ai.last_report.duplicate(true)
	defender.name = "Slinger" # Same ordinary back. Drifters have distinct backs.
	await ai.think(game,self)
	check(ai.last_report == first,"Changing unseen defender cannot alter any evaluation")
	defender.name = "Namaki Fishmonger"
	ai.resolve(game)
	check(s.phase == "formation","Attack instead of conceding match")
	if s.phase == "formation":
		var result := game.enter_battle([ai.formation(game,0),ai.formation(game,1)])
		game.finish_battle(result.battle)
	check(s.winner == 1 and s.scores == [10,11],"Two-instructor final attack wins the match")
	game = Rules.new(10,7,false)
	s = game.state
	s.phase = "resolve"
	for at in [0,2]:
		s.board.stacks[at].append({"seat":0,"action":"Mobilize","at":at})
	s.board.stacks[1].append({"seat":1,"action":"Produce","at":1})
	ai.fast = true
	ai.reveal_at(game)
	first = ai.last_report.duplicate(true)
	s.board.stacks[1][0].action = "Shop"
	check(ai.reveal_at(game) in [0,2] and ai.last_report == first,"Resolution ignores hidden orders")
	game = Rules.new(10,7,false)
	s = game.state
	s.phase = "shop"
	s.order = {"action":"Shop","at":3,"seat":0}
	s.market.open(false,0)
	ai.resolve(game)
	check(s.market.draws == 1 and ai.last_report.size() == 3,"Compare all three draw prices")
	ai.resolve(game)
	ai.resolve(game)
	check(ai.last_report.any(func(item): return item.action[0] == "buy"),"Compare legal purchases")
	if failures == 0: print("PASS Map search, match isolation, privacy, draft, Shop, final attack")
	quit(int(failures != 0))
