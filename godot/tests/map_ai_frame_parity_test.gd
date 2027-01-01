extends SceneTree

const Rules = preload("res://map_rules.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func play(seat: int, armies: Array, visible: bool) -> Array:
	var game := Rules.new(10, 391, false)
	var s := game.state
	s.phase = "move"
	s.active = seat
	s.order = {"action":"Mobilize","at":0,"seat":seat}
	var ids := []
	var decks := [[],[]]
	for side in 2:
		var owner := seat if side == 0 else 1-seat
		s.players[owner].support.append("Altar of Sublimation")
		for entry in armies[side]:
			var unit := game.add_unit(owner,entry[0],Rules.BASES[owner] if side == 0 else 0)
			if side == 0: ids.append(unit.id)
			unit.gear = entry[1]
			decks[owner].append({"map_id":unit.id,"name":unit.name,"gear":unit.gear,"arm":0,"sh":0})
	check(game.move(ids) and s.phase == "formation","staged combat")
	if s.phase != "formation": return []
	var playback := game.enter_battle(decks) if visible else game.enter_battle(decks,false)
	var result: Dictionary = playback.battle
	check(result.frames.is_empty() == (not visible),"only projected combat skips playback")
	game.finish_battle(result)
	result.erase("frames")
	return [playback,s.phase,s.winner,s.round_points,s.players,s.board.next_id,s.note,
		s.sightings,s.seen_gear,s.market.stock,s.market.row,s.rng.state]

func _initialize() -> void:
	var fixtures := [
		[[["Challenger","Dowser's Blessing"]],[["Challenger",""]]],
		[[["Sellsword","Heirloom Blade"],["Twin Drifters",""]],[["Shieldbreaker","Battle Axe"],["Fencer",""]]],
		[[["Arsonist",""],["Foolish Wanderer",""]],[["Namaki Interceptor",""],["Warden",""]]]
	]
	for seat in 2:
		for armies in fixtures:
			check(play(seat,armies,true) == play(seat,armies,false),"same outcome and scoring in both modes")
	# The fast per-slot path must preserve the entire materialized offer order.
	var m := Rules.new(10,12,false).state.market
	m.open(false,0)
	m.stock.clear()
	check(m.draw_pair(1) and m.draw_pair(2),"draw two pairs")
	for row_size in range(m.row.size(),-1,-1):
		m.row.resize(row_size)
		for override in [[],["Shieldbreaker","Sellsword"]]:
			m.fence_offers = override
			var offers := m.offers()
			check(not m.allows(-1) and not m.allows(offers.size()),"offer bounds")
			for i in offers.size():
				check(m.allows(i) and m.offer_at(i) == offers[i],"market slot ordering")
	if failures == 0: print("PASS: projected and recorded combat parity, market slot parity")
	quit(int(failures != 0))
