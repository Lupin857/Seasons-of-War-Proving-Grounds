extends SceneTree
const Rules = preload("res://map_rules.gd")
const Search = preload("res://map/ai_search.gd")
const World = preload("res://map/ai_world.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + label)

func _effects() -> void:
	var game := Rules.new(10, 8)
	var s := game.state
	s.draft = ["Dew Collector", "Scrap Dealer", "Recruiter", "Pipewalker"]
	check(game.pick_draft(0,0) and s.players[0].water == 3, "Free Dew Collector produces once")
	check(game.pick_draft(1,0) and s.market.offer_source == "Scrap Dealer", "Scrap Dealer offers gear")
	check(not game.pick_draft(0,0) and not game.draw_units(1,1) and not game.sell(s.players[1].units[0].id), "No other actions while resolving")
	game.finish_order()
	check(s.phase == "shop" and s.active == 1 and s.draft.size() == 2, "Cannot skip the draft by finishing Shop")
	var preview := Rules.new(10, 8)
	preview.state = World.sample(s, 123)
	check(preview.state.board.fields == s.board.fields, "AI sees the same public battlefield deal")
	check(["buy",0,-1] in Search.choices(preview) and Search.apply(preview, ["buy",0,-1]), "AI can claim bonus gear")
	check(preview.state.phase == "draft" and s.players[1].gear.is_empty() and s.active == 1, "AI preview is isolated")
	check(game.buy(0) and s.players[1].gear.size() == 1 and s.players[1].water == 2, "Gear is free")
	s.market.unit_decks[0].push_front("Pipewalker")
	check(game.pick_draft(0,0) and s.market.offer_source == "Recruiter" and s.players[0].water == 3, "Recruiter itself is free")
	check(game.buy(0) and s.players[0].water == 2 and s.active == 0 and not s.deployment.is_empty(), "Pay only for the follow-up and resolve its own effect")
	if s.deployment.is_empty(): return
	for location in s.board.fields.size():
		check((location in s.deployment.options) == (game.location_name(location) != "Namak River"), "Pipewalker follows the dealt river restriction")
	var site: int = s.deployment.options[0]
	check(game.deploy_pipewalker(site) and s.phase == "draft" and s.active == 1 and game.control(site) == 0, "Deployment ends the chain")
	check(game.pick_draft(1,0) and s.draft.is_empty() and s.round_number == 0, "Final deployment precedes planning")
	check(not game.deploy_pipewalker(site), "Cannot take an occupied field")
	check(game.deploy_pipewalker(-1) and s.phase == "planning" and s.round_number == 1 and s.order.is_empty(), "Stay at Base ends the draft once")
	check(not game.deploy_pipewalker(-1) and not game.buy(0) and not game.skip_fence(), "Stale choices do nothing")

func _initialize() -> void:
	_effects()
	for seed_value in range(1,17):
		var game := Rules.new(10,seed_value)
		var s := game.state
		var dealt := s.board.fields.duplicate(true)
		var stock := Rules.new(10,seed_value,false).state.market.unit_decks[0] as Array
		check(s.phase == "draft" and s.draft == stock.slice(0,4), "Deal the top four")
		check(s.market.unit_decks[0] == stock.slice(4), "Each card leaves the deck once")
		check(not game.place_order(0,"Produce",3) and not game.pick_draft(1,0), "No premature order or wrong player")
		check(not game.pick_draft(0,-1) and not game.pick_draft(0,4),"Reject invalid choices")
		var expected := [[],[]]
		for i in 4:
			var index := seed_value%s.draft.size()
			var name: String = s.draft[index]
			check(s.cards[name].cost==1 and s.cards[name].kind=="unit","1-cost units only")
			expected[i%2].append(name)
			check(game.pick_draft(i%2,index),"Alternating draft")
			if not s.deployment.is_empty(): check(game.deploy_pipewalker(-1), "Stay at Base")
			if not s.market.fence_offers.is_empty(): check(game.skip_fence(), "Skip bonus offer")
		check(not game.pick_draft(0,0) and s.phase=="planning" and s.round_number==1,"Planning starts once")
		for seat in 2:
			var roster := game.at(seat,Rules.BASES[seat]).map(func(unit): return unit.name)
			check(roster==expected[seat] and s.players[seat].water==2+expected[seat].count("Dew Collector"), "Free picks with production")
		s.players[0].water=0
		s.phase="score"
		check(game.next_round() and s.players[0].water==0 and s.players[1].water==2+expected[1].count("Dew Collector"),"No income or reset")
		check(s.board.fields == dealt, "Draft and next round preserve the field deal")
	if failures==0: print("PASS: 16 opening decks, draft and carryover")
	quit(failures)
