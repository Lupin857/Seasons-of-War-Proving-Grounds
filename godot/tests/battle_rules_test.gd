extends SceneTree

# These browser cases distinguish simultaneous attacks from alternating turns,
# and spell timing from the placement of reinforcements.
const Battle = preload("res://battle_rules.gd")
const Shop = preload("res://shop_rules.gd")
var failures := 0

func check(ok: bool, message: String):
	if not ok:
		push_error(message)
		failures += 1

# Use the legacy catalog here. In particular War Banner is a positional
# power bonus, whereas its Map counterpart triggers on Reveal.
func _survival(cards: Dictionary, army: Array, enemy: String, source: String, tent := false):
	var game := {"first":0,"round":1,"raid":false,"players":[{"caravan":{}},{"caravan":{}}]}
	if tent: game.players[0].caravan["Infirmary Tent"] = 1
	var decks := [[{"name":"Second Wind"}]+army,[{"name":enemy}]]
	for capture in [true,false]:
		var rules := Battle.new()
		rules.capture_frames = capture
		var fight := rules.resolve(game,decks,cards)
		var front: Dictionary = rules.units_by_id[1]
		var side: Dictionary = rules.sides[0]
		var saved := source in ["Field Medic","Infirmary Tent","Second Wind"]
		check(fight.winner == 0 and fight.left == [army.size(),0],source + " preserves the whole army")
		check(front.dmg == 0 and front.wind == int(not saved),source + " clears damage and spends Wind only on a save")
		check(side.infirmary == (tent and source != "Infirmary Tent"),source + " consumes only the applicable Infirmary charge")
		if saved:
			check(side.charge == null and not side.deck.is_empty() and side.deck.back().uid == 1,source + " returns the charger to the bottom")
		else:
			check(side.charge != null and side.charge.uid == 1,source + " keeps the charger in play")
		if not capture:
			check(fight.frames.is_empty(),"No playback during headless resolution")
			continue
		var saves: Array = fight.frames.filter(func(frame): return frame.moves.any(func(m):
			return m.kind == "save" and m.uid == 1 and m.from == "charge" and m.to == "deck_bottom"))
		check(saves.size() == int(saved),source + " has the expected save count")
		if saved and not saves.is_empty():
			check(saves[0].notes.any(func(n): return n.source == source and 1 in n.targets),source + " owns the save")
		check(fight.frames.any(func(f): return f.kind == "Lethal") == (enemy == "Executioner" and source != "Shield"),source + " resolves Lethal before healing")
		check(fight.frames.any(func(f): return f.kind == "Survival heals") == (source == "Brawler"),source + " heals only surviving damage")
		if source == "Infirmary Tent":
			check(fight.frames.any(func(f): return f.kind == "Fight" and f.snap[0].charge.pow == 3),"War Banner boosts the unit immediately ahead")
			check(fight.frames.back().snap[0].deck.back().pow == 1,"A saved unit loses the Banner bonus when moved behind it")

func _initialize():
	var shop = Shop.new()
	shop.setup(false,false,73)
	var rules = Battle.new()
	var game = {"first":0,"round":1,"raid":false,"players":[{"caravan":{}},{"caravan":{}}]}
	var same = [[{"name":"Drifter"}],[{"name":"Drifter"}]]
	var fight = rules.resolve(game,same,shop.cards)
	check(fight.winner==-1 and fight.left==[0,0],"Matching attacks land simultaneously")
	check(fight.frames.front().snap[0].deck.size()==1,"Playback preserves earlier armies")
	var shields = [[{"name":"Divine Shield"},{"name":"Drifter"}],[{"name":"Drifter"}]]
	var immutable = shields.duplicate(true)
	fight = rules.resolve(game,shields,shop.cards)
	check(fight.winner==0 and fight.left==[1,0],"The front miracle shields the vanguard")
	check(shields==immutable,"Battle leaves the submitted formations intact")
	var clash: Dictionary = fight.frames.filter(func(f): return f.label.ends_with(" · Fight")).front()
	check(clash.notes.size()==1 and clash.notes[0].kind=="shield" and clash.notes[0].uid==1,
		"The blocking Shield has a separate ability note and ordinary attacks have none")
	check(clash.events.any(func(e): return e.kind=="shield" and e.from_uid==2 and e.to_uid==1 and e.value==1),
		"The blocked attack records its source, target, and prevented damage")
	game.players[0].caravan["Ballistae Wagon"] = 1
	game.raid = true
	game.raid_attacker = 1
	check(rules.resolve(game,same,shop.cards).winner==-1,"Raid defenders cannot fire Ballistae Wagon")
	game.raid_attacker = 0
	check(rules.resolve(game,same,shop.cards).winner==0,"Raid attackers can fire Ballistae Wagon")
	game.players[0].caravan.clear()
	game.raid = false
	var formations = [[{"name":"Recruiter"},{"name":"Second Wind"},{"name":"Drifter"}],[{"name":"Pipewalker","copies":3}]]
	fight = rules.resolve(game,formations,shop.cards)
	var charges = fight.frames.filter(func(f): return f.label.contains("Charge abilities & battle miracles"))
	check(not charges.is_empty() and charges[0].snap[0].charge.sw==1,"The spell revealed by charging resolves before arriving Drifters cover it")
	var observed_moves: Array = []
	for frame in fight.frames: observed_moves.append_array(frame.get("moves",[]))
	check(observed_moves.any(func(move): return move.kind=="charge" and move.from=="deck" and move.to=="charge"),
		"Playback receives a typed charge from the engine")
	check(observed_moves.any(func(move): return move.kind=="arrive" and move.from=="new" and move.to=="deck"),
		"Recruiter's actual new card IDs are recorded")
	check(observed_moves.any(func(move): return move.kind=="defeat" and move.to=="grave"),
		"Playback receives typed casualties in pile order")
	var sailors := [[{"name":"Sand Sailor"},{"name":"Drifter"}],[{"name":"Drifter"}]]
	var sailed := rules.resolve(game,sailors,shop.cards)
	check(sailed.frames.any(func(frame): return frame.get("moves",[]).any(func(move):
		return move.kind=="back" and move.from=="deck" and move.to=="deck_bottom")),
		"Sand Sailor records a physical tuck even though its zone is still deck")
	_survival(shop.cards,[{"name":"Brawler"}],"Drifter","Brawler")
	_survival(shop.cards,[{"name":"Brawler","sh":1}],"Executioner","Shield")
	_survival(shop.cards,[{"name":"Brawler"}],"Executioner","Second Wind")
	_survival(shop.cards,[{"name":"Drifter"},{"name":"Field Medic"}],"Drifter","Field Medic",true)
	_survival(shop.cards,[{"name":"Drifter"},{"name":"Drifter","gear":"War Banner"}],"Executioner","Infirmary Tent",true)
	print("Battle rules checks: ",failures," failure(s)")
	quit(failures)
