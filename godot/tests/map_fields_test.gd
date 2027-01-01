extends SceneTree

const Rules = preload("res://map_rules.gd")
const Effects = preload("res://map/card_effects.gd")
const Rounds = preload("res://map/round_rules.gd")
var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)

func _check_field(game: Rules, at: int) -> void:
	var s := game.state
	var field := game.location_name(at)
	var label := "%s at %d" % [field, at]
	var deployable := field != "Namak River"
	s.draft = ["Pipewalker"]
	check(game.pick_draft(0,0), label + " draft")
	check((at in s.deployment.options) == deployable, label + " Pipewalker choices")
	if not deployable: check(not game.deploy_pipewalker(at), "No River deployment")
	check(game.deploy_pipewalker(-1), label + " keep at Base")
	for seat in 2:
		s.active = seat
		check(game.can_place_order(seat,"Shop",at) == deployable, label + " forward Shop")
		check(game.can_place_order(seat,"Mobilize",at), label + " movement")
		check(game.can_place_order(seat,"Produce",at), label + " Produce placement")
		check(game.can_place_order(seat,"Shop",Rules.BASES[seat]), "Base Shop")
		check(not game.can_place_order(seat,"Shop",Rules.BASES[1-seat]), "No rival Base Shop")

	game.add_unit(1,"Drifter",at)
	var producer := Effects.new(s,1,"PRODUCE")
	var production := 2 if field == "Pipe Spigot" else 1
	check(producer.production_value() == production and producer.produce() == production, label + " production")
	check(Effects.new(s,0,"PRODUCE").produce() == 1, label + " no rival income")
	Rounds.score_round(s)
	check(s.scores == [0,1] and s.players[0].water == 3, label + " control")
	check(s.players[1].water == 2 + production + int(field == "Hidden Reservoir"), label + " Hold")
	for attacker in 2:
		s.battle = {"at":at,"attacker":attacker,"armies":[[],[]],"attack_size":2}
		var both := int(field == "The Yard")
		check(game.battle_bonuses(attacker) == {"arm":both + 2 * int(field == "The Ribs"),"sh":0}, label + " attacker")
		check(game.battle_bonuses(1-attacker) == {"arm":both,"sh":int(field == "The Great Crossing")}, label + " defender")
		s.battle.attack_size = 3
		check(game.battle_bonuses(attacker).arm == both, label + " larger attack")

func _initialize() -> void:
	var seen := {}
	for seed_value in range(1,65):
		var game := Rules.new(10,seed_value)
		var s := game.state
		var names := s.board.fields.map(func(field): return field.name)
		check(names.size() == 3 and names[0] != names[1] and names[1] != names[2] and names[0] != names[2], "Three distinct fields")
		if seed_value == 1:
			var fixture := Rules.new(10,seed_value,false)
			check(fixture.state.board.fields.map(func(field): return field.name) == ["Pipe Spigot","The Ribs","Namak River"], "Stable fixture")
			check(s.draft + s.market.unit_decks[0] == fixture.state.market.unit_decks[0] and s.market.row == fixture.state.market.row, "Existing market seed preserved")
		for at in names.size():
			var key := [names[at],at]
			if seen.has(key): continue
			seen[key] = true
			var replay := Rules.new(10,seed_value)
			check(replay.state.board.fields == s.board.fields, "Reproducible deal")
			_check_field(replay,at)
	check(seen.size() == 18, "All six fields dealt in all three positions")
	if failures == 0: print("PASS: seeded battlefield deals and all six field effects in all three positions")
	quit(int(failures > 0))
