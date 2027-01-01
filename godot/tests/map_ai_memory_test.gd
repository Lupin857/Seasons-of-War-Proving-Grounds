extends SceneTree

const Rules = preload("res://map_rules.gd")
const World = preload("res://map/ai_world.gd")
const Memory = preload("res://map/battle_memory.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ",message)
		failures += 1

func _exercise(owner: int) -> void:
	var game := Rules.new(10,89,false)
	var state := game.state
	var viewer := 1-owner
	var base: int = Rules.BASES[owner]
	var army: Dictionary = state.players[owner]
	state.market.unit_decks[0].erase("Drill Instructor")
	state.market.unit_decks[0].erase("Slinger")
	var fighter := game.add_unit(owner,"Drill Instructor",base)
	var reserve := game.add_unit(owner,"Slinger",base)
	state.players[viewer].units[0].at = 0
	army.support.append("Drifter Camp")
	state.active = owner
	state.phase = "move"
	state.order = {"action":"Mobilize","at":0,"seat":owner}
	check(game.move([fighter.id]),"Set up contested formation")
	check(state.sightings[owner].is_empty(),"No sightings before reveal")
	var world := World.sample(state,97,viewer)
	check(world.active == owner and world.battle.armies[owner].size() == 2,"Attacker and temporary summon rebuilt")
	var fork := World.fork(world)
	check(fork.battle.armies[owner].size() == 2,"No duplicate summons")
	fork.battle.armies[owner][0].gear = "Katana"
	check(fork.players[owner].units[2].gear == "Katana" and world.players[owner].units[2].gear == "" and fighter.gear == "", "Armies link to fork only")
	fighter.name = "Slinger"
	reserve.name = "Drill Instructor"
	state.battle.bonuses[owner].arm = 900
	var concealed := World.sample(state,97,viewer)
	check(world.battle == concealed.battle,"No hidden identity or precomputed bonus leak")
	fighter.name = "Drill Instructor"
	reserve.name = "Slinger"
	state.market.stock.erase("Katana")
	# Supply a fixed public result, independent of combat balance.
	state.phase = "battle"
	var result := {"winner":owner,"map_survivors":[[],[]],"reason":"Memory fixture"}
	result.map_survivors[owner].append({"map_id":fighter.id,"gear":"Katana"})
	game.finish_battle(result)
	var live := hash([state.sightings,state.players,state.rng.state])
	for key in range(1,17):
		var sample := World.sample(state,key,viewer)
		var known: Dictionary = sample.board.at(owner,0).front()
		check(known.name == "Drill Instructor" and known.gear == "Katana","Lone survivor and visible gear remembered")
		# The unknown reserve can legally be the second Instructor.
		var unseen: Array = sample.players[owner].units.filter(func(u): return u.at == base and u.name == "Drill Instructor")
		check(sample.market.unit_decks[0].count("Drill Instructor")+unseen.size() == 1,"Remembered unit removed exactly once")
		check(sample.market.stock.count("Katana")+sample.market.row.count("Katana") == 1,"Carried gear removed exactly once")
		check(sample.players[owner].units[0].name == "Drifter","Distinct token reverse retained")
		var other := World.fork(sample)
		other.sightings[owner].clear()
		check(not sample.sightings[owner].is_empty(),"Independent observation copies")
	check(live == hash([state.sightings,state.players,state.rng.state]),"No mutation during sampling")
	# Give the reserve a prior public sighting. Without one its private
	# identity is unknown and should not be forced into the sample.
	state.sightings[owner].append({"places":[base],"faces":[{"name":"Slinger","items":[]}]})
	# Move a single known card, then merge with an ordinary back and split.
	state.active = owner
	state.phase = "produce_move"
	state.produce_moves = 4
	check(game.produce_shift(fighter.id,1),"Follow a visible crossing")
	check(World.sample(state,13,viewer).board.at(owner,1)[0].name == "Drill Instructor","Tracked across crossing")
	state.pack_route.clear()
	check(game.produce_shift(fighter.id,0),"Return to edge")
	check(game.produce_shift(reserve.id,0),"Opaque backs mix")
	state.pack_route.clear()
	check(game.produce_shift(fighter.id,1),"Mixed group splits")
	var seen := {}
	for key in range(1,65):
		var sample := World.sample(state,key,viewer)
		var left: Dictionary = sample.board.at(owner,0)[0]
		var right: Dictionary = sample.board.at(owner,1)[0]
		seen[left.name] = true
		check(left.name != right.name and "Drill Instructor" in [left.name,right.name] and "Slinger" in [left.name,right.name],"Draw both faces without replacement")
		check((left.gear == "Katana") == (left.name == "Drill Instructor"),"Gear follows the observation")
	check(seen.size() == 2,"After mixing, neither hidden ID fixes the location")
	Memory.forget(state,owner,[0])
	check(state.sightings[owner].is_empty(),"Unseen removal drops affected group")

