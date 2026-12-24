extends SceneTree

const Rules = preload("res://map_rules.gd")
var failures := 0

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", detail)

func open_shop(game: Rules, seat := 0, destination := 3) -> void:
	var s := game.state
	s.active = seat
	s.phase = "resolve"
	s.players[seat].water = 30
	s.board.stacks[destination].append({"action": "Shop", "seat": seat, "at": destination})
	check(game.reveal(destination), "Shop opens")

func _initialize() -> void:
	for first in range(1, 4):
		for second in range(1, 4):
			test_draws(first, second)
	test_market()
	test_limits()
	test_short_supply()
	test_fence()
	test_workshop()
	test_capacity()
	if failures == 0: print("PASS: nine draw pairs, purchase gates, shared stock, rotation and limits")
	quit(1 if failures else 0)

func test_draws(first: int, second: int) -> void:
	var game := Rules.new(10, 247, false)
	var s := game.state
	var market := s.market
	open_shop(game)
	check(not game.draw_units(1, first) and not game.draw_units(0, 0), "Reject rival and invalid deck")
	check(not game.buy(0), "Market locked before first draw")
	check(game.draw_units(0, first), "First draw")
	var pair := market.hand.duplicate()
	check(pair.size() == 2 and pair.all(func(n): return s.cards[n].cost == first), "Inspect two cards by cost")
	for index in game.shop_offers().size():
		check(not game.buy(index), "No purchases between draws")
	check(game.draw_units(0, second), "Second draw")
	check(market.hand.size() == 4 and market.hand.slice(0, 2) == pair, "First pair survives second draw")
	check(market.hand.slice(2).all(func(n): return s.cards[n].cost == second), "Second pair matches its deck")
	check(not game.draw_units(0, second), "Only two draws")
	var expected := market.unit_decks.duplicate(true)
	for card in market.hand: expected[int(s.cards[card].cost) - 1].append(card)
	game.finish_order()
	check(market.unit_decks == expected and market.hand.is_empty(), "Unused units bottom in draw order")

func test_market() -> void:
	var game := Rules.new(10, 18, false)
	var s := game.state
	var market := s.market
	var original := market.row.duplicate()
	check(original.size() == 4 and market.public_cards().size() == 5, "Four public cards plus Harvester")
	check((original + market.stock).all(func(n): return s.cards[n].kind in ["support", "gear"] and n != "Moisture Harvester"), "Separate support and gear deck")
	open_shop(game)
	s.board.stacks[4].append({"action": "Shop", "seat": 1, "at": 4})
	game.draw_units(0, 3)
	game.draw_units(0, 1)
	var stock := market.stock.duplicate()
	check(game.buy(4), "Can buy support or gear first")
	check(market.row == original.slice(1) and market.stock == stock, "No refill during Shop")
	check(not game.buy(4) and not game.buy(game.shop_offers().size() - 1), "Market and Harvester share an allowance")
	check(game.buy(0) and game.buy(1) and not game.buy(0), "Exactly two military buys")
	check(s.players[0].water == 26 - int(s.cards[original[0]].cost), "Shared water budget")
	game.finish_order()
	var refilled := original.slice(1) + [stock[0]]
	check(market.row == refilled and s.active == 1, "Refill when Shop closes")
	check(game.reveal(4), "Rival opens Shop")
	check(market.row == refilled, "Both players see the same four cards")
	s.players[1].water = 10
	game.draw_units(1, 1)
	game.draw_units(1, 2)
	check(game.buy(game.shop_offers().size() - 1), "Buy permanent Harvester")
	check(market.row == refilled and game.shop_offers().back() == "Moisture Harvester", "Harvester stays in place")
	game.finish_order()
	check(s.phase == "score" and market.row == stock.slice(1, 5), "Rotate the entire row at scoring")
	check(market.stock.slice(-4) == refilled, "Bottom the previous row")
	check(game.next_round() and market.row == stock.slice(1, 5), "Do not rotate twice")

func test_limits() -> void:
	var game := Rules.new(10, 27, false)
	open_shop(game, 0, 0)
	game.draw_units(0, 1)
	game.draw_units(0, 2)
	check(game.buy(0) and not game.buy(0) and not game.buy(3), "Lost forward Shop allows one purchase total")

func test_fence() -> void:
	var game := Rules.new(10, 5, false)
	var market := game.state.market
	var player: Dictionary = game.state.players[0]
	player.support = ["The Fence", "The Fence", "Ration Line"]
	open_shop(game)
	game.draw_units(0, 1)
	check(not game.buy(0), "Fence does not bypass the draw gate")
	game.draw_units(0, 3)
	var hand := market.hand.duplicate()
	var row := market.row.duplicate()
	check(market.fence_offers.size() == 4 and game.shop_price(game.shop_offers()[0]) == 0, "One offer per deck, discounted to zero")
	check(game.buy(0) and player.water == 31, "Free unit triggers Ration Line once")
	check(market.unit_buys == 2 and market.market_buys == 1, "No ordinary buys spent on Fence")
	check(market.fence_offers.size() == 4 and game.skip_fence() and not game.skip_fence(), "Two Fences resolve once each")
	check(market.hand == hand and market.row == row, "Bonus offers do not consume hand or row")
	check(game.shop_price(hand.front()) == 1, "Fence discount expires")

func test_workshop() -> void:
	var game := Rules.new(10, 7, false)
	var s := game.state
	s.players[0].support = ["Mobile Workshop", "Pack Beasts"]
	s.phase = "resolve"
	s.board.stacks[3].append({"action": "Produce", "seat": 0, "at": 3})
	check(game.reveal(3) and s.market.workshop, "Workshop presents a market-only choice")
	check(not game.draw_units(0, 1) and not game.sell(1), "Workshop cannot draft or sell")
	check(game.buy(0) and not game.buy(0), "Workshop grants one market purchase")
	game.finish_order()
	check(s.market.row.size() == 4 and s.phase == "produce_move", "Refill then resume Pack Beasts")

func test_capacity() -> void:
	var game := Rules.new(10, 21, false)
	var s := game.state
	open_shop(game)
	for i in 3: game.add_unit(0, "Drifter", 3)
	game.draw_units(0, 2)
	game.draw_units(0, 2)
	var before := s.market.hand.duplicate()
	check(not game.buy(0) and s.market.hand == before and s.market.unit_buys == 2, "Full base waits for replacement")
	check(game.buy(0, s.players[0].units.front().id) and s.market.unit_buys == 1, "Replacement spends one buy")
	s.players[0].support = ["Smithy", "Smithy", "Smithy", "Smithy", "Smithy"]
	var permanent := game.shop_offers().size() - 1
	check(not game.buy(permanent) and s.market.market_buys == 1, "Failed support buy preserves stock")
	check(game.buy(permanent, 2) and s.market.market_buys == 0, "Support replacement succeeds")

func test_short_supply() -> void:
	var game := Rules.new(10, 49, false)
	var market := game.state.market
	market.unit_decks = [["Slinger"], [], []]
	open_shop(game)
	check(not game.draw_units(0, 2), "Empty deck cannot consume a draw")
	check(game.draw_units(0, 1) and game.buy(0), "Last remaining unit can be bought")
	check(market.hand.is_empty() and game.buy(0), "Exhaustion cannot block the public market")
