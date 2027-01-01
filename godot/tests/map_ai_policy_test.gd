extends SceneTree

const Rules = preload("res://map_rules.gd")
const Policy = preload("res://map/ai_policy.gd")
const AI = preload("res://map_ai.gd")
const Gear = preload("res://map/equipment.gd")

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: " + label)
		failures += 1

func _orders(seat: int) -> void:
	var r := Rules.new(10, 51, false)
	var s := r.state
	s.active = seat
	s.players[seat].water = 3
	check(r.place_order(seat,"Shop",Rules.BASES[seat]), "Place opening Shop")
	s.active = seat
	var foes: Array = s.players[1-seat].units
	foes[0].at = 0
	foes[1].at = 2
	foes[0].name = "Mounted Lancer"
	var bot := Policy.new()
	var first := bot.plan_order(r)
	foes[1].name = "Mounted Lancer"
	foes[0].name = "Drifter"
	check(first.action == "Mobilize" and first == bot.plan_order(r), "Hidden strength influenced planning")

func _pack(seat: int, enemy: String) -> void:
	var r := Rules.new(10, 51, false)
	var s := r.state
	s.active = seat
	r.add_unit(seat,"Drifter",Rules.BASES[seat])
	var defender: Dictionary = s.players[1-seat].units[0]
	defender.at = 0
	defender.name = enemy
	s.phase = "produce_move"
	s.produce_moves = 2
	s.order = {"at":Rules.BASES[seat], "action":"Produce", "seat":seat}
	check(r.produce_shift(s.players[seat].units[0].id, 0), "Pack attack setup")
	Policy.new().resolve(r)
	check(s.phase == "formation" and s.battle.attack_size == 2, "Pack should send two regardless of hidden strength")

func _kit(seat: int) -> void:
	var r := Rules.new(10, 51, false)
	var s := r.state
	var p: Dictionary = s.players[seat]
	var master: Dictionary = p.units[0]
	master.name = "Master Swordsman"
	master.gear = "Battle Axe"
	p.gear = ["Zweihander", "Lance", "Buckler"]
	p.arm = 1
	p.sh = 1
	s.players[1-seat].units[0].at = 0
	s.active = seat
	s.phase = "move"
	s.order = {"at":0, "action":"Mobilize", "seat":seat}
	check(r.move([master.id,p.units[1].id]), "Formation setup")
	var lineup := Policy.new().formation(r,seat)
	check(Gear.items(lineup[0]) == ["Battle Axe","Zweihander","Lance"], "Fill remaining Swordsman slots")
	check(Gear.items(lineup[1]) == ["Buckler"], "Consume each gear once")
	check(lineup[0].arm == 0 and lineup[0].sh == 0 and lineup[1].arm == 1 and lineup[1].sh == 1, "Route tokens past Zweihander")
	check(p.gear.size() == 3 and Gear.items(master) == ["Battle Axe"], "Formation mutated source roster")

func _offers() -> void:
	var r := Rules.new(10,51,false)
	var s := r.state
	s.phase = "shop"
	s.order = {"at":Rules.BASES[0], "action":"Shop", "seat":0}
	s.market.draws = 2
	s.market.offer_source = "Scrap Dealer"
	s.market.fence_offers = ["Lance"]
	Policy.new().resolve(r)
	check(s.players[0].gear == ["Lance"] and s.players[0].water == 2, "Free gear with two fighters")
	r.add_unit(0,"Drifter",Rules.BASES[0])
	s.market.offer_source = "The Fence"
	s.market.fence_offers = ["Warden","Smithy"]
	Policy.new().resolve(r)
	check(s.players[0].units.back().name == "Warden" and s.players[0].water == 1, "Use discounted recruitment cost")

func _budget(multiplier: int) -> void:
	var r := Rules.new(10,51,false)
	r.state.phase = "move"
	r.state.scores = [9,0]
	r.state.order = {"at":0, "action":"Mobilize", "seat":0}
	var ai := AI.new("hard")
	ai.budget_multiplier = multiplier
	ai.resolve_action(r)
	var counts := ai.last_report.map(func(item): return item.samples)
	var finalists := mini(4,counts.size())
	check(counts.count(5 * multiplier) + counts.count(6 * multiplier) == finalists and counts.count(3 * multiplier) == counts.size() - finalists, "Scale screen, reply and adaptive leader worlds together")

func _initialize() -> void:
	for seat in 2:
		_orders(seat)
		_pack(seat,"Drifter")
		_pack(seat,"Mounted Lancer")
		_kit(seat)
	_offers()
	for multiplier in [1,2]: _budget(multiplier)
	if not failures: print("PASS: rollout visibility, packs, formation, offers, search budgets")
	quit(int(failures != 0))
