extends RefCounted
## Private local host only. The mirror contains both seats' private cards.
## Keep this object on the main thread. Workers receive only a read request.
const View = preload("res://view.gd")
const State = preload("res://map/game_state.gd")
const Identity = preload("res://identity.gd")
const KINDS := ["draft","plan","reveal","draw","buy","sell","sell_support","shift","move","pass","skip","deploy"]
const ORDERS := ["Shop","Mobilize","Produce"]
const LEVELS := ["easy","normal","hard"]
enum Query { REORDER, OFFERS, PRICE, PURCHASE, SALE, SELL_SUPPORT, ORIGINS, STAGE,
	SHIFT, BONUSES, PLACE, EXPOSED, CHOOSER, STARTER, CONTROL, RECOVERING }

var state: State
var result := {}
var revision := 0
var formation_generation := 0
var _id := 0
var _faulted := false
var _thread: Thread
var _seat := -1
var _stamp := -1
var _choice := []

static func _send(packet: PackedInt32Array) -> PackedInt32Array:
	return ClassDB.class_call_static(&"OasisMap",&"resolve",packet)

func _request(op: int, args := []) -> PackedInt32Array:
	if _id <= 0 or (_faulted and op != 1): return PackedInt32Array()
	for value in args:
		if not value is int or value < -2147483648 or value > 2147483647: return PackedInt32Array()
	return _send(PackedInt32Array([1,op,_id,revision]+args))

func open(seed_value: int, target := 10, existing: State = null) -> bool:
	if _id or not seed_value or target < 1 or target > 10000: return false
	if not ClassDB.class_exists(&"OasisMap"): return false
	if not ClassDB.class_has_method(&"OasisMap",&"fingerprint") or not ClassDB.class_has_method(&"OasisMap",&"resolve"): return false
	if ClassDB.class_call_static(&"OasisMap",&"fingerprint") != Identity.FINGERPRINT: return false
	if existing != null and not existing.cards.is_empty() and existing.cards.keys() != Identity.TITLES: return false
	var low := seed_value & 0xffffffff
	if low >= 0x80000000: low -= 0x100000000
	var packet := _send(PackedInt32Array([1,0,low,seed_value >> 32,target]))
	if packet.size() != 2 or packet[0] <= 0 or packet[1] != 0: return false
	_id = packet[0]
	revision = 0
	state = existing if existing != null else State.new(target,seed_value)
	state.rng.seed = seed_value
	if refresh(): return true
	close()
	return false

func close() -> bool:
	cancel_choice()
	var released := _id == 0 or _request(1) == PackedInt32Array([_id,revision])
	_id = 0
	_faulted = false
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	state = null
	result = {}
	return released

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _id: close()

func _decode(packet: PackedInt32Array) -> Variant:
	if packet.size() <= 2 or packet[0] != _id or packet[1] != revision: return null
	return bytes_to_var(packet.slice(2).to_byte_array())

func refresh() -> bool:
	var data: Variant = _decode(_request(2))
	var forming := state != null and state.phase == "formation"
	if not data is Dictionary or not View.apply(state,data): return false
	# The mirror reuses its battle dictionary across encounters. Settings
	# can advance revision without replacing the active formation.
	if not forming and state.phase == "formation": formation_generation += 1
	result = data.result
	return true

func is_faulted() -> bool:
	return _faulted

# Read-only requests neither invalidate a pending choice nor advance revision.
# Return null on a closed session, bad request, stale reply or wrong result type.
func query(kind: int, a := -1, b := -1, c := -1, ids := []) -> Variant:
	if kind < 0 or kind > Query.RECOVERING or ids.size() > 5: return null
	if kind != Query.STAGE and not ids.is_empty(): return null
	var value: Variant = _decode(_request(12,[kind,a,b,c,ids.size()] + ids))
	match kind:
		Query.OFFERS, Query.ORIGINS, Query.EXPOSED, Query.RECOVERING:
			if not value is Array: return null
			for entry in value:
				if kind == Query.OFFERS:
					if not entry is String or entry not in Identity.TITLES: return null
				elif not entry is int: return null
			return value
		Query.BONUSES:
			if value is Dictionary and value.get("arm") is int and value.get("sh") is int: return value
		Query.PRICE, Query.SALE, Query.CHOOSER, Query.STARTER, Query.CONTROL:
			if value is int: return value
		_:
			if value is bool: return value
	return null

func _commit(op: int, args := []) -> bool:
	if _request(op,args) != PackedInt32Array([_id,revision+1]): return false
	revision += 1
	cancel_choice()
	if refresh(): return true
	# The native match advanced. Only release is safe until the owner closes.
	_faulted = true
	state = null
	result = {}
	return false

func configure(seat: int, level: String, fast := false, tree := false, blocks := 1) -> bool:
	return _commit(3,[seat,LEVELS.find(level),int(fast),int(tree),blocks])

func step() -> bool:
	return _commit(4)

func _accept(packet: PackedInt32Array) -> Array:
	if _stamp != revision: return []
	var action: Variant = _decode(packet)
	if not action is Array: return []
	_choice = action
	return _choice.duplicate(true)

