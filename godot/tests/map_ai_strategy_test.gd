extends SceneTree
## Held-out decision checks, no match runner. The control lines use Rules only.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL strategy ", message)

func _take(deck: Array, title: String) -> void:
	check(title in deck, "finite copy of " + title)
	deck.erase(title)

func _row(game: Rules) -> void:
	var market := game.state.market
	var pool := market.row + market.stock
	market.row = ["Wind Farm", "Pack Beasts", "Heirloom Blade", "Altar of Sublimation"]
	for title in market.row: _take(pool,title)
	market.stock = pool

func _position(seat: int, combat: bool, twin := false) -> Rules:
	var game := Rules.new(10, 113, false)
	var s := game.state
	var rival := 1-seat
	s.round_number = 7
	s.first = rival
	s.active = rival
	s.scores = [9,9]
	s.players[seat].units[0].at = 1
	s.players[rival].units[0].at = 2
	# Swap an unobserved same-tier face and reverse concealed supply.
	var private_face := "Slinger" if twin else "Sellsword"
	_take(s.market.unit_decks[0],private_face)
	game.add_unit(rival,private_face,Rules.BASES[rival])
	if combat:
		s.board.fields = [s.board.fields[1],s.board.fields[0],s.board.fields[2]]
		game.add_unit(seat,"Drifter",Rules.BASES[seat])
		_take(s.market.unit_decks[1],"Shieldbreaker")
		game.add_unit(rival,"Shieldbreaker",0)
		s.sightings[rival].append({"places":[0],"faces":[{"name":"Shieldbreaker","items":[]}]})
	else: _row(game)
	# Opposing Produce covers both own end orders until the rival finishes.
	var own := [["Mobilize" if combat else "Produce",0],["Shop",0],["Produce" if combat else "Mobilize",1],["Mobilize",1]]
	var theirs := [["Produce",Rules.BASES[rival]],["Shop",Rules.BASES[rival]],["Shop",Rules.BASES[rival]],["Produce",0]]
	for i in 4:
		check(game.place_order(rival,theirs[i][0],theirs[i][1]),"rival order")
		check(game.place_order(seat,own[i][0],own[i][1]),"own order")
	for i in 2:
		check(game.reveal(Rules.BASES[rival]) and s.phase == "shop","rival shop")
		game.finish_order()
		check(game.reveal(1),"own reveal")
		if s.phase == "move": game.finish_order()
	check(game.reveal(Rules.BASES[rival]) and game.reveal(0),"exhaust rival orders")
	check(s.active == seat and game.reveal(0) and s.market.fallback,"one fallback buy")
	if combat:
		game.finish_order()
		check(game.reveal(0) and s.phase == "move","last mobilization")
	else:
		check(game.draw_units(seat,3) and game.draw_units(seat,3),"expensive alternatives")
	if twin:
		for deck in s.market.unit_decks: deck.reverse()
		s.market.stock.reverse()
		s.rng.randi()
	return game

func _pack_line(game: Rules, seat: int, bought: bool) -> void:
	var s := game.state
	game.finish_order()
	check(game.reveal(0),"last Produce")
	if bought:
		check(s.phase == "produce_move","purchased movement")
		check(game.produce_shift(game.at(seat,Rules.BASES[seat]).front().id,0),"take open field")
		if s.phase == "produce_move": game.finish_order()
	check(s.phase == "score" and s.winner == (seat if bought else -1),"mobility wins, income alone ties")

func _battle_line(game: Rules, seat: int, expected: bool) -> void:
	var s := game.state
	if s.phase != "formation":
		check(false,"expected attack")
		return
	var decks := [[],[]]
	for side in 2:
		var bonus := game.battle_bonuses(side)
		for unit in s.battle.armies[side]:
			decks[side].append({"map_id":unit.id,"name":unit.name,"sh":0,"arm":bonus.arm if decks[side].is_empty() else 0})
	var result := game.enter_battle(decks)
	game.finish_battle(result.battle)
	check(s.phase == "score" and (s.winner == seat) == expected, "Ribs small force vs abandoned garrison")

func _examine(seat: int, combat: bool) -> void:
	var game := _position(seat,combat)
	var control := _position(seat,combat)
	var answer := []
	if combat:
		var all := game.origins(seat,0).map(func(u): return u.id)
		var pair := game.at(seat,Rules.BASES[seat]).map(func(u): return u.id)
		check(control.move(all),"full attack")
		_battle_line(control,seat,false)
		var proof := _position(seat,true)
		check(proof.move(pair),"reserve attack")
		_battle_line(proof,seat,true)
		answer = ["move",pair]
	else:
		check(control.buy(control.shop_offers().find("Wind Farm")),"income comparison")
		_pack_line(control,seat,false)
		var proof := _position(seat,false)
		var index := game.shop_offers().find("Pack Beasts")
		check(proof.buy(index),"mobility purchase")
		_pack_line(proof,seat,true)
		answer = ["buy",index,-1]
	var ai := AI.new("hard")
	var chosen := ai.resolve_action(game)
	var report := ai.last_report.duplicate(true)
	var twin := ai.resolve_action(_position(seat,combat,true))
	check(twin == chosen and report == ai.last_report,"private faces and draws changed evaluation")
	print("STRATEGY seat ",seat," combat ",combat," picked ",chosen," expected ",answer)
	check(chosen == answer,"missed forced match win " + str(answer))
	if chosen == answer:
		if combat: _battle_line(game,seat,true)
		else: _pack_line(game,seat,true)

func _initialize() -> void:
	for seat in 2:
		for combat in [false,true]: _examine(seat,combat)
	if failures == 0: print("PASS strategic opportunity costs and hidden twins")
	quit(int(failures > 0))
