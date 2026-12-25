extends SceneTree
const Rules = preload("res://map_rules.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + label)

func _initialize() -> void:
	for seed_value in range(1,17):
		var game := Rules.new(10,seed_value)
		var s := game.state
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
		check(not game.pick_draft(0,0) and s.phase=="planning" and s.round_number==1,"Planning starts once")
		for seat in 2:
			var roster := game.at(seat,Rules.BASES[seat]).map(func(unit): return unit.name)
			check(roster==expected[seat] and s.players[seat].water==2, "Two free picks without purchase triggers")
		s.players[0].water=0
		s.phase="score"
		check(game.next_round() and s.players[0].water==0 and s.players[1].water==2,"No income or reset")
	if failures==0: print("PASS: 16 opening decks, draft and carryover")
	quit(failures)
