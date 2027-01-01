extends SceneTree

const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const World = preload("res://map/ai_world.gd")
var failures := 0
var tree := false

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _check_tree(branches: Array, seat: int, choice: int, kind: String) -> void:
	if branches.size() != 2 or choice not in [0,1]:
		check(false,"expected two valid starter options")
		return
	var total := 0
	var extra := 0
	var outcomes := []
	for b in branches:
		check(b.get("tree_depth",0) > 0 and b.samples == branches.front().samples and b.samples > 0 and b.invalid == 0,"equal, valid tree samples")
		check(b.terminal + b.unresolved == b.samples and b.wins + b.losses == b.terminal,"all trials accounted")
		total += b.samples
		extra += b.get("tree_reserve",0)
		outcomes.append([b.action[1],b.wins,b.samples,b.unresolved])
	var base: int = branches.front().get("tree_budget",0)
	check(base > 0 and extra in [0,base] and total == base + extra,"initiative budget and one optional reserve")
	print("TREE_STARTER ",JSON.stringify({"seat":seat,"position":kind,"choice":choice,"outcomes":outcomes}))

func _check_starters() -> void:
	var ai := AI.new()
	ai.use_tree = tree
	ai.budget_multiplier = 2
	var start := Time.get_ticks_usec()
	for seat in 2:
		var game := Rules.new(10, 7, false)
		var s := game.state
		s.phase = "score"
		s.active = 1 - seat
		check(ai.choose_starter(game) == -1, "Tie defers to rules")
		# A Drifter has a distinct visible back. Compare two ordinary backs.
		s.players[1 - seat].units[0].name = "Slinger"
		s.market.unit_decks[0].erase("Slinger")
		s.scores[1 - seat] = 1
		var original := hash([s.rng.state,s.active,s.phase,s.players,s.scores,s.market.unit_decks,s.market.stock])
		var choice := ai.choose_starter(game)
		check(hash([s.rng.state,s.active,s.phase,s.players,s.scores,s.market.unit_decks,s.market.stock]) == original, "Starter search leaves live game untouched")
		var branches := ai.last_report.duplicate(true)
		check(choice in [0,1] and branches.size() == 2, "Two legal starter branches")
		if tree: _check_tree(branches,seat,choice,"opening")
		else:
			for branch in branches:
				check(branch.samples == branches.front().samples and branch.samples in [10,12] and branch.screen_samples == 6 and branch.deep >= 4 and branch.terminal >= 4 and not branch.invalid, "Both branches receive equal policy and reply worlds")
		check(branches.map(func(b): return b.action) == [["starter",seat],["starter",1-seat]], "Trailing player chooses despite wrong active seat")
		var seen := World.sample(s,7,seat)
		s.players[1 - seat].orders.Shop = 0
		s.players[1 - seat].units[0].name = "Sellsword"
		for deck in s.market.unit_decks: deck.reverse()
		s.market.stock.reverse()
		var alternate := World.sample(s,7,seat)
		check(seen.market.unit_decks == alternate.market.unit_decks and seen.players == alternate.players, "Chooser supply ignores rival roster")
		check(ai.choose_starter(game) == choice and ai.last_report == branches, "Private information cannot change either starter evaluation")
		s.active = seat
		check(ai.choose_starter(game) == choice and ai.last_report == branches, "Last active seat does not affect starter search")
		s.players[seat].units[0].at = 0
		s.players[seat].units[1].at = 1
		s.players[1 - seat].units[0].at = 2
		s.scores[1-seat] = 9
		choice = ai.choose_starter(game)
		if tree: _check_tree(ai.last_report,seat,choice,"occupied")
		else: check(ai.last_report.all(func(b): return b.samples == ai.last_report.front().samples and b.samples in [10,12] and not b.invalid), "Occupied fields still search both options")
		check(game.next_round([],seat,choice) and s.first == choice, "Starter commits through rules")
		s.phase = "score"
		s.winner = 1-seat
		check(ai.choose_starter(game) == -1, "Terminal match has no starter")
	print("Eight tree 2x initiative searches us " if tree else "Eight Hard 2x initiative searches us ",Time.get_ticks_usec()-start)

func _initialize() -> void:
	tree = "--tree" in OS.get_cmdline_user_args()
	_check_starters()
	var game := Rules.new(10, 7, false)
	var s := game.state
	var site := 0 if s.board.can_deploy(0) else 1
	for action in ["Produce", "Mobilize", "Shop", "Shop"]:
		check(game.place_order(0, action, 3 if action == "Shop" else site), "First order")
		check(game.place_order(1, action, 4 if action == "Shop" else 2), "Second order")
	for base in [3,4,3]:
		check(game.reveal(base) and s.phase == "shop", "Reveal Shop")
		check(s.unrevealed_orders[s.active].Shop == s.players[s.active].orders.Shop + s.board.stacks[base].size(), "Reveal updates public count before shop finishes")
		game.finish_order()
	check(s.active == 1 and s.phase == "resolve", "Rival decision after two public Shops")
	var original := hash([s.rng.state,s.players,s.board.stacks])
	var impossible := 0
	var start := Time.get_ticks_usec()
	for seed_value in range(1,257):
		var sample := World.sample(s,seed_value)
		for token in sample.board.stacks[site]:
			if token.action == "Shop": impossible += 1
	print("256 samples us ",Time.get_ticks_usec()-start,", impossible Shops ",impossible)
	check(impossible == 0, "Both public Shops are spent")
	check(original == hash([s.rng.state,s.players,s.board.stacks]), "Sampling leaves live state intact")
	var seen := World.sample(s,19)
	var fork := World.fork(seen)
	var resampled := World.sample(fork,19)
	check(resampled.players[0].orders.Shop == 0 and resampled.board.stacks == seen.board.stacks, "Fork preserves public pool")
	check(Rules.Orders.reveal(fork,4), "Reveal from simulation")
	check(fork.unrevealed_orders[1].Shop == 0 and seen.unrevealed_orders[1].Shop == 1 and s.unrevealed_orders[1].Shop == 1, "Fork updates are isolated")
	Rules.Orders.finish_order(fork)
	var reverse := World.sample(fork,20)
	check(reverse.active == 0 and reverse.players[1].orders.Shop == 0, "Public counts apply to either viewer")
	s.board.stacks[site].reverse()
	s.players[0].orders.Shop = 2 # Poison private hand. It may never influence the sample.
	var alternate := World.sample(s,19)
	check(alternate.board.stacks == seen.board.stacks and alternate.players[0].orders == seen.players[0].orders, "Private order identities and leftovers are ignored")
	s.players[0].orders.Shop = 0
	while s.phase == "resolve":
		if not game.reveal(game.exposed(s.active)[0]):
			check(false,"Valid remaining order")
			break
		if s.phase in ["shop","move"]: game.finish_order()
	var reset_ai := AI.new()
	reset_ai.use_tree = tree
	check(game.next_round([], game.first_chooser(), reset_ai.choose_starter(game)), "Advance round")
	var fresh := World.sample(s,19)
	check(fresh.players[0].orders == {"Shop":2,"Produce":2,"Mobilize":2}, "New round restores all orders")
	check(fresh.unrevealed_orders[1] == fresh.players[0].orders, "Both seats reset")
	if failures == 0: print("PASS AI public order sampling, isolation, hidden invariance and reset")
	quit(int(failures > 0))