func _market(owner: int) -> void:
	var game := Rules.new(10,89,false)
	var s := game.state
	var viewer := 1-owner
	s.active = owner
	s.phase = "shop"
	s.order = {"action":"Shop","at":Rules.BASES[owner],"seat":owner}
	s.market.open(false,0)
	s.market.draws = 2
	s.market.stock.append_array(s.market.row)
	s.market.stock.erase("Katana")
	s.market.row = ["Katana"]
	s.market.unit_decks[0].erase("Slinger")
	s.market.hand = ["Slinger"]
	check(game.buy(1),"Public gear purchased past private unit offer")
	check(s.seen_gear[owner] == ["Katana"],"Public purchase remembered")
	s.market.offer_source = "The Fence"
	s.market.fence_offers = ["Lance"]
	s.market.stock.erase("Lance")
	var hidden := World.sample(s,11,viewer)
	check(hidden.market.hand.is_empty() and hidden.market.fence_offers.is_empty(),"Rival offers stay hidden")
	check(game.buy(0),"Private Fence gear purchased")
	check(s.seen_gear[owner] == ["Katana"],"Private purchase not recorded")
	game.finish_order()
	var sample := World.sample(s,12,viewer)
	check(sample.players[owner].gear.size() == 2 and "Katana" in sample.players[owner].gear,"Public and unknown spares coexist")
	check(sample.players[owner].gear.count("Katana")+sample.market.stock.count("Katana")+sample.market.row.count("Katana") == 2,"Spare supply conserved")
	s.players[owner].gear[1] = "Buckler"
	check(World.sample(s,12,viewer).players == sample.players,"Private gear swap cannot alter sample")
	s.players[owner].gear[1] = "Lance"
	var fork := World.fork(sample)
	fork.seen_gear[owner].clear()
	check(sample.seen_gear[owner] == ["Katana"] and s.seen_gear[owner] == ["Katana"],"Independent spare memory")
	s.market.unit_decks[0].erase("Drill Instructor")
	var fighter := game.add_unit(owner,"Drill Instructor",Rules.BASES[owner])
	s.players[viewer].units[0].at = 0
	s.active = owner
	s.phase = "move"
	s.order = {"action":"Mobilize","at":0,"seat":owner}
	check(game.move([fighter.id]),"Spare gear battle")
	var lineups := [[],[]]
	for seat in 2:
		var unit: Dictionary = s.battle.armies[seat].front()
		lineups[seat].append({"map_id":unit.id,"name":unit.name,"arm":0,"sh":0,"gear":"Katana" if seat == owner else ""})
	var playback := game.enter_battle(lineups)
	check(s.seen_gear[owner].is_empty() and s.players[owner].gear == ["Lance"],"Revealed gear no longer counted as spare")
	game.finish_battle(playback.battle)
	var after := World.sample(s,17,viewer)
	var copies: int = after.market.stock.count("Katana")+after.market.row.count("Katana")+after.players[owner].gear.count("Katana")
	for unit in after.players[owner].units + after.players[owner].recover:
		if unit.gear == "Katana": copies += 1
	check(copies == 2,"Public purchase is counted once after battle")

func _tokens(owner: int, summoned: bool) -> void:
	var game := Rules.new(10,89,false)
	var s := game.state
	var viewer := 1-owner
	var army: Dictionary = s.players[owner]
	s.players[viewer].units[0].at = 0
	if summoned: army.support.append("Drifter Camp")
	s.active = owner
	s.phase = "move"
	s.order = {"action":"Mobilize","at":0,"seat":owner}
	check(game.move([army.units[0].id]),"Drifter attacks")
	var fighter: Dictionary = s.battle.armies[owner].back()
	check((fighter.id < 0) == summoned,"Correct token origin")
	s.market.stock.erase("Katana")
	s.phase = "battle"
	var result := {"winner":owner,"map_survivors":[[],[]],"reason":"Token fixture"}
	result.map_survivors[owner].append({"map_id":fighter.id,"gear":"Katana"})
	game.finish_battle(result)
	s.active = owner
	s.phase = "produce_move"
	s.produce_moves = 2
	check(game.produce_shift(s.board.at(owner,0)[0].id,1),"Track token moving alone")
	var sample := World.sample(s,5,viewer)
	check(sample.board.at(owner,1)[0].gear == "Katana","Token keeps public equipment")
	check(sample.market.stock.count("Katana")+sample.market.row.count("Katana") == 1,"Token equipment removed exactly once")
	s.board.at(owner,1)[0].gear = "Lance"
	check(World.sample(s,5,viewer).players == sample.players,"Private mutation cannot rewrite public evidence")

func _deployment(owner: int) -> void:
	var game := Rules.new(10,89,false)
	var s := game.state
	s.active = owner
	s.phase = "shop"
	s.market.unit_decks[0].erase("Pipewalker")
	var walker := game.add_unit(owner,"Pipewalker",Rules.BASES[owner])
	s.deployment = {"unit":walker,"options":[0,1]}
	var own := World.fork(World.sample(s,3,owner))
	check(is_same(own.deployment.unit,own.players[owner].units.back()),"Own deployment relinked to fork")
	check(World.sample(s,3,1-owner).deployment.is_empty(),"Rival cannot see deployment ID or options")

func _initialize() -> void:
	for seat in 2:
		_deployment(seat)
		_tokens(seat,false)
		_tokens(seat,true)
		_exercise(seat)
		_market(seat)
	if failures == 0: print("PASS public battle observations, formation relinking, mixing and stock")
	quit(int(failures > 0))