func choose(seat: int) -> Array:
	if _thread != null or seat not in [0,1] or not _id or _faulted: return []
	cancel_choice()
	_seat = seat
	_stamp = revision
	return _accept(_request(5,[seat]))

func begin_choice(seat: int) -> bool:
	if _thread != null or seat not in [0,1] or not _id or _faulted: return false
	cancel_choice()
	_seat = seat
	_stamp = revision
	_thread = Thread.new()
	if _thread.start(_send.bind(PackedInt32Array([1,5,_id,revision,seat]))) == OK: return true
	_thread = null
	cancel_choice()
	return false

func choice_running() -> bool:
	return _thread != null and _thread.is_alive()

# Call once the worker stops, even after cancellation, to reclaim the thread.
func finish_choice() -> Array:
	if _thread == null or choice_running(): return []
	var packet: PackedInt32Array = _thread.wait_to_finish()
	_thread = null
	return _accept(packet)

# Native work is read-only. Discard its eventual answer without blocking.
func cancel_choice() -> void:
	_stamp = -1
	_seat = -1
	_choice = []

func commit_choice(keep := []) -> bool:
	if _stamp != revision or _choice.is_empty(): return false
	if _choice[0] == "starter": return next_round(_seat,_choice[1],keep)
	if _choice[0] == "formation": return submit_formation(_seat,_choice[1])
	return apply(_seat,_choice)

func apply(seat: int, action: Array) -> bool:
	if action.is_empty() or action[0] not in KINDS: return false
	var args := [seat,KINDS.find(action[0]),-1,-1]
	match action[0]:
		"pass","skip":
			if action.size() != 1: return false
		"sell":
			if action.size() not in [2,3]: return false
			args[2] = action[1]
			if action.size() == 3:
				if action[2] not in [1,2,3]: return false
				args[3] = action[2]
		"move":
			if action.size() not in [2,3] or not action[1] is Array: return false
			var keep: Variant = action[2] if action.size() == 3 else []
			if not keep is Array or keep.size() > 5 or action[1].size() > 5: return false
			args.append_array([action[1].size()] + action[1] + [keep.size()] + keep)
		"plan","buy","sell_support","shift":
			if action.size() != 3: return false
			args[2] = ORDERS.find(action[1]) if action[0] == "plan" else action[1]
			args[3] = Identity.TITLES.find(action[2]) if action[0] == "sell_support" else action[2]
			if action[0] == "sell_support" and args[3] < 0: return false
		_:
			if action.size() != 2: return false
			args[2] = action[1]
	return _commit(6,args)

func next_round(chooser: int, starter: int, keep := []) -> bool:
	return keep.size() <= 5 and _commit(7,[chooser,starter,keep.size()] + keep)

static func _team(args: Array, lineup: Array) -> bool:
	if lineup.is_empty() or lineup.size() > 5: return false
	args.append(lineup.size())
	for unit in lineup:
		if not unit is Dictionary or not unit.has("map_id"): return false
		var title := Identity.TITLES.find(unit.get("name",""))
		var items: Variant = unit.get("extra_gear",[])
		if title < 0 or not items is Array or items.size() > 2: return false
		var gear: Array = [] if unit.get("gear","") == "" else [unit.gear]
		gear.append_array(items)
		args.append_array([unit.map_id,title,unit.get("arm",0),unit.get("sh",0),gear.size()])
		for item in gear:
			var index := Identity.TITLES.find(item)
			if index < 0: return false
			args.append(index)
	return true

# Op 13 proposes a change to the local player's scratch lineup only.
# Validate every row before the caller updates any existing dictionary.
func preview_attachment(source: int, target: int, item: String, lineup: Array) -> Variant:
	if state == null or state.phase != "formation" or _faulted: return 5
	var code := Identity.TITLES.find(item)
	if item == "arm": code = -1
	elif item == "sh": code = -2
	elif code < 0: return 5
	var args := [source,target,code]
	if not _team(args,lineup): return 5
	var reply: Variant = _decode(_request(13,args))
	if reply is int: return reply if reply >= 1 and reply <= 5 else 5
	if not reply is Array or reply.size() != lineup.size(): return 5
	for i in lineup.size():
		var row: Variant = reply[i]
		if not row is Array or row.size() != 4: return 5
		if not row[0] is int or row[0] != lineup[i].map_id: return 5
		for k in [1,2]:
			if not row[k] is int or row[k] < 0 or row[k] > 1000000: return 5
		if not row[3] is Array or row[3].size() > 3: return 5
		for title in row[3]:
			if not title is String or title not in state.market.gear_names: return 5
	return reply

func submit_formation(seat: int, lineup: Array) -> bool:
	var args := [seat]
	return _team(args,lineup) and _commit(8,args)

func enter_battle(teams: Array, capture: Variant = null) -> bool:
	if teams.size() != 2 or not teams[0] is Array or not teams[1] is Array: return false
	var args := []
	if not _team(args,teams[0]) or not _team(args,teams[1]): return false
	if capture != null:
		if not capture is bool: return false
		args.append(int(capture))
	return _commit(10,args)

func set_capture(enabled: bool) -> bool:
	return _commit(11,[int(enabled)])

func reorder_support(seat: int, from: int, to: int) -> bool:
	return _commit(9,[seat,from,to])
