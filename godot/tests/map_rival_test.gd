extends SceneTree
# Checks that the Map vs. Rival rival's simulations match the real game:
# quick battles, rules copies, hidden information, determinism, and that the
# frame-sliced search the game uses picks the same moves as the simulator.

const Rules = preload("res://map_rules.gd")
const Moves = preload("res://map_moves.gd")
const Imagined = preload("res://map_ai.gd")
const Rival = preload("res://map_rival.gd")
const Sim = preload("res://tools/map_sim.gd")

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", label)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_battlefields()
	_battles_and_copies()
	_hidden_information()
	_determinism()
	await _async_matches_sync()
	print("Map rival checks: %d failure(s)" % failures)
	quit(1 if failures else 0)

static func snapshot(rules) -> String:
	var state := {}
	for key in ["players", "stacks", "supplies", "offers", "order", "scores", "round_points", "revealed_orders",
			"shop_purchases", "shop_sold", "shop_fallback", "produce_moves", "shop_tier", "round_number",
			"first", "active", "phase", "winner", "buys", "note", "next_id", "support_row", "draft", "draft_pick",
			"pipe_moves", "dealer", "dealer_left"]:
		state[key] = rules.get(key)
	state.battle = {} if rules.battle.is_empty() else {"at": rules.battle.at, "attacker": rules.battle.attacker,
		"armies": rules.battle.armies}
	return JSON.stringify(state)

static func rules_fields_total() -> int:
	return Rules.new(10, 1).data.fields.size()

# Battlefields are dealt at random (repeatably for a seed), and their effects
# follow the battlefield wherever it lands.
func _battlefields() -> void:
	var seen := {}
	var orders := {}
	for seed_value in range(1, 61):
		var rules = Rules.new(10, seed_value)
		var names: Array = rules.fields.map(func(field): return field.name)
		check(names.size() == Rules.FIELD_COUNT, "three battlefields dealt")
		var unique := {}
		for name in names: unique[name] = true
		check(unique.size() == names.size(), "no battlefield dealt twice")
		check(str(Rules.new(10, seed_value).fields) == str(rules.fields), "same seed deals the same battlefields")
		check(str(rules.clone().fields) == str(rules.fields), "copies keep the battlefields")
		for name in names: seen[name] = true
		orders[str(names)] = true
	check(seen.size() == rules_fields_total(), "every battlefield gets dealt (%d seen)" % seen.size())
	check(orders.size() > 20, "deals vary between matches")
	var rules = Rules.new(10, 3)
	rules.use_fields(["Namak River", "Pipe Spigot", "Hidden Reservoir"])
	check(not rules.legal_order(0, "Shop", 0) and rules.legal_order(0, "Shop", 1) and rules.legal_order(0, "Shop", 2),
		"Shop refused at Namak River wherever it lies")
	rules.add_unit(0, "Drifter", 1)
	check(rules.water_fields(0) == [1] and rules.water_fields(1).is_empty(), "the held Pipe Spigot gives water from any slot")
	var before: int = rules.players[0].water
	rules._produce(0)
	check(rules.players[0].water - before == 3, "Produce counts the Pipe Spigot (2 + 1)")
	rules.add_unit(0, "Drifter", 2)
	rules._score_round()
	check(rules.scores[0] == 4, "Hidden Reservoir scores 2 VP and the center Pipe Spigot 1 + 1")
	_shop_decks()

# Units fill the three tier decks; support and gear share one tierless deck,
# open from the start. Every shop card comes in two copies.
func _shop_decks() -> void:
	var rules = Rules.new(10, 8)
	for tier in [1, 2, 3]:
		check(rules.supplies[tier - 1].all(func(name): return rules.cards[name].kind == "unit"), "Tier %d deck holds only units" % tier)
	var support: Array = rules.supplies[Rules.SUPPORT_DECK - 1]
	check(not support.is_empty() and support.all(func(name): return rules.cards[name].kind in ["support", "gear"]), "Support deck holds only support and gear")
	check(not support.has(Rules.HARVESTER), "Moisture Harvester stays in its own pile")
	var counts := {}
	for deck in rules.supplies + [rules.support_row, rules.draft]:
		for name in deck: counts[name] = counts.get(name, 0) + 1
	check(counts.keys().all(func(name): return counts[name] == int(rules.cards[name].copies)), "every shop card has its sheet's copies")
	rules.phase = "shop"
	rules.active = 0
	check(not rules.shop_access(Rules.SUPPORT_DECK) and rules.shop_access(1) and not rules.shop_access(2), "Tier 1 open at the start, Tier 2 locked, Support never drawn")
	rules.order = {"seat": 0, "action": "Shop", "at": Rules.BASES[0]}
	rules.buys = 2
	check(rules.choose_shop_tier(1) and rules.offers.size() == 5 and rules.offers.all(func(name): return rules.cards[name].kind == "unit"),
		"drawing Tier 1 offers 5 units")

