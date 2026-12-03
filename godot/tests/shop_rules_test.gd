extends SceneTree
## Run with godot --headless --path Oasis --script res://tests/shop_rules_test.gd

const Rules = preload("res://shop_rules.gd")
var failures := 0

func check(value: bool, description: String):
	if not value:
		push_error(description)
		failures += 1

func play(rules, kind, card = "", role = "") -> Dictionary:
	for a in rules.actions():
		if a.enabled and a.kind == kind and (card == "" or a.name == card) and (role == "" or a.get("role","") == role):
			return rules.act(a.id)
	return {"ok":false}

func sale_and_piles():
	var rules = Rules.new()
	rules.setup(false,false,42,false)
	var seat = rules.snapshot().turn
	var unit = rules.snapshot().offers[0].name
	var purchase = play(rules,"buy",unit)
	check(purchase.ok,"Affordable opening unit")
	check(rules.snapshot().offers.size() == 11,"Refills off leaves exactly one vacancy")
	check(play(rules,"pass").ok,"Rival can pass after purchase")
	var before = rules.snapshot().players[seat]
	check(before.bought == [unit] and before.deck.is_empty(),"New purchase on bought pile")
	check(play(rules,"sell",unit).ok,"Sale of unit bought this Shop")
	var after = rules.snapshot().players[seat]
	check(after.bought.is_empty() and after.deck.is_empty() and not after.owned.has(unit),"Sold unit leaves both physical piles")
	check(after.buys == before.buys and after.water == before.water+1,"Selling is a free action worth one Water")
	check(rules.snapshot().discard == [unit] and rules.snapshot().turn == seat,"Sale keeps active seat and populates discard")

func raid_moves():
	var rules = Rules.new()
	rules.setup(true,true,42)
	var seat = rules.snapshot().turn
	var unit = rules.snapshot().offers[0].name
	check(play(rules,"buy",unit,"Offense").ok,"Raid assigns a unit on purchase")
	play(rules,"pass")
	var p = rules.snapshot().players[seat]
	var moved = play(rules,"transfer",unit,"Offense")
	check(moved.ok and moved.dest == "Defense","Transfer moves from Offense to Defense")
	var after = rules.snapshot().players[seat]
	check(after.water == p.water and after.buys == p.buys and after.roster.Defense.has(unit),"Transfer is free and moves the complete stack")
	check(not play(rules,"transfer",unit).ok,"Only one transfer each Shop")
	check(not rules.snapshot().miracles,"Raid suppresses miracles")

func modules_and_saves():
	var rules = Rules.new()
	rules.setup(false,true,42,true,true)
	var names = rules.g.decks[0]+rules.g.decks[1]
	for o in rules.g.market:
		names += o.miracles
	check("Ambush" in names and "Mill" not in names and "Restock" not in names,"Battle miracles replace Mill and Restock")
	var copy = Rules.new()
	check(copy.load_state(JSON.parse_string(JSON.stringify(rules.save_state()))),"JSON save loads")
	for i in 12:
		var move = rules.ai_action()
		if move == "":
			break
		check(move == copy.ai_action(),"Save replay preserves next legal decision")
		check(rules.act(move).ok and copy.act(move).ok,"Both games accept recorded action")
	check(rules.snapshot() == copy.snapshot(),"Restored state agrees after replay")

func _initialize():
	sale_and_piles()
	raid_moves()
	modules_and_saves()
	if failures == 0:
		print("PASS: newly bought sale, piles, Raid transfer, modules and save replay")
	quit(failures)
