extends SceneTree

const Rules = preload("res://map_rules.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _initialize() -> void:
	var game := Rules.new(10, 7, false)
	var s := game.state
	check(s.first == 0 and s.active == 0, "Opening seat unchanged")
	s.phase = "score"
	s.scores = [2, 5]
	var before := hash([s.players, s.first, s.active, s.phase, s.round_number])
	check(not game.next_round(), "Player behind must choose before advancing")
	check(before == hash([s.players, s.first, s.active, s.phase, s.round_number]), "Missing choice is atomic")
	for chooser in 2:
		for starter in 2:
			test_choice(chooser, starter)
	test_recovery()
	test_terminal()
	if failures == 0: print("PASS: trailing player chooses first, ties alternate, recovery and terminal guards")
	quit(int(failures > 0))

func test_choice(chooser: int, starter: int) -> void:
	var game := Rules.new(10, 7, false)
	var s := game.state
	s.scores[1 - chooser] = 2
	check(game.first_chooser() == -1 and game.automatic_starter() == -1 and not game.next_round([], chooser, starter), "No choice while planning")
	s.phase = "score"
	check(game.first_chooser() == chooser and game.automatic_starter() == -1, "Trailing player chooses")
	check(not game.next_round([], 1 - chooser, starter), "Leader cannot choose")
	check(not game.next_round([], chooser) and not game.next_round([], chooser, 2), "Starter must be a seat")
	check(game.next_round([], chooser, starter), "Either seat may be selected")
	check(s.phase == "planning" and s.active == starter and s.first == starter and s.round_number == 2, "Chosen seat opens planning once")
	check(not game.next_round([], chooser, starter), "Cannot submit twice")
	# Stack everything together in one fixture so the starter has no exposed order.
	var shared := chooser == starter
	for action in ["Produce", "Mobilize", "Produce", "Mobilize"]:
		for seat in [starter, 1 - starter]:
			check(game.place_order(seat, action, 0 if shared else seat), "Place alternating orders")
	check(s.phase == "resolve" and s.active == (1 - starter if shared else starter), "Resolution respects starter and blocked stacks")
	s.phase = "score"
	s.scores = [10, 10]
	check(game.automatic_starter() == 1 - starter, "Preview the automatic starter on a tie")
	check(game.first_chooser() == -1 and not game.next_round([], chooser, starter), "Tied score rejects explicit choice")
	check(game.next_round() and s.first == 1 - starter and s.active == s.first, "Tie alternates from actual starter")

func test_recovery() -> void:
	var game := Rules.new(10, 7, false)
	var s := game.state
	s.phase = "score"
	s.scores = [3, 1]
	for i in 4:
		var unit := game.add_unit(0, "Slinger", 0)
		s.board.remove_unit(0, unit, Rules.State.Board.Removal.BATTLE)
	var keep := game.recovering(0).slice(0, Rules.CAP).map(func(u): return u.id)
	var before := hash([s.players, s.first, s.active, s.phase, s.round_number])
	check(not game.next_round(keep, 0, 1), "Leader cannot authorize recovery")
	check(not game.next_round([], 1, 1), "Choice alone cannot resolve overflow")
	check(before == hash([s.players, s.first, s.active, s.phase, s.round_number]), "No partial recovery or change of starter")
	check(game.next_round(keep, 1, 1) and s.active == 1 and game.recovering(0).size() == Rules.CAP, "Recovery and choice commit together")

func test_terminal() -> void:
	var game := Rules.new(10, 7, false)
	var s := game.state
	s.scores = [10, 2]
	Rules.Rounds.score_round(s)
	check(s.winner == 0 and game.first_chooser() == -1 and game.automatic_starter() == -1, "Winner suppresses choice")
	check(not game.next_round() and not game.next_round([], 1, 1), "Finished game cannot advance")
