extends "res://map_rules.gd"
## Staged adapter only. Resolve native IDs to the existing mirror dictionaries.
## Native owns all transitions. No fixture import or script fallback.
const Client = preload("res://client.gd")
const Query = Client.Query
signal projection_failed(owner)
var client := Client.new()
var failure := ""
var _battle_revision := -1
var _settlement := {}

class NativeDraft extends "res://mobilize_draft.gd":
	const REASONS := ["","None left on the bench.","Remove this unit's gear first.",
		"A Zweihander cannot carry Might or Shields.","Remove Might and Shields before equipping a Zweihander.",
		"Attach tokens and gear to a unit."]
	var _client: Client
	var _session: int
	var _generation: int
	var _revision := -1
	var _snapshot := []
	var _previews := {}

	func _init(host: Client):
		_client = host
		_session = host._id
		_generation = host.formation_generation

	func _current() -> bool:
		return map_battle and _session == _client._id and _generation == _client.formation_generation \
			and _client.state != null and _client.state.phase == "formation" and not _client.is_faulted()

	func attachment_error(n: String, to: int, source: int = -1) -> String:
		if to < 0 or not _current(): return REASONS[5]
		if _revision != _client.revision or _snapshot != deck:
			_revision = _client.revision
			_snapshot = deck.duplicate(true)
			_previews.clear()
		var key := [n,to,source]
		if not _previews.has(key):
			var reply: Variant = _client.preview_attachment(source,to,n,deck)
			_previews[key] = REASONS[reply] if reply is int else ""
		return _previews[key]

	func _change(n: String, source: int, target: int) -> bool:
		if not _current(): return false
		# Never commit a cached hover result. Preserve the editor's references.
		var reply: Variant = _client.preview_attachment(source,target,n,deck)
		if reply is int: return fail(REASONS[reply])
		for i in deck.size():
			var unit: Dictionary = deck[i]
			var row: Array = reply[i]
			unit.arm = row[1]
			unit.sh = row[2]
			if Gear.items(unit) != row[3]:
				Gear.assign(unit,row[3])
				if row[3].is_empty(): unit.erase("gear")
		_previews.clear()
		error = ""
		return true

	func attach(n: String, to: int, source: int = -1) -> bool:
		return to >= 0 and _change(n,source,to)

	func detach(n: String, at: int) -> bool:
		return at >= 0 and _change(n,at,-1)

func make_draft() -> NativeDraft:
	return NativeDraft.new(client)

func _init(goal := 10, seed_value := 0, opening_draft := true, simulation_state: State = null):
	# Enter the base class through its existing-state path. Load the original
	# art and combat definitions, then replace mutable deal data from native.
	super(goal,seed_value,true,State.new(goal,seed_value))
	if simulation_state != null or not opening_draft or seed_value == 0 or goal < 1 or goal > 10000:
		failure = "A native match requires a seeded opening draft and a valid target."
		state = null
		return
	Catalog.load_cards(state,true)
	if not client.open(seed_value,goal,state):
		failure = "Native match initialization failed."
		state = null

func is_ready() -> bool:
	return failure.is_empty() and state != null and is_same(client.state,state) and not client.is_faulted()

func close() -> bool:
	_battle_revision = -1
	_settlement = {}
	state = null
	return client.close()

func _accepted(ok: bool) -> bool:
	if client.is_faulted():
		_projection_failure("Native match projection failed.")
		return false
	return ok

func _projection_failure(message: String) -> void:
	if not failure.is_empty(): return
	# Block commands immediately. Keep the last valid mirror for callbacks
	# already on the stack, until the owning screen releases it in close().
	failure = message
	push_warning(message + " Closing the match to avoid replaying a committed action.")
	projection_failed.emit(self)

func _command(seat: int, action: Array) -> bool:
	return is_ready() and _accepted(client.apply(seat,action))

func _active(action: Array) -> bool:
	return is_ready() and _command(state.active,action)

func _resume_draft() -> void:
	# The native transaction has already resumed the draft when appropriate.
	pass

func add_unit(_seat: int, _name: String, _at: int) -> Dictionary:
	return {}

func can_reorder_supports(seat: int) -> bool:
	return client.query(Query.REORDER,seat) == true

func shop_offers() -> Array:
	var offers: Variant = client.query(Query.OFFERS)
	return offers if offers is Array else []

func shop_price(title: String) -> int:
	var price: Variant = client.query(Query.PRICE,Client.Identity.TITLES.find(title))
	return price if price is int else -1

func can_start_purchase(seat: int, index: int) -> bool:
	return client.query(Query.PURCHASE,seat,index) == true

func sale_cost(unit_id: int) -> int:
	var cost: Variant = client.query(Query.SALE,unit_id)
	return cost if cost is int else 0

