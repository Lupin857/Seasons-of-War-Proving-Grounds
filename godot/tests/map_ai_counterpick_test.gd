extends SceneTree
const Evidence = preload("res://tests/map_ai_evidence.gd")
## Fixed public position. The same two affordable fighters must be valued
## differently if the defender has a Shield or our spare gear already breaks it.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const FIGHTERS := ["Assassin", "Shieldbreaker"]
var failures := 0

func check(ok: bool, why: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL: ", why)

func position(seat: int, field: String, axe: bool) -> Rules:
	var game := Rules.new(10, 47, false)
	var s := game.state
	s.first = seat
	s.round_number = 6
	s.scores = [9,9]
	s.active = seat
	s.phase = "resolve"
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map_catalog.json"))
	s.board.fields[0] = catalog.fields.filter(func(card): return card.name == field).front()
	for player in s.players: player.units.clear()
	game.add_unit(seat,"Drifter",2)
	game.add_unit(1-seat,"Drifter",1)
	s.market.unit_decks[0].erase("Sellsword")
	game.add_unit(1-seat,"Sellsword",0)
	s.sightings[1-seat].append({"places":[0],"faces":[{"name":"Sellsword","items":[]}]})
	# Put a lost forward Shop above our last Mobilize. Its one-buy limit
	# prevents a second purchase or a sale after the first purchase.
	for action in ["Mobilize","Shop"]:
		s.board.stacks[0].append({"seat":seat,"action":action,"at":0})
	var pool := s.market.stock + s.market.row
	s.market.row = ["Altar of Sublimation","Heirloom Blade","Heirloom Blade","Battle Axe"]
	for title in s.market.row:
		check(title in pool, "Expected finite stock for " + title)
		pool.erase(title)
	if axe:
		check("Battle Axe" in pool, "Spare axe in supply")
		pool.erase("Battle Axe")
		s.players[seat].gear.append("Battle Axe")
	s.market.stock = pool
	var deck: Array = s.market.unit_decks[1]
	for title in FIGHTERS: deck.erase(title)
	s.market.unit_decks[1] = FIGHTERS + deck
	check(game.reveal(0) and s.market.fallback and game.draw_units(seat,2) and game.draw_units(seat,3),"Real fallback and two draws")
	return game

func probe(seat:int, field:String, axe:bool) -> void:
	var game := position(seat,field,axe)
	var ai := AI.new("hard")
	ai.budget_multiplier = 2
	var offers := game.shop_offers()
	var start := Time.get_ticks_usec()
	var choice := ai.resolve_action(game)
	Evidence.emit(field + (" with Battle Axe" if axe else " purchase"),seat,ai,choice,start,offers)
	var wins := {}
	var end_wins := {}
	for branch in ai.last_report:
		if branch.action[0] != "buy": continue
		var name: String = offers[branch.action[1]]
		if name not in FIGHTERS: continue
		wins[name] = float(branch.quick_wins) / branch.samples
		end_wins[name] = [branch.deep_wins,branch.deep]
	print("COUNTERPICK ",seat," ",field," axe=",axe," picked=",offers[choice[1]] if choice[0]=="buy" else choice[0]," immediate=",wins," deep wins/trials=",end_wins)
	if wins.size()!=2:
		check(false,"Both purchases evaluated")
		return
	check(wins.Shieldbreaker == 1.0,"Shieldbreaker takes the field")
	if field=="The Great Crossing" and not axe:
		check(wins.Assassin < wins.Shieldbreaker,"Unanswered shield changes the outcome")
		check(choice[0]=="buy" and offers[choice[1]]=="Shieldbreaker","Selected the winning counter")
	else:
		check(wins.Assassin==wins.Shieldbreaker,"No automatic premium for redundant shieldbreaking")

func _initialize() -> void:
	for seat in 2:
		probe(seat,"Pipe Spigot",false)
		probe(seat,"The Great Crossing",false)
		probe(seat,"The Great Crossing",true)
	if not failures: print("PASS: counterpick responds to terrain and available equipment on both seats")
	quit(int(failures>0))
