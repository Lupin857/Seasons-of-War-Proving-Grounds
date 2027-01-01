extends SceneTree

const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Gear = preload("res://map/equipment.gd")
const Policy = preload("res://map/ai_policy.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL " + label)
		failures += 1

func _initialize() -> void:
	call_deferred("_run")

func _setup(viewer: int, many: bool) -> Rules:
	var game := Rules.new(10, 7, false)
	var s := game.state
	s.phase = "move"
	s.active = 1-viewer
	s.order = {"at":0,"action":"Mobilize","seat":s.active}
	var own: Dictionary = s.players[viewer]
	var other: Dictionary = s.players[s.active]
	own.units[0].at = 0
	own.arm = 1
	if many:
		own.units[0].name = "Master Swordsman"
		own.units[0].gear = "Battle Axe"
		own.units[1].at = 0
		own.gear = ["Zweihander","Lance","Buckler"]
		own.sh = 2
		other.units[0].name = "Slinger"
		other.gear = ["Lance"]
		s.market.unit_decks[0].erase("Slinger")
	else:
		s.scores = [9,9]
	check(game.move([other.units[0].id]),"Stage opposing attack")
	return game

func _options(viewer: int) -> void:
	var game := _setup(viewer,true)
	var s := game.state
	var ai := AI.new()
	ai.fast = true
	var stamp := hash([s.players,s.battle,s.rng.state,s.board.stacks,s.scores,s.phase,s.sightings])
	var chosen := ai.formation(game,viewer)
	check(hash([s.players,s.battle,s.rng.state,s.board.stacks,s.scores,s.phase,s.sightings]) == stamp,"No live state mutations")
	var original := ai.last_report.duplicate(true)
	var leaders := []
	var assignments := []
	var token_plans := []
	for item in original:
		var draft: Array = item.action[1]
		var inventory := ["Battle Axe","Zweihander","Lance","Buckler"]
		var ids: Array = s.battle.armies[viewer].map(func(unit): return unit.id)
		var arm := 0
		var sh := 0
		for u in draft:
			check(u.map_id in ids,"Own committed fighters only")
			ids.erase(u.map_id)
			var carried := Gear.items(u)
			check(carried.size() <= Gear.capacity(u),"Respect every gear slot")
			check("Zweihander" not in carried or (u.arm == 0 and u.sh == 0),"Zweihander blocks tokens")
			for name in carried:
				check(name in inventory,"Never duplicate equipment")
				inventory.erase(name)
			arm += u.arm
			sh += u.sh
		check(ids.is_empty() and arm <= 1 and sh <= 2,"Committed fighters and token limits")
		if draft[0].map_id not in leaders: leaders.append(draft[0].map_id)
		var kit := draft.map(func(u): return Gear.items(u))
		if kit not in assignments: assignments.append(kit)
		var tokens := draft.map(func(u): return [u.arm,u.sh])
		if tokens not in token_plans: token_plans.append(tokens)
	check(leaders.size() == 2 and assignments.size() > 2 and token_plans.size() > 2,"Search order, gear and token alternatives")
	s.players[1-viewer].units[0].name = "Sellsword"
	s.players[1-viewer].gear = ["Buckler"]
	s.market.stock.reverse()
	check(chosen == ai.formation(game,viewer) and ai.last_report == original,"Private rival cards do not change search")

func _run() -> void:
	var start := Time.get_ticks_usec()
	for viewer in 2:
		_options(viewer)
		var game := _setup(viewer,false)
		var ai := AI.new()
		var deck := ai.formation(game,viewer)
		var original := ai.last_report.duplicate(true)
		check(deck[0].arm == 1 and original.size() == 2,"Win the last field instead of holding Might")
		check(original.any(func(item): return item.deep_terminal > 0 and item.quick_wins > 0),"Compare terminal outcomes")
		await ai.think(game,self,viewer)
		check(deck == ai.formation(game,viewer) and ai.last_report == original,"Live and synchronous formation agree")
		var pair := [[],[]]
		pair[viewer] = deck
		pair[1-viewer] = Policy.new().formation(game,1-viewer)
		var playback := game.enter_battle(pair)
		game.finish_battle(playback.battle)
		check(game.state.winner == viewer,"Chosen defense wins through shared combat")
	print("Formation fixtures elapsed us ", Time.get_ticks_usec()-start)
	if failures == 0: print("PASS Map formation search, visibility, inventory and terminals")
	quit(int(failures != 0))
