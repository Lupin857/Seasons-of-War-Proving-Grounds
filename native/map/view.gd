extends RefCounted
## Trusted private session only. Apply a decoded view_bytes packet to an
## existing catalog-initialized State. Never expose the packet to a policy
## or bypass the viewer when presenting hidden cards and orders.
const State = preload("res://map/game_state.gd")

# Only a validated native snapshot installs this market. Ordinary fixtures
# retain their own mutable Market and the original reference predicates.
class NativeMarket extends "res://map/market.gd":
	var offers_ready := false
	var sales_open := false
	var draw_allowed := [false,false,false]

	func ready() -> bool:
		return offers_ready

	func can_sell() -> bool:
		return sales_open

	func can_draw(cost: int) -> bool:
		return cost >= 1 and cost <= draw_allowed.size() and draw_allowed[cost-1]

# The wire format in view.hpp and ai/keys.hpp has no object references.
# A one-element array describes its entries, a second element fixes its size.
const UNIT := {"id":TYPE_INT,"name":TYPE_STRING,"at":"place","gear":TYPE_STRING}
const EQUIPPED := {"id":TYPE_INT,"name":TYPE_STRING,"at":"place","gear":TYPE_STRING,"extra_gear":[TYPE_STRING]}
const POOL := {"Shop":TYPE_INT,"Mobilize":TYPE_INT,"Produce":TYPE_INT}
const ORDER := {"action":TYPE_STRING,"seat":"seat","at":"place"}
const PACK := {"action":TYPE_STRING,"seat":"seat","at":"place","pack_home":"place","pack_origin":"place","pack_limit":TYPE_INT}
const PLAYER := {"water":TYPE_INT,"arm":TYPE_INT,"sh":TYPE_INT,"orders":"pool",
	"units":["unit"],"recover":["unit"],"support":[TYPE_STRING],"gear":[TYPE_STRING],"discard":[TYPE_STRING]}
const BOARD := {"next_id":TYPE_INT,"stacks":[["order"],5],
	"fields":[{"name":TYPE_STRING,"art":TYPE_STRING,"effect":TYPE_STRING,"vp":TYPE_FLOAT},3]}
const MARKET := {"unit_decks":[[TYPE_STRING],3],"stock":[TYPE_STRING],"hand":[TYPE_STRING],
	"offers_ready":TYPE_BOOL,"sales_open":TYPE_BOOL,"draw_allowed":[TYPE_BOOL,3],
	"row":[TYPE_STRING],"gear_names":[TYPE_STRING],"draws":TYPE_INT,"unit_buys":TYPE_INT,
	"market_buys":TYPE_INT,"fallback":TYPE_BOOL,"workshop":TYPE_BOOL,"fence_count":TYPE_INT,
	"offer_source":TYPE_STRING,"fence_offers":[TYPE_STRING],"pending_offers":[TYPE_STRING]}
const ENCOUNTER := {"at":"field","attacker":"seat","attack_size":TYPE_INT,"armies":[["unit"],2],
	"bonuses":[{"arm":TYPE_INT,"sh":TYPE_INT},2]}
const FIGHTER := {"uid":TYPE_INT,"map_id":TYPE_INT,"name":TYPE_STRING,"copy":TYPE_STRING,
	"pow":TYPE_INT,"lvl":TYPE_INT,"dmg":TYPE_INT,"gear":TYPE_STRING,"extra_gear":[TYPE_STRING],
	"arm":TYPE_INT,"sh":TYPE_INT,"tr":TYPE_INT,"sp":[TYPE_INT,0],"sw":TYPE_INT}
const FRAME := {"label":TYPE_STRING,"kind":TYPE_STRING,"lines":[TYPE_STRING],
	"events":[{"kind":TYPE_STRING,"from_uid":TYPE_INT,"to_uid":TYPE_INT,"value":TYPE_INT,"text":TYPE_STRING}],
	"moves":[{"uid":TYPE_INT,"seat":TYPE_INT,"kind":TYPE_STRING,"from":TYPE_STRING,"to":TYPE_STRING,"index":TYPE_INT}],
	"notes":[{"source":TYPE_STRING,"uid":TYPE_INT,"seat":TYPE_INT,"level":TYPE_INT,"targets":[TYPE_INT],"kind":TYPE_STRING,"copy":TYPE_STRING}],
	"snap":[{"charge":"charge","deck":[FIGHTER],"grave":[FIGHTER],"tail":[TYPE_INT,0],"sil":TYPE_INT},2]}
