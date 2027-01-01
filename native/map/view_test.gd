extends SceneTree
## Test the projection boundary directly. Only report failing case numbers,
## never the private snapshot or the command that produced it.
const Client = preload("res://client.gd")
const View = preload("res://view.gd")
const State = preload("res://map/game_state.gd")
var client := Client.new()

func snapshot() -> PackedByteArray:
	var s := client.state
	var values := []
	for key in View.ROOT:
		if key not in ["memory","board","market","rng_state","result"]: values.append(s.get(key))
	values.append_array([s.sightings,s.seen_gear,s.unrevealed_orders,s.board.next_id,
		s.board.stacks,s.board.fields,s.rng.state,client.result])
	for key in View.MARKET: values.append(s.market.get(key))
	return var_to_bytes(values)

# Exercise the adapter separately from the session. Changing deck contents
# in this scratch mirror must not recompute permissions between snapshots.
func market_projection(packet: Dictionary) -> String:
	var scratch := State.new(10,28)
	var original := scratch.market
	var sample := packet.duplicate(true)
	sample.market.erase("offers_ready")
	if View.apply(scratch,sample) or not is_same(scratch.market,original): return "invalid first market"
	sample.market.offers_ready = false
	sample.market.sales_open = true
	sample.market.draw_allowed = [false,true,false]
	sample.market.unit_decks = [["A"],["B","C"],[]]
	sample.phase = "shop"
	sample.market.draws = 0
	if not View.apply(scratch,sample): return "first market"
	var market := scratch.market
	if market.ready() or not market.can_sell() or not market.can_draw(2): return "projected permissions"
	for cost in [-1,0,1,3,4]:
		if market.can_draw(cost): return "draw tier bounds"
	var deck: Array = market.unit_decks[1]
	deck.clear()
	sample.market.draw_allowed[1] = false
	if not market.can_draw(2) or market.can_draw(1): return "recomputed or aliased permissions"
	sample.market.unit_decks = [["A"],["B"],[]]
	sample.market.draw_allowed = [true,true,false]
	if not View.apply(scratch,sample) or not market.can_draw(1) or not market.can_draw(2): return "last singles"
	sample.market.draws = 2
	sample.market.offers_ready = true
	sample.market.sales_open = false
	sample.market.draw_allowed = [false,false,false]
	if not View.apply(scratch,sample) or not market.ready() or market.can_sell() or market.can_draw(1): return "market update"
	if not is_same(market,scratch.market) or not is_same(deck,market.unit_decks[1]): return "market identity"
	if not original.ready() or not original.can_sell(): return "reference market changed"
	return ""

func exercise() -> String:
	if not client.open(538733) or not client.apply(0,["draft",0]): return "setup"
	var data: Dictionary = client._decode(client._request(2))
	var error := market_projection(data)
	if not error.is_empty(): return error
	var mirror := client.state
	var board := mirror.board
	var market := mirror.market
	var deck: Array = mirror.market.unit_decks[2]
	var player: Dictionary = mirror.players[0]
	var roster: Array = player.units
	if roster.is_empty(): return "missing first pick"
	var unit: Dictionary = roster[0]
	var before := snapshot()
	var wrong := data.duplicate(true)
	wrong.players[0].water += 5
	wrong.players[0].units[0].at = 2
	var cases: Array = [null, [], {}, {"players":12}]
	for i in 23:
		var bad := wrong.duplicate(true)
		match i:
			0: bad.erase("rng_state")
			1: bad.players[1].orders = []
			2: bad.players[0].units[0].extra_gear = [3]
			3: bad.players[1].recover.append(bad.players[0].units[0])
			4: bad.memory[0][1] = [{"places":[2],"faces":[{"name":"Drifter","items":[false]}]}]
			5: bad.memory[2].pop_back()
			6: bad.board.stacks[4] = [{"seat":1,"action":"Shop","at":8}]
			7: bad.board.fields[1].erase("art")
			8: bad.market.unit_decks[2] = [null]
			9: bad.market.pending_offers = {}
			10: bad.market.fallback = 1
			11: bad.deployment = {"unit":bad.players[0].units[0].duplicate(),"options":[1]}
			12: bad.effect_log = [{"amount":1}]
			13: bad.round_points = [{"seat":0,"at":3,"points":1}]
			14: bad.scores = [0]
			15: bad.order = {"seat":1,"at":0,"action":"Shop","pack_home":1}
			16: bad.battle = {"armies":[[],[]]}
			17: bad.result = {"winner":0}
			18: bad.market.erase("sales_open")
			19: bad.market.sales_open = 1
			20: bad.market.offers_ready = "true"
			21: bad.market.draw_allowed.pop_back()
			22: bad.market.draw_allowed[1] = null
		if i == 11: bad.deployment.unit.id = 999
		cases.append(bad)
	# A valid battle shape with one corrupted snapshot field deep in playback.
	var encounter := wrong.duplicate(true)
	encounter.phase = "battle"
	var summon := {"id":-1,"name":"Drifter","gear":"","at":2}
	encounter.battle = {"at":2,"attacker":0,"attack_size":1,
		"armies":[[encounter.players[0].units[0]],[summon]],"bonuses":[{"arm":0,"sh":0},{"arm":0,"sh":0}]}
	var side := {"charge":null,"deck":[],"grave":[],"tail":[],"sil":0}
	var frame := {"label":"","kind":"","lines":[],"moves":[],"events":[],"notes":[],"snap":[side,side.duplicate(true)]}
	encounter.result = {"winner":-1,"reason":"","water":[0,0],"losses":[1,1],"left":[0,0],
		"defeated_gear":{},"discarded":{},"frames":[frame],"map_survivors":[[],[]]}
	if not View._valid(encounter): return "playback control"
	frame.snap[1].grave.append({"uid":1})
	cases.append(encounter)
	for i in cases.size():
		if View.apply(mirror,cases[i]): return "accepted %d" % i
		if before != snapshot(): return "partial write %d" % i
		if not is_same(board,mirror.board) or not is_same(deck,mirror.market.unit_decks[2]): return "board identity"
		if not is_same(player,mirror.players[0]) or not is_same(roster,player.units) or not is_same(unit,roster[0]): return "roster identity"
	if not client.refresh() or snapshot() != before or not is_same(unit,roster[0]): return "valid refresh"
	if not is_same(market,mirror.market): return "refresh replaced market"
	return ""

func _initialize() -> void:
	var failure := exercise()
	if not client.close(): failure += " release"
	if not failure.is_empty():
		printerr("FAIL native view validation ",failure)
		quit(1)
		return
	print("PASS native view validation")
	quit()
