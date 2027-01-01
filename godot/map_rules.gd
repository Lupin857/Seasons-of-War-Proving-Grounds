extends RefCounted

# Public entry point for a single match. Views and AI read state and submit
# commands here. Rule modules share no mutable data between matches.
const Catalog = preload("res://map/catalog.gd")
const Rounds = preload("res://map/round_rules.gd")
const Shop = preload("res://map/shop_rules.gd")
const Movement = preload("res://map/movement_rules.gd")
const Combat = preload("res://map/combat_rules.gd")
const Orders = preload("res://map/order_rules.gd")
const Config = preload("res://map/config.gd")
const State = preload("res://map/game_state.gd")
const CAP = Config.CAP
const BASES = Config.BASES
const ACTIONS = Config.ACTIONS
const COPIES_PER_ACTION = Config.COPIES_PER_ACTION
const ORDERS_PER_ROUND = Config.ORDERS_PER_ROUND
const SEATS = Config.SEATS

var state: State

func _init(goal := 10, seed_value := 0, opening_draft := true, simulation_state: State = null):
	if simulation_state != null:
		state = simulation_state
		return
	state = State.new(goal, seed_value)
	Catalog.load_cards(state, opening_draft)
	for player in state.players:
		player.water = 2
	if opening_draft:
		state.phase = "draft"
		for i in 4: state.draft.append(state.market.unit_decks[0].pop_front())
	else:
		# Isolated test positions and the layout lab start with known tokens.
		for seat in 2:
			for unit in 2: state.board.add_unit(seat, "Drifter", BASES[seat])
		Rounds.begin_round(state)

func pick_draft(seat: int, index: int) -> bool:
	if state.phase != "draft" or seat != state.active: return false
	if index < 0 or index >= state.draft.size(): return false
	# Reuse the private bonus offer / deployment UI without opening ordinary shopping.
	state.order = {"action":"Draft", "seat":seat, "at":BASES[seat]}
	state.phase = "shop"
	state.market.draws = State.Market.DRAW_COUNT
	Shop.draft(state, state.draft.pop_at(index))
	_resume_draft()
	return true

func _resume_draft() -> void:
	if state.order.get("action") != "Draft": return
	if not state.deployment.is_empty() or not state.market.fence_offers.is_empty(): return
	state.market.close(state.cards)
	state.order.clear()
	state.phase = "draft"
	state.active = 1 - state.active
	if state.draft.is_empty(): Rounds.begin_round(state)

func add_unit(seat: int, name: String, at: int) -> Dictionary:
	return state.board.add_unit(seat, name, at)

func at(seat: int, location: int) -> Array:
	return state.board.at(seat, location)

func control(location: int) -> int:
	return state.board.control(location)

func location_name(location: int) -> String:
	return state.board.location_name(location)

func inspection_glossary() -> Dictionary:
	return Catalog.inspection_glossary(state)

func strongest(units: Array, limit := Config.CAP) -> Array:
	return Catalog.strongest(state, units, limit)

func strength(unit: Dictionary) -> int:
	return Catalog.strength(state, unit)

func recovering(seat: int) -> Array:
	return Rounds.recovering(state, seat)

func first_chooser() -> int:
	return Rounds.first_chooser(state)

func automatic_starter() -> int:
	return Rounds.automatic_starter(state)

func next_round(keep: Array = [], chooser: int = -1, starter: int = -1) -> bool:
	return Rounds.next_round(state, keep, chooser, starter)

func can_reorder_supports(seat: int) -> bool:
	return seat == state.active and state.phase in ["planning", "resolve", "shop"] and state.players[seat].support.size() > 1

func reorder_support(seat: int, from_slot: int, to_slot: int) -> bool:
	if not can_reorder_supports(seat): return false
	var row: Array = state.players[seat].support
	if from_slot < 0 or to_slot < 0 or from_slot >= row.size() or to_slot >= row.size(): return false
	if from_slot == to_slot: return false
	var card = row.pop_at(from_slot)
	row.insert(to_slot, card)
	return true

func draw_units(seat: int, cost: int) -> bool:
	if state.phase != "shop" or state.active != seat: return false
	return state.market.draw_pair(cost)

func skip_fence() -> bool:
	if state.phase != "shop" or state.market.fence_offers.is_empty(): return false
	state.market.finish_fence(state.cards)
	_resume_draft()
	return true

func shop_offers() -> Array:
	return state.market.offers() if state.phase == "shop" else []

func shop_price(name: String) -> int:
	return Shop.shop_price(state, name)

func can_start_purchase(seat: int, index: int) -> bool:
	return Shop.can_start_purchase(state, seat, index)

func buy(index: int, replace_id := -1) -> bool:
	if not Shop.buy(state, index, replace_id): return false
	_resume_draft()
	return true

func deploy_pipewalker(location: int) -> bool:
	if state.phase != "shop" or state.deployment.is_empty(): return false
	if location != -1:
		if location not in state.deployment.options or control(location) >= 0: return false
		state.deployment.unit.at = location
	state.deployment.clear()
	_resume_draft()
	return true

func sale_cost(unit_id: int) -> int:
	return Shop.sale_cost(state, unit_id)

func can_sell_support(index: int, title: String) -> bool:
	return Shop.can_sell_support(state,index,title)

func sell_support(index: int, title: String) -> bool:
	return Shop.sell_support(state,index,title)

func sell(unit_id: int, deck_cost := -1) -> bool:
	return Shop.sell(state, unit_id, sale_cost(unit_id) if deck_cost == -1 else deck_cost)

func origins(seat: int, destination: int) -> Array:
	return Movement.origins(state, seat, destination)

func can_stage_move(seat: int, destination: int, ids: Array) -> bool:
	return Movement.can_stage_move(state, seat, destination, ids)

func move(ids: Array, keep: Array = []) -> bool:
	return Movement.move(state, ids, keep)

func can_produce_shift(unit_id: int, destination: int) -> bool:
	return Movement.can_produce_shift(state, unit_id, destination)

func produce_shift(unit_id: int, destination: int) -> bool:
	return Movement.produce_shift(state, unit_id, destination)

func battle_bonuses(seat: int) -> Dictionary:
	return Combat.battle_bonuses(state, seat)

func enter_battle(formations: Array, capture_frames := true) -> Dictionary:
	return Combat.enter_battle(state, formations, capture_frames)

func finish_battle(result: Dictionary) -> void:
	Combat.finish_battle(state, result)

func can_place_order(seat: int, action: String, location: int) -> bool:
	return Orders.can_place_order(state, seat, action, location)

func place_order(seat: int, action: String, location: int) -> bool:
	return Orders.place_order(state, seat, action, location)

func exposed(seat: int) -> Array:
	return Orders.exposed(state, seat)

func reveal(location: int) -> bool:
	return Orders.reveal(state, location)

func finish_order() -> void:
	if state.order.get("action") != "Draft": Orders.finish_order(state)
