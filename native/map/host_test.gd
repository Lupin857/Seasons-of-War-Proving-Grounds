extends SceneTree
## Private staged runtime test. No AI or rules script drives the match.
const View = preload("res://view.gd")
const State = preload("res://map/game_state.gd")
const SEED := 538733
var session := 0
var revision := 0
var state := State.new(10,SEED)
var battles := 0
var steps := 0
var earned := [0,0]
var prior := {}

func send(words: Array) -> PackedInt32Array:
	return ClassDB.class_call_static(&"OasisMap",&"resolve",PackedInt32Array(words))

func request(op: int, args := []) -> PackedInt32Array:
	return send([1,op,session,revision] + args)

func commit(op: int, args := []) -> bool:
	var response := request(op,args)
	if response != PackedInt32Array([session,revision+1]): return false
	revision += 1
	return true

func project(packet: PackedInt32Array) -> String:
	if packet.size() <= 2 or packet[0] != session or packet[1] != revision: return "view header"
	var payload: Variant = bytes_to_var(packet.slice(2).to_byte_array())
	if not payload is Dictionary or not View.apply(state,payload): return "projection"
	if not is_same(state.board.players,state.players): return "board player link"
	if state.target != 10 or state.board.fields.size() != 3 or state.board.stacks.size() != 5: return "layout"
	if state.market.row.size() > 4 or state.market.unit_decks.size() != 3: return "market"
	if state.players != payload.players or state.board.stacks != payload.board.stacks: return "roster or orders"
	if state.market.hand != payload.market.hand or state.market.unit_decks != payload.market.unit_decks: return "decks"
	if state.battle != payload.battle or state.deployment != payload.deployment: return "battle or deployment"
	var current := {}
	for player in state.players:
		for unit in player.units + player.recover:
			if prior.has(unit.id) and not is_same(prior[unit.id],unit): return "unit identity"
			current[unit.id] = unit
	prior = current
	if not state.deployment.is_empty():
		var deployed: Dictionary = state.deployment.unit
		if not is_same(current.get(deployed.id),deployed): return "deployment link"
	for army in state.battle.get("armies",[]):
		for unit in army:
			if unit.id > 0 and not is_same(current.get(unit.id),unit): return "army link"
	if state.phase == "battle":
		battles += 1
		if payload.result.map_survivors.size() != 2 or payload.result.water.size() != 2: return "result"
	elif not payload.result.is_empty(): return "stale result"
	if state.phase == "score":
		if state.round_points.size() != 3: return "missing points"
		for award in state.round_points:
			if award.seat != state.board.control(award.at): return "control"
			if award.points != (0 if award.seat < 0 else int(state.board.fields[award.at].vp)): return "award"
			if award.seat >= 0: earned[award.seat] += award.points
		if earned != state.scores: return "scores"
	return ""

func run_match() -> String:
	for words in [[2,0,1,0,10],[1,0,0,0,10],[1,0,1,0,0],[1,6]]:
		if not send(words).is_empty(): return "malformed request accepted"
	var opened := send([1,0,SEED,0,10])
	if opened.size() != 2 or opened[0] <= 0 or opened[1] != 0: return "creation"
	session = opened[0]
	var before := request(2)
	var error := project(before)
	if not error.is_empty(): return error
	if state.phase != "draft" or state.draft.size() != 4: return "initial draft"
	for invalid in [[3,0,2,0,1,5],[5,1],[6,1,0,0,-1],[6,0,0,4,-1],[6,0,8,0,0,6],[7,-1,-1,0],[8,0,0],[9,0,0,1]]:
		if not request(invalid[0],invalid.slice(1)).is_empty(): return "illegal command accepted"
	if request(2) != before: return "rejection mutated state"
	if not commit(3,[0,2,0,1,1]) or not commit(3,[1,2,0,0,1]): return "configuration"
	for op in [1,2,4]:
		if not send([1,op,session,0]).is_empty(): return "stale revision accepted"
	var choice := request(5,[0])
	if choice.size() < 3 or choice[0] != session or choice[1] != revision: return "choice header"
	var picked: Variant = bytes_to_var(choice.slice(2).to_byte_array())
	if picked != ["draft",0] or request(2).slice(2) != before.slice(2): return "draft preview"
	var pending := false
	while state.winner < 0 and steps < 3000:
		var first_commit := state.phase == "formation" and not pending
		if steps == 0:
			if not commit(6,[0,0,picked[1],-1]): return "draft submission"
		elif not commit(4): return "autonomous step"
		steps += 1
		var after := request(2)
		error = project(after)
		if not error.is_empty(): return error
		if first_commit:
			if before.slice(2) != after.slice(2) or not request(5,[0]).is_empty(): return "pending lineup leaked"
		if pending and state.phase != "battle": return "missing simultaneous battle"
		pending = first_commit
		before = after
	if state.winner != 1 or state.scores != [8,10] or state.round_number != 8 or battles != 8: return "result mismatch"
	if steps != 293 or not request(4).is_empty() or not request(5,[0]).is_empty(): return "terminal state"
	return ""

func _initialize() -> void:
	if not ClassDB.class_exists(&"OasisMap"):
		printerr("FAIL missing OasisMap")
		quit(1)
		return
	var failure := run_match()
	if session > 0:
		if request(1) != PackedInt32Array([session,revision]) or not request(2).is_empty():
			failure += " release"
	if not failure.is_empty():
		printerr("FAIL native host step ",steps," ",failure)
		quit(1)
		return
	print("PASS native host ",steps," steps ",battles," battles 8 rounds 8-10")
	quit()
