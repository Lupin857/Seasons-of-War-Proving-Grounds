extends RefCounted

const Effects = preload("res://map/card_effects.gd")
const Memory = preload("res://map/battle_memory.gd")

const Player = preload("res://map/player_state.gd")
const Config = preload("res://map/config.gd")
const State = preload("res://map/game_state.gd")

static func shop_price(state: State, name: String) -> int:
	if state.market.offer_source == "Scrap Dealer" and not state.market.fence_offers.is_empty(): return 0
	var discount := int(not state.market.fence_offers.is_empty() and state.market.offer_source == "The Fence")
	return maxi(0, int(state.cards[name].cost) - discount)

static func can_start_purchase(state: State, seat: int, index: int) -> bool:
	if not state.deployment.is_empty() or state.phase != "shop" or seat != state.active or not state.market.allows(index): return false
	return state.players[seat].water >= shop_price(state, state.market.offer_at(index))

static func buy(state: State, index: int, replace_id := -1) -> bool:
	if not can_start_purchase(state, state.active, index): return false
	var card: Dictionary = state.cards[state.market.offer_at(index)]
	var player: Dictionary = state.players[state.active]
	var cost := shop_price(state, card.name)
	var buyer := Effects.new(state, state.active, "CARD_BOUGHT")
	match card.kind:
		"unit":
			var roster := state.board.at(state.active, state.order.at)
			if roster.size() >= Config.CAP:
				var replacements := roster.filter(func(unit): return unit.id == replace_id)
				if replacements.is_empty(): return false
				Memory.forget(state,state.active,[state.order.at],replacements[0].name == "Drifter")
				state.board.remove_unit(state.active, replacements[0], State.Board.Removal.DISCARD)
			_recruit(state, card)
		"support":
			if player.support.size() >= Config.CAP:
				if replace_id < 0 or replace_id >= player.support.size(): return false
				player.discard.append(player.support.pop_at(replace_id))
			player.support.append(card.name)
		"gear":
			player.gear.append(card.name)
			var slot: int = index - state.market.hand.size()
			if state.market.fence_offers.is_empty() and slot >= 0 and slot < state.market.row.size():
				state.seen_gear[state.active].append(card.name)
	Player.spend_water(player, cost)
	state.market.take(index, state.cards)
	_on_purchase(state, card, buyer)
	state.note = "%s bought %s." % [Config.SEATS[state.active], card.name]
	return true

static func draft(state: State, title: String) -> void:
	var card: Dictionary = state.cards[title]
	var buyer := Effects.new(state, state.active, "CARD_BOUGHT")
	_recruit(state, card)
	_on_purchase(state, card, buyer)

static func _recruit(state: State, card: Dictionary) -> void:
	var recruited := state.board.add_unit(state.active, card.name, state.order.at)
	if card.name == "Pipewalker":
		var options := []
		for i in state.board.fields.size():
			if state.board.control(i) < 0 and state.board.can_deploy(i): options.append(i)
		if not options.is_empty(): state.deployment = {"unit":recruited, "options":options}

static func _on_purchase(state: State, card: Dictionary, buyer: Effects) -> void:
	var player: Dictionary = state.players[state.active]
	buyer.resolve_supports(player.support.size() - 1 if card.kind == "support" else -1)
	match card.name:
		"Recruiter", "Scrap Dealer": state.market.bonus_offer(card.name)
		"Dew Collector": Player.gain_water(player, buyer.production_value())
	if card.kind == "unit":
		Effects.new(state, state.active, "UNIT_BOUGHT").resolve_supports()

static func _sales_open(state: State) -> bool:
	return state.deployment.is_empty() and state.phase == "shop" and state.market.can_sell()

static func can_sell_support(state: State, index: int, title: String) -> bool:
	if not _sales_open(state): return false
	var row: Array = state.players[state.active].support
	return index >= 0 and index < row.size() and row[index] == title

static func sell_support(state: State, index: int, title: String) -> bool:
	if not can_sell_support(state,index,title): return false
	var player: Dictionary = state.players[state.active]
	player.support.remove_at(index)
	# Harvesters have a permanent supply outside the finite shared stock.
	if title != State.Market.HARVESTER: state.market.stock.append(title)
	Player.gain_water(player,1)
	state.note = "Sold %s for 1 water." % title
	return true

static func sale_cost(state: State, unit_id: int) -> int:
	if not _sales_open(state): return 0
	for unit in state.board.at(state.active, Config.BASES[state.active]) + state.players[state.active].recover:
		if unit.id == unit_id:
			var cost := int(state.cards[unit.name].cost)
			if cost in [1,2,3]: return cost
	return 0

static func sell(state: State, unit_id: int, deck_cost: int) -> bool:
	if deck_cost <= 0 or sale_cost(state, unit_id) != deck_cost: return false
	var player: Dictionary = state.players[state.active]
	for unit in state.board.at(state.active, Config.BASES[state.active]) + player.recover:
		if unit.id != unit_id: continue
		Memory.forget(state,state.active,[Memory.RECOVERY if unit in player.recover else unit.at])
		state.board.remove_unit(state.active, unit, State.Board.Removal.SALE)
		state.market.unit_decks[deck_cost-1].append(unit.name)
		var before := int(player.water)
		Player.gain_water(player, 1)
		Effects.new(state, state.active, "UNIT_SOLD").resolve_supports()
		state.note = "Sold %s for %d water." % [unit.name, int(player.water)-before]
		return true
	return false
