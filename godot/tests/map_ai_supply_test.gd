extends SceneTree

const World = preload("res://map/ai_world.gd")
const State = preload("res://map/game_state.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _initialize() -> void:
	# With one A from A,A,B visible the two remaining cards are equiprobable.
	# Compare each seed to the ordinary market shuffle of exactly A,B.
	var s := State.new(10, 91)
	s.cards = {
		"A":{"name":"A","copies":2,"kind":"unit","cost":1},
		"B":{"name":"B","copies":1,"kind":"unit","cost":1},
		"C":{"name":"C","copies":2,"kind":"unit","cost":2},
		"G":{"name":"G","copies":2,"kind":"gear"},
		"S":{"name":"S","copies":2,"kind":"support"},
	}
	s.draft = ["A"]
	s.market.unit_decks = [["B","A"],[],[]]
	s.market.row = ["S"]
	s.market.gear_names = ["G"]
	var catalog_hash := hash(s.cards)
	for seat in 2:
		s.active = seat
		var rival := 1 - seat
		s.players[seat].units = [{"id":1,"at":3 + seat,"name":"C","gear":"G","extra_gear":["G"]}]
		s.players[rival].units = []
		s.players[rival].support = ["S"]
		s.players[seat].support = []
		for key in range(1, 65):
			var sample := World.sample(s, key)
			var expected := State.new(10, key)
			var supply := s.cards.duplicate()
			supply.A = s.cards.A.merged({"copies":1}, true)
			supply.C = s.cards.C.merged({"copies":1}, true)
			supply.erase("S")
			supply.erase("G")
			expected.market.setup(supply, expected.rng)
			check(sample.market.unit_decks[0] == expected.market.unit_decks[0], "Shuffle after subtracting the shared draft")
			check(sample.market.unit_decks[1].is_empty() and sample.players[rival].discard == ["C"], "Excess unit retained outside circulation")
			check(sample.market.stock.is_empty() and sample.market.row == ["S"], "Public support and equipped gear removed once")
			check(sample.market.gear_names == ["G"], "Exhausted gear remains a gear type")
	check(hash(s.cards) == catalog_hash and s.market.unit_decks[0] == ["B","A"], "Live catalog and hidden order preserved")
	if failures == 0: print("PASS AI known supply, shuffle, conservation and isolation for both seats")
	quit(int(failures > 0))