# Plays heuristic matches. At every step a copy must behave exactly like the
# original, and every battle must end the same in quick and full mode.
func _battles_and_copies() -> void:
	var player := Imagined.new()
	var battles := 0
	for game in 25:
		var rules = Rules.new(10, 500 + game)
		for count in 3000:
			if rules.winner >= 0: break
			var copy = rules.clone()
			check(snapshot(copy) == snapshot(rules), "copy matches original (game %d step %d)" % [game, count])
			if rules.phase == "formation":
				var lineups := [player.formation(rules, 0), player.formation(rules, 1)]
				var full = rules.clone()
				var quick = rules.clone()
				var quick_result: Dictionary = quick.enter_battle(lineups.duplicate(true), true).battle
				var full_result: Dictionary = full.enter_battle(lineups.duplicate(true), false).battle
				check(quick_result.winner == full_result.winner and str(quick_result.map_survivors) == str(full_result.map_survivors),
					"quick battle matches full battle (game %d)" % game)
				check(quick_result.frames.is_empty() and not full_result.frames.is_empty(), "quick battle skips playback frames")
				battles += 1
			player.step(rules)
			player.step(copy)
			check(snapshot(copy) == snapshot(rules), "copy evolves like original (game %d step %d)" % [game, count])
			if failures > 5: return
	check(battles > 20, "enough battles exercised (%d)" % battles)

# The sampled view keeps what the viewer knows and only reshuffles the rest.
func _hidden_information() -> void:
	var player := Imagined.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var changed := 0
	for game in 10:
		var rules = Rules.new(10, 900 + game)
		for count in 400:
			if rules.winner >= 0: break
			if rules.phase in ["planning", "resolve", "shop", "move"]:
				var viewer: int = rules.active
				var view = Moves.sample_hidden(rules, viewer, rng)
				check(JSON.stringify(view.players[viewer]) == JSON.stringify(rules.players[viewer]), "viewer's own side unchanged")
				for location in rules.stacks.size():
					check(view.stacks[location].size() == rules.stacks[location].size(), "stack sizes stay public")
					for index in rules.stacks[location].size():
						var real: Dictionary = rules.stacks[location][index]
						var seen: Dictionary = view.stacks[location][index]
						check(seen.seat == real.seat and seen.at == real.at, "order owner and place stay public")
						if real.seat == viewer: check(seen.action == real.action, "viewer's own orders unchanged")
						else:
							check(rules.legal_order(real.seat, seen.action, seen.at), "sampled order is legal there")
							if seen.action != real.action: changed += 1
				var other := 1 - viewer
				var counts := Moves.START_ORDERS.duplicate()
				for action in view.revealed_orders[other]: counts[action] -= 1
				for stack in view.stacks:
					for token in stack:
						if token.seat == other: counts[token.action] -= 1
				check(counts == view.players[other].orders, "sampled hand fits the sampled orders")
			player.step(rules)
	check(changed > 0, "hidden orders are actually resampled")

func _determinism() -> void:
	var first: Dictionary = Sim.play(10, 77, ["hasty", "novice"], 9)
	var second: Dictionary = Sim.play(10, 77, ["hasty", "novice"], 9)
	first.erase("ms")
	second.erase("ms")
	check(first == second, "same seeds replay the same match")

# Runs a match where seat 1 decides through the game's frame-sliced path and a
# twin rival decides synchronously from the same state and seed.
func _async_matches_sync() -> void:
	var host := Node.new()
	root.add_child(host)
	var rules = Rules.new(10, 4242)
	var screen_rival := Rival.new("hasty", 99)
	var sim_rival := Rival.new("hasty", 99)
	var other := Rival.new("novice", 5)
	var compared := 0
	while rules.winner < 0 and rules.round_number <= 30:
		match rules.phase:
			"formation":
				var on_screen: Array = await screen_rival.choose_lineup_async(rules, 1, host)
				var simulated: Array = sim_rival.choose_lineup(rules, 1)
				check(on_screen == simulated, "lineup matches between screen and simulator")
				compared += 1
				var state: Dictionary = rules.enter_battle([other.choose_lineup(rules, 0), on_screen], true)
				rules.finish_battle(state.battle)
			"score": rules.next_round(Moves.round_keep(rules, 0))
			_:
				if rules.active == 1:
					var on_screen: Dictionary = await screen_rival.decide_async(rules, host)
					var simulated: Dictionary = sim_rival.decide(rules)
					check(on_screen == simulated, "move matches between screen and simulator")
					compared += 1
					Moves.apply(rules, on_screen)
				else: other.act(rules)
	check(compared > 10, "enough decisions compared (%d)" % compared)
	host.queue_free()