const RESULT := {"winner":"winner","reason":TYPE_STRING,"left":[TYPE_INT,2],"water":[TYPE_INT,2],
	"losses":[TYPE_INT,2],"defeated_gear":"equipment","discarded":"equipment","frames":[FRAME],
	"map_survivors":[[{"map_id":TYPE_INT,"gear":TYPE_STRING,"extra_gear":[TYPE_STRING]}],2]}
const FACE := {"name":TYPE_STRING,"items":[TYPE_STRING]}
const SIGHTING := {"places":[TYPE_INT],"faces":[FACE]}
const TOKEN_SIGHTING := {"places":[TYPE_INT],"faces":[FACE],"token":TYPE_BOOL}
const DEPLOY := {"unit":"unit","options":["field"]}
const ROUTE := {"from":"place","to":"place"}
const ROOT := {"phase":TYPE_STRING,"target":TYPE_INT,"round_number":TYPE_INT,"active":"seat",
	"first":"seat","winner":"winner","scores":[TYPE_INT,2],"draft":[TYPE_STRING],"board":BOARD,
	"players":[PLAYER,2],"memory":TYPE_ARRAY,"order":TYPE_DICTIONARY,"produce_moves":TYPE_INT,
	"workshop_buys":TYPE_INT,"pack_route":TYPE_DICTIONARY,"deployment":TYPE_DICTIONARY,
	"effect_log":[{"trigger":TYPE_STRING,"seat":"seat","source":TYPE_STRING,"type":TYPE_STRING,"amount":TYPE_INT}],
	"battle":TYPE_DICTIONARY,"round_points":[{"at":"field","seat":"winner","points":TYPE_INT}],
	"market":MARKET,"rng_state":TYPE_INT,"note":TYPE_STRING,"result":TYPE_DICTIONARY}

static func _shape(value: Variant, spec: Variant) -> bool:
	if spec is int: return typeof(value) == spec
	if spec is Array:
		if not value is Array or (spec.size() == 2 and value.size() != spec[1]): return false
		for child in value:
			if not _shape(child,spec[0]): return false
		return true
	if spec is Dictionary:
		if not value is Dictionary or value.size() != spec.size(): return false
		for key in spec:
			if not value.has(key) or not _shape(value[key],spec[key]): return false
		return true
	match spec:
		"seat": return value is int and value in [0,1]
		"winner": return value is int and value in [-1,0,1]
		"place": return value is int and value >= 0 and value < 5
		"field": return value is int and value >= 0 and value < 3
		"unit": return value is Dictionary and _shape(value,EQUIPPED if value.has("extra_gear") else UNIT)
		"charge": return value == null or _shape(value,FIGHTER)
		"order": return value is Dictionary and _shape(value,PACK if value.has("pack_home") else ORDER) and value.action in ["Shop","Mobilize","Produce","Draft"]
		"equipment":
			if not value is Dictionary: return false
			for id in value:
				if not id is int or not _shape(value[id],[TYPE_STRING]): return false
			return true
		"pool": return value is Dictionary and (value.is_empty() or _shape(value,POOL))
		"sighting": return value is Dictionary and _shape(value,TOKEN_SIGHTING if value.has("token") else SIGHTING)
	return false

static func _valid(data: Dictionary) -> bool:
	if not _shape(data,ROOT) or data.memory.size() != 3: return false
	if data.phase not in ["draft","planning","resolve","shop","move","produce_move","formation","battle","score"]: return false
	if not _shape(data.memory[0],[["sighting"],2]) or not _shape(data.memory[1],[[TYPE_STRING],2]): return false
	if not _shape(data.memory[2],["pool",2]): return false
	if not data.pack_route.is_empty() and not _shape(data.pack_route,ROUTE): return false
	if not data.order.is_empty() and not _shape(data.order,"order"): return false
	if not data.deployment.is_empty() and not _shape(data.deployment,DEPLOY): return false
	if data.phase in ["formation","battle"]:
		if not _shape(data.battle,ENCOUNTER): return false
	elif not data.battle.is_empty(): return false
	if data.phase == "battle":
		if not _shape(data.result,RESULT): return false
	elif not data.result.is_empty(): return false
	return _linked(data)