func can_sell_support(index: int, title: String) -> bool:
	return client.query(Query.SELL_SUPPORT,index,Client.Identity.TITLES.find(title)) == true

func _units_by_id(ids: Variant, candidates: Array) -> Array:
	if not ids is Array or ids.is_empty(): return []
	var roster := {}
	for unit in candidates:
		if roster.has(unit.id): return []
		roster[unit.id] = unit
	var found := []
	for id in ids:
		if not id is int or not roster.has(id): return []
		found.append(roster[id])
		roster.erase(id)
	return found

func origins(seat: int, destination: int) -> Array:
	if not is_ready() or seat not in [0,1]: return []
	return _units_by_id(client.query(Query.ORIGINS,seat,destination),state.players[seat].units)

func recovering(seat: int) -> Array:
	if not is_ready() or seat not in [0,1]: return []
	var player: Dictionary = state.players[seat]
	return _units_by_id(client.query(Query.RECOVERING,seat),player.units + player.recover)

func can_stage_move(seat: int, destination: int, ids: Array) -> bool:
	return client.query(Query.STAGE,seat,destination,-1,ids) == true

func can_produce_shift(unit_id: int, destination: int) -> bool:
	return client.query(Query.SHIFT,unit_id,destination) == true

func battle_bonuses(seat: int) -> Dictionary:
	var bonus: Variant = client.query(Query.BONUSES,seat)
	return bonus if bonus is Dictionary else {}

func can_place_order(seat: int, action: String, location: int) -> bool:
	return client.query(Query.PLACE,seat,Client.ORDERS.find(action),location) == true

func exposed(seat: int) -> Array:
	var locations: Variant = client.query(Query.EXPOSED,seat)
	return locations if locations is Array else []

func first_chooser() -> int:
	var seat: Variant = client.query(Query.CHOOSER)
	return seat if seat is int else -1

func automatic_starter() -> int:
	var seat: Variant = client.query(Query.STARTER)
	return seat if seat is int else -1

func control(location: int) -> int:
	var seat: Variant = client.query(Query.CONTROL,location)
	return seat if seat is int else -1

func pick_draft(seat: int, index: int) -> bool:
	return _command(seat,["draft",index])

func next_round(keep: Array = [], chooser: int = -1, starter: int = -1) -> bool:
	return is_ready() and _accepted(client.next_round(chooser,starter,keep))

func reorder_support(seat: int, from_slot: int, to_slot: int) -> bool:
	return is_ready() and _accepted(client.reorder_support(seat,from_slot,to_slot))

func draw_units(seat: int, cost: int) -> bool:
	return _command(seat,["draw",cost])

func skip_fence() -> bool:
	return _active(["skip"])

func buy(index: int, replace_id := -1) -> bool:
	return _active(["buy",index,replace_id])

func deploy_pipewalker(location: int) -> bool:
	return _active(["deploy",location])

func sell_support(index: int, title: String) -> bool:
	return _active(["sell_support",index,title])

func sell(unit_id: int, deck_cost := -1) -> bool:
	return _active(["sell",unit_id] if deck_cost == -1 else ["sell",unit_id,deck_cost])

func move(ids: Array, keep: Array = []) -> bool:
	return _active(["move",ids,keep])

func produce_shift(unit_id: int, destination: int) -> bool:
	return _active(["shift",unit_id,destination])

func place_order(seat: int, action: String, location: int) -> bool:
	return _command(seat,["plan",action,location])

func reveal(location: int) -> bool:
	return _active(["reveal",location])

func finish_order() -> void:
	_active(["pass"])

func enter_battle(formations: Array, capture_frames := true) -> Dictionary:
	if not is_ready() or state.phase != "formation": return {}
	if not _accepted(client.enter_battle(formations,capture_frames)): return {}
	if state.phase != "battle" or client.result.is_empty():
		_projection_failure("Native battle result missing.")
		return {}
	_battle_revision = client.revision
	_settlement = client.result.duplicate(true)
	_settlement.erase("losses") # Internal combat counter absent from playback.
	return {"map_mode":true,"first":state.first,"round":state.round_number,"raid":false,
		"raid_attacker":state.battle.attacker,"players":[{"caravan":{}},{"caravan":{}}],
		"labels":SEATS,"scores":state.scores.duplicate(),"phase":"battle",
		"battlefield":state.board.location_name(state.battle.at),"battle":_settlement.duplicate(true)}

func finish_battle(result: Dictionary) -> void:
	if not is_ready() or state.phase != "battle" or client.revision != _battle_revision: return
	if result.is_empty() or result != _settlement: return
	# Never forward caller-supplied casualties, gear or scores to native.
	if _accepted(client.step()):
		_battle_revision = -1
		_settlement = {}
