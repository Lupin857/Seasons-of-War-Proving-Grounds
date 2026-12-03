extends RefCounted

const STANDARD_TARGET := 3
const RAID_TARGET := 8
const STANDARD_MAX_ROUNDS := 20

static func target(game: Dictionary) -> int:
	return RAID_TARGET if game.raid else clampi(int(game.get("target",STANDARD_TARGET)),3,5)

static func attacker(game: Dictionary) -> int:
	return (int(game.get("first_attacker",game.first)) + int(game.round) - 1 + int(game.get("bout",0))) % 2

static func totals(game: Dictionary) -> Array:
	var values: Array = game.get("scores",[0,0]).duplicate()
	if not game.raid:
		for seat in 2:
			if int(game.players[seat].caravan.get("Cathedral",0)) > 0:
				values[seat] += 1
	return values

static func finish(game: Dictionary, result: Dictionary, cards: Dictionary) -> void:
	if game.get("phase","") in ["battle","over"]: return
	var winner := int(result.winner)
	var scores: Array = game.get("scores",[0,0])
	game.scores = scores
	game.battle = result
	game.phase = "battle"
	game.winner = -1
	for seat in 2:
		var player: Dictionary = game.players[seat]
		for u in game.formations[seat]:
			var gains: Array = cards.get(u.name,{}).get("m",[])
			if gains.is_empty(): continue
			var copies := int(player.owned.get(u.name,1))
			if game.raid:
				var role := "Offense" if seat == attacker(game) else "Defense"
				copies = int(player.roster[role].get(u.name,copies))
			var level := clampi(copies + int(u.get("tr",0)),1,gains.size())
			var gain := int(gains[level-1])
			if u.name == "Arsonist":
				gain *= int(game.players[1-seat].caravan.get("Moisture Harvester",0))
			player.water += gain
	if game.raid:
		var side := attacker(game)
		var points: Array = game.get("raid_points",[0,0])
		points[side] = int(result.left[side]) if winner == side else 0
		game.raid_points = points
		if game.get("bout",0) == 0: return
		for seat in 2: scores[seat] += points[seat]
		if scores[0] != scores[1] and maxi(scores[0],scores[1]) >= target(game):
			game.winner = 0 if scores[0] > scores[1] else 1
			game.phase = "over"
		return
	if winner >= 0: scores[winner] += 1
	var total := totals(game)
	var leader := -1 if total[0] == total[1] else (0 if total[0] > total[1] else 1)
	if int(game.round) >= STANDARD_MAX_ROUNDS:
		game.winner = leader
		game.phase = "over"
	elif leader >= 0 and int(total[leader]) >= target(game):
		if int(game.players[leader].caravan.get("Cathedral",0)) == 0 or leader == winner:
			game.winner = leader
			game.phase = "over"

static func next_action(game: Dictionary) -> String:
	if game.get("phase","") == "over": return "new_game"
	if game.raid and int(game.get("bout",0)) == 0: return "counterattack"
	return "shop"

static func shop_order_winner(game: Dictionary) -> int:
	if not game.raid: return int(game.battle.winner)
	var scores: Array = game.scores
	if scores[0] == scores[1]: return -1
	# next_shop gives first purchase to the other player.
	return 0 if scores[0] > scores[1] else 1