static func _replace(current: Dictionary, incoming: Dictionary) -> void:
	current.clear()
	current.merge(incoming)

static func _units(player: Dictionary) -> Array:
	return player.units + player.recover

# Check the ID links before touching the live mirror. Summons are temporary
# and negative IDs are local to each side of one encounter.
static func _linked(data: Dictionary) -> bool:
	var roster := [{},{}]
	var ids := {}
	for seat in 2:
		for unit in _units(data.players[seat]):
			if unit.id <= 0 or unit.id > data.board.next_id or ids.has(unit.id): return false
			ids[unit.id] = true
		for unit in data.players[seat].units: roster[seat][unit.id] = unit
	if not data.deployment.is_empty():
		var deployed: Dictionary = data.deployment.unit
		if roster[data.active].get(deployed.id) != deployed: return false
	if not data.battle.is_empty():
		for seat in 2:
			var committed := {}
			for unit in data.battle.armies[seat]:
				if committed.has(unit.id): return false
				committed[unit.id] = true
				if unit.id >= 0 and roster[seat].get(unit.id) != unit: return false
	return true

static func _roster(player: Dictionary, incoming: Dictionary, live: Dictionary) -> void:
	for key in ["water","arm","sh"]: player[key] = incoming[key]
	for key in ["support","gear","discard"]: player[key].assign(incoming[key])
	_replace(player.orders,incoming.orders)
	for zone in ["units","recover"]:
		var roster: Array = player[zone]
		roster.clear()
		for card in incoming[zone]:
			var unit: Dictionary = live.get(card.id,{})
			_replace(unit,card)
			live[card.id] = unit
			roster.append(unit)

static func _battle(state: State, incoming: Dictionary, live: Dictionary) -> void:
	if incoming.is_empty():
		state.battle.clear()
		return
	if state.battle.is_empty():
		state.battle.merge({"at":0,"attacker":0,"armies":[[],[]],"bonuses":[],"attack_size":0})
	for key in ["at","attacker","attack_size"]: state.battle[key] = incoming[key]
	state.battle.bonuses.assign(incoming.bonuses)
	for seat in 2:
		var army: Array = state.battle.armies[seat]
		var summons := {}
		for old in army:
			if old.id < 0: summons[old.id] = old
		army.clear()
		for card in incoming.armies[seat]:
			if card.id >= 0:
				army.append(live[card.id])
			else:
				var token: Dictionary = summons.get(card.id,{})
				_replace(token,card)
				army.append(token)

static func apply(state: State, data: Variant) -> bool:
	if state == null or not data is Dictionary or not _valid(data): return false
	var live := {}
	for player in state.players:
		for unit in _units(player): live[unit.id] = unit
	for seat in 2:
		_roster(state.players[seat],data.players[seat],live)
		state.sightings[seat].assign(data.memory[0][seat])
		state.seen_gear[seat].assign(data.memory[1][seat])
		_replace(state.unrevealed_orders[seat],data.memory[2][seat])
	state.board.next_id = data.board.next_id
	if state.board.fields != data.board.fields: state.board.fields.assign(data.board.fields)
	for at in 5: state.board.stacks[at].assign(data.board.stacks[at])
	for key in ["target","round_number","first","active","phase","winner","note","produce_moves","workshop_buys"]:
		state.set(key,data[key])
	for key in ["scores","draft","round_points","effect_log"]: state.get(key).assign(data[key])
	_replace(state.order,data.order)
	_replace(state.pack_route,data.pack_route)
	_replace(state.deployment,data.deployment)
	if not state.deployment.is_empty(): state.deployment.unit = live[state.deployment.unit.id]
	_battle(state,data.battle,live)
	if not state.market is NativeMarket: state.market = NativeMarket.new()
	for tier in 3: state.market.unit_decks[tier].assign(data.market.unit_decks[tier])
	for key in ["stock","row","gear_names","hand","fence_offers","pending_offers","draw_allowed"]:
		state.market.get(key).assign(data.market[key])
	for key in ["draws","unit_buys","market_buys","fallback","workshop","fence_count","offer_source","offers_ready","sales_open"]:
		state.market.set(key,data.market[key])
	state.rng.state = data.rng_state
	return true
