extends SceneTree

const Rules = preload("res://map_rules.gd")
const Positions = preload("res://map_lab/positions.gd")
var failures := 0

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", detail)

func open_shop(game: Rules) -> void:
	var state := game.state
	state.active = 0
	state.phase = "resolve"
	state.board.stacks[3].append({"action":"Shop", "seat":0, "at":3})
	check(game.reveal(3), "Open a normal Shop")

func _initialize() -> void:
	var catalog := Rules.new(10, 42, false).state.cards
	var purchases := 0
	for card in catalog.values():
		if card.copies <= 0 and card.name != "Moisture Harvester": continue
		check_payment(card.name)
		purchases += 1
	check_fixture()
	if not failures: print("PASS: %d Shop prices, exact payment and post-payment Ration Line rewards" % purchases)
	quit(1 if failures else 0)

func check_payment(title: String) -> void:
	var game := Rules.new(10, 42, false)
	var state := game.state
	var market := state.market
	var card: Dictionary = state.cards[title]
	var price := int(card.cost)
	open_shop(game)
	# Put this card on top of its real deck before the draw gate.
	var cost := price if card.kind == "unit" else 1
	if card.kind == "unit":
		var deck: Array = market.unit_decks[cost - 1]
		check(title in deck, title + " in matching cost deck")
		deck.erase(title)
		deck.push_front(title)
	elif title != "Moisture Harvester" and title not in market.row:
		market.stock.erase(title)
		market.stock.append(market.row.pop_back())
		market.row.append(title)
	check(game.draw_units(0, cost) and game.draw_units(0, cost), title + " available")
	var index := game.shop_offers().find(title)
	check(index >= 0 and game.shop_price(title) == price, title + " lists catalog price")
	var player: Dictionary = state.players[0]
	player.water = price - 1
	check(not game.buy(index) and player.water == price - 1, title + " needs full payment")
	player.water = price
	check(game.buy(index), title + " accepts exact payment")
	# With no holdings or field control, Dew Collector returns base production.
	check(player.water == int(title == "Dew Collector"), title + " charged once before rewards")

func check_fixture() -> void:
	var game := Positions.create(false)
	var state := game.state
	var player: Dictionary = state.players[0]
	open_shop(game)
	check(game.draw_units(0, 3) and game.draw_units(0, 3), "Two premium draws")
	player.water = 2
	check(not game.buy(0) and player.water == 2, "Ration Line cannot fund the purchase up front")
	player.water = 7
	for index in [0, 1]:
		var before := int(player.water)
		check(game.shop_price(game.shop_offers()[index]) == 3, "Ration Line leaves the price intact")
		check(game.buy(index) and player.water == before - 3 + 1, "Three paid and one recovered")
		check(state.effect_log.any(func(event): return event.source == "Ration Line" and event.type == "GAIN_WATER" and event.amount == 1), "Reward is attributed to Ration Line")
	var gear := game.shop_offers().find("Dowser's Blessing")
	check(gear >= 0 and game.buy(gear) and player.water == 2, "One Water for gear, no unit reward")
