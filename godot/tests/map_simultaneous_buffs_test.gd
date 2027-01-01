extends SceneTree

const Rules = preload("res://map_rules.gd")
const Combat = preload("res://map/battle_effects.gd")
var game := Rules.new(10, 42, false)
var failures := 0

func check(ok: bool, description: String) -> void:
	if not ok:
		printerr("FAIL: " + description)
		failures += 1

func duel(seat: int, a: Dictionary, b: Dictionary) -> Dictionary:
	var state := {"map_mode":true, "first":0, "round":1, "raid":false, "raid_attacker":0,
		"players":[{"caravan":{}},{"caravan":{}}], "labels":Rules.SEATS, "scores":[0,0],
		"phase":"battle", "battlefield":game.state.board.location_name(1)}
	var formations := [[a.merged({"map_id":1})], [b.merged({"map_id":2})]]
	if seat == 1: formations.reverse()
	return Combat.new().resolve(state, formations, game.state.combat)

func _initialize() -> void:
	for seat in 2:
		var tag := " (seat %d)" % seat
		var challenger := {"name":"Challenger"}
		var mirror := duel(seat, challenger, challenger)
		check(mirror.left == [0, 0], "Equal Challengers defeat one another" + tag)
		var unequal := duel(seat, challenger, {"name":"Challenger", "arm":1})
		check(unequal.left == [0, 0], "Both Challengers copy initial opposing Power" + tag)
		var repeated := duel(seat, {"name":"Challenger", "gear":"Dowser's Blessing"}, challenger)
		check(repeated.winner == seat, "Repeated Charges read the same opponent" + tag)
		var underdog := {"name":"Sump Underdog"}
		var strip := duel(seat, {"name":"Fencer", "arm":1}, underdog)
		check(strip.winner == 1 - seat, "Fencer removes existing Might before new Might arrives" + tag)
		var defeat := duel(seat, {"name":"Dread-Mount", "arm":1}, underdog)
		check(defeat.winner == seat, "Dread-Mount checks pre-buff Power" + tag)
	if not failures: print("PASS: Simultaneous Map buffs in both seat orders")
	quit(int(failures != 0))
