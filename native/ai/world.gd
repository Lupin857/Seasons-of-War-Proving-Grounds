extends "res://tests/map_ai_tree_guard_test.gd"
## Only publish a viewer projection and the sampled answer to the offline test.
const Gear = preload("res://map/equipment.gd")
var titles := []
var data := PackedStringArray()

func put(value: int) -> void:
	data.append(str(value))

func names(cards: Array) -> void:
	put(cards.size())
	for card in cards: put(titles.find(card))

func orders(pool: Dictionary) -> void:
	for action in Rules.ACTIONS: put(pool.get(action,0))

func enrich(source: Rules, seat: int) -> void:
	var s := source.state
	var rival := 1-seat
	var player: Dictionary = s.players[rival]
	var gear := []
	for name in titles:
		if s.cards[name].kind == "gear" and name in s.market.stock:
			gear.append(name)
			s.market.stock.erase(name)
			if gear.size() == 4: break
	player.gear = gear.slice(0,2)
	s.seen_gear[rival] = [gear[0]]
	player.units[0].gear = gear[2]
	s.sightings[rival].append({"token":true,"places":[2],"faces":[{"name":"Drifter","items":[gear[2]]}]})
	var fighter: Dictionary = player.units[2] if player.units[2].name == "Slinger" else player.units[3]
	fighter.gear = gear[3]
	s.sightings[rival].append({"places":[2,Rules.BASES[rival]],"faces":[{"name":"Slinger","items":[gear[3]]}]})
	player.recover.append({"id":s.board.next_id+1,"at":2,"name":s.market.unit_decks[1].pop_front(),"gear":""})
	s.board.next_id += 1
	player.discard.append(s.market.unit_decks[2].pop_front())

func observation(s, seat: int) -> void:
	var rival := 1-seat
	var p: Dictionary = s.players[rival]
	put(seat)
	put(s.active)
	put(int(s.phase == "score"))
	for field in s.board.fields: put(int(field.name == "Namak River"))
	for deck in s.market.unit_decks: put(deck.size())
	names(s.market.row)
	names(s.draft)
	names(s.market.hand if seat == s.active else [])
	names(s.market.fence_offers if seat == s.active else [])
	var own: Dictionary = s.players[seat]
	var owned: Array = own.support + own.gear + own.discard
	for unit in own.units + own.recover:
		owned.append(unit.name)
		owned.append_array(Gear.items(unit))
	names(owned)
	names(p.support)
	names(s.seen_gear[rival])
	put(p.gear.size())
	orders(s.unrevealed_orders[rival])
	for zone in ["units","recover"]:
		put(p[zone].size())
		for back in p[zone]:
			put(back.id)
			put(back.at)
			put(int(back.name == "Drifter"))
	put(s.sightings[rival].size())
	for group in s.sightings[rival]:
		put(int(group.get("token",false)))
		put(group.places.size())
		for at in group.places: put(at)
		put(group.faces.size())
		for face in group.faces:
			put(titles.find(face.name))
			names(face.items)
	for stack in s.board.stacks:
		put(stack.size())
		for token in stack: put(Rules.ACTIONS.find(token.action) if token.seat == seat else -1)

func answer(s, seat: int) -> void:
	var p: Dictionary = s.players[1-seat]
	put(s.active)
	put(s.rng.state)
	for deck in s.market.unit_decks: names(deck)
	names(s.market.stock)
	names(p.gear)
	names(p.discard)
	orders(p.orders)
	for zone in ["units","recover"]:
		put(p[zone].size())
		for unit in p[zone]:
			put(unit.id)
			put(unit.at)
			put(titles.find(unit.name))
			names(Gear.items(unit))
	for stack in s.board.stacks:
		put(stack.size())
		for token in stack: put(Rules.ACTIONS.find(token.action))

func _initialize() -> void:
	var out := FileAccess.open(ProjectSettings.globalize_path("res://../.playtest/native-map/world.trace"),FileAccess.WRITE)
	if out == null:
		quit(1)
		return
	titles = Rules.new(10,42,false).state.cards.keys()
	var count := 0
	for seat in 2:
		for phase in ["planning","shop","score"]:
			for enhanced in [false,true]:
				for key in [1,1009,88213,9123891,4294967297]:
					var previous := ""
					for twin in [false,true]:
						var game := position(seat,phase,twin)
						if enhanced: enrich(game,seat)
						var before := snapshot(game)
						data.clear()
						put(key)
						observation(game.state,seat)
						answer(World.sample(game.state,key,seat),seat)
						check(before == snapshot(game),"sampling changed game")
						var record := " ".join(data)
						if twin: check(previous == record,"secret-swapped twins")
						previous = record
						out.store_line(record)
						count += 1
	if failures == 0:
		out.store_line("END")
		print("PASS world oracle ",count)
	out.close()
	quit(int(failures > 0))
