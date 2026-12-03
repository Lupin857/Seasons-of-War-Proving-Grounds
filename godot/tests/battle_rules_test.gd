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
	print("Battle rules checks: ",failures," failure(s)")
	quit(failures)
