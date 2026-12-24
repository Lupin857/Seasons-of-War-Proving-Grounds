extends SceneTree
const Rules = preload("res://map_rules.gd")
var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: ", message)

func resolve(game: Rules, action: String, at := 3) -> void:
	var state := game.state
	state.phase = "resolve"
	state.board.stacks[at].append({"seat": 0, "action": action, "at": at})
	check(game.reveal(at), "Resolve " + action)

func test_produce() -> void:
	var game := Rules.new(10, 42, false)
	var player: Dictionary = game.state.players[0]
	player.support = ["Smithy", "Wind Farm", "Training Yard", "Pack Beasts", "Moisture Harvester"]
	check(game.reorder_support(0, 1, 0), "Rearrange supports before resolving")
	check(not game.reorder_support(1, 0, 1), "No rearranging on behalf of the opponent")
	check(not game.reorder_support(0, -1, 2), "Reject invalid slots")
	game.add_unit(0, "Dew Collector", 0)
	resolve(game, "Produce")
	check(player.arm == 0 and game.at(0, 3).size() == 2, "Battle bonuses do not trigger on Produce")
	check(player.water == 7, "Base, Pipe Spigot, Wind Farm and Harvester pay, Dew Collector only triggers on purchase")
	check(game.state.phase == "produce_move" and game.state.produce_moves == 2, "Pack Beasts grants two moves")
	check(not game.reorder_support(0, 1, 2), "Resolution has already started")
	var units := game.at(0, 3)
	check(game.produce_shift(units[0].id, 0), "Move from base")
	check(not game.produce_shift(units[1].id, 1), "Keep both moves on one route")
	check(game.produce_shift(units[1].id, 0) and game.state.phase == "score", "Finish the Produce order")

func test_battle() -> void:
	var game := Rules.new(10, 13, false)
	var player: Dictionary = game.state.players[0]
	player.support = ["Smithy", "Smithy", "Drifter Camp", "Training Yard", "Dowser's Bathhouse"]
	var lead := game.add_unit(0, "Drill Instructor", 0)
	game.add_unit(1, "Slinger", 1)
	resolve(game, "Mobilize", 1)
	check(game.move([lead.id]), "Start battle at The Ribs")
	check(game.state.battle.armies[0].size() == 3, "Both summons enter formation")
	check(game.battle_bonuses(0) == {"arm":6, "sh":1}, "Smithies stack with instructor, Yard and small attack bonus")
	check(player.arm == 0 and player.sh == 0 and game.at(0, 0).size() == 1, "Formation bonuses do not change stored tokens or starting roster")

func test_shop() -> void:
	var game := Rules.new(10, 14, false)
	var player: Dictionary = game.state.players[0]
	player.support = ["Scrapyard", "The Bazaar", "Scrapyard", "Ration Line", "Wind Farm"]
	var market = game.state.market
	market.unit_decks[0] = ["Recruiter", "Dew Collector", "Scrap Dealer", "Pipewalker", "Slinger"]
	market.stock.push_front("Lance")
	market.stock.push_front("Smithy")
	resolve(game, "Shop")
	var seller := game.add_unit(0, "Slinger", 3)
	check(game.sell(seller.id) and player.water == 4 and player.arm == 0, "Only Bazaar triggers on sale")
	check(game.draw_units(0, 1) and game.draw_units(0, 1), "Draw all four")
	check(game.buy(0) and player.water == 4 and player.arm == 2, "Recruiter triggers Ration Line and both Scrapyards")
	check(market.offer_source == "Recruiter" and game.shop_offers().size() == 3 and game.shop_price("Slinger") == 1, "One full-price choice per deck")
	check(game.buy(0) and market.unit_buys == 1 and market.market_buys == 1, "Recruiter leaves the other buys available")
	check(game.buy(1) and market.offer_source == "Scrap Dealer" and game.shop_offers() == ["Lance"], "Scrap Dealer finds the first gear")
	check(game.shop_price("Lance") == 0 and game.buy(0) and player.gear == ["Lance"] and market.stock.back() == "Smithy", "Gear is free and skipped cards go to the bottom")
	var second := Rules.new(10, 20, false)
	second.state.players[0].support = ["Wind Farm", "Pack Beasts"]
	second.state.market.unit_decks[0].push_front("Pipewalker")
	second.state.market.unit_decks[0].push_front("Dew Collector")
	resolve(second, "Shop")
	second.draw_units(0, 1)
	second.draw_units(0, 1)
	check(second.buy(0) and second.state.players[0].water == 4 and second.state.produce_moves == 0, "Dew Collector gains only the water value of Produce")
	check(second.buy(0) and not second.deploy_pipewalker(2) and second.deploy_pipewalker(0), "Pipewalker cannot deploy to the river")

func _initialize() -> void:
	test_produce()
	test_battle()
	test_shop()
	if failures == 0: print("PASS: December Map production, deployment, recruitment and formation effects")
	quit(1 if failures else 0)
