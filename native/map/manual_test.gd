extends SceneTree
## Staged private client differential. Replay audited menu indices on the
## reference only. Send the same commands, never reference state, to native.
const Client = preload("res://client.gd")
const Rules = preload("res://map_rules.gd")
const Search = preload("res://map/ai_search.gd")
const SEED := 538733
# M rows from the archived winning policy in tools/native-strength/promotion.cpp.
# The old match stays fixed for the per-command GDScript differential.
const PROMOTED := [
	3573281561, 1159476317, 3223719765, 2834003636, 2033993367, 1729062506, 3470214984, 3470214984,
	2590180839, 1088233755, 1088233755, 3511608906, 3194459724, 2051062380, 228036356, 3074164047,
	405103307, 2464056217, 1650799630, 4262483696, 3782211907, 3380520907, 255972087, 3735415046,
	3749462784, 2464056217, 1023307431, 3782211907, 3782211907, 4203431436, 3735415046, 2464056217,
	2492806579, 2750428202, 2544477541, 4255555468, 2983480358, 1716491086, 1526869119, 1716491086,
	4082272205, 1526869119, 1526869119, 1716491086, 2021787273, 3025625380, 3025625380, 2336967131,
	2439130808, 1526869119, 1943606987, 1791064237, 3780964741, 3932787606, 1392763831, 1981719128,
	3152385824, 4041499999, 3053357798, 991156367, 1981719128, 2310946255, 2258293840, 1981719128,
	1981719128, 2111786178, 3932253118, 3234701632, 3342027659, 2639560708, 2169695500, 2169695500,
	1625923435, 983442264, 1928762248, 2246230234, 3115514759, 303738319, 3597080858, 303738319,
	682600456, 983442264, 682600456, 4255832115, 2138265947, 3263638443, 4255832115, 1625923435,
	338545112, 1187772867, 2979155156, 4259817503, 2332261640, 2703155040, 1892734947, 2050066597,
	2824958669, 2824958669, 2555036201, 992333762, 436719959, 1649278406, 967291768, 4149375490,
	4097606878, 4097606878, 243526341, 1902192488, 2595592254, 2595592254, 4223146986, 1789724521,
	3826943058, 1769060339, 1902192488, 1705646746, 582793653, 2595592254, 2595592254, 4223146986,
	1769060339,
]
var reference: FileAccess
var rules := Rules.new(10, SEED, true)
var client := Client.new()
var calls := [0, 0]
var steps := 0
var battles := 0
var rejects := 0
var rounds := 0
var outcome := {}

func select_command(seat: int) -> Array:
	var s := rules.state
	var menu := Search.Formation.choices(rules, seat, Search.Policy.new()) if s.phase == "formation" else Search.choices(rules, seat == 0)
	var header := reference.get_line().split(" ")
	if header.size() != 6 or header[0] != "R" or int(header[1]) != seat: return []
	if int(header[2]) != s.round_number or header[3] != s.phase or int(header[5]) != menu.size(): return []
	var best := int(header[4])
	if best < 0 or best >= menu.size(): return []
	var root_round := maxi(1, s.round_number + int(s.phase == "score"))
	for action in menu:
		var row := reference.get_line().split(" ")
		if row.size() != 21 or int(row[0]) != hash([seat, root_round, action]): return []
	calls[seat] += 1
	var answer := client.choose(seat)
	if seat == 1:
		if hash([seat,root_round,answer]) != PROMOTED[calls[seat]-1]: return []
		return menu[best]
	if answer != menu[best]:
		printerr("FAIL choice ",calls," expected ",menu[best]," native ",answer)
		return []
	return answer

func first_difference(expected: Variant, actual: Variant, path: String) -> String:
	if expected is Array and actual is Array:
		if expected.size() != actual.size(): return path + " length " + str([expected.size(),actual.size()])
		for i in expected.size():
			if expected[i] != actual[i]: return first_difference(expected[i], actual[i], path + "[" + str(i) + "]")
	elif expected is Dictionary and actual is Dictionary:
		for key in expected:
			if not actual.has(key): return path + " missing " + str(key)
			if expected[key] != actual[key]: return first_difference(expected[key], actual[key], path + "." + str(key))
		for key in actual:
			if not expected.has(key): return path + " unexpected " + str(key)
	return path + " expected vs native " + str([expected,actual]).left(160)

func differences() -> String:
	var s := rules.state
	var actual = client.state
	if s.note != actual.note: return first_difference(s.note,actual.note,"note")
	for key in ["target","phase","round_number","first","active","winner","scores","round_points",
			"players","draft","order","unrevealed_orders","sightings","seen_gear","deployment",
			"produce_moves","workshop_buys","pack_route","effect_log","battle"]:
		if s.get(key) != actual.get(key): return key
	if s.rng.state != actual.rng.state or s.rng.seed != actual.rng.seed: return "rng"
	for key in ["next_id","fields","stacks"]:
		if s.board.get(key) != actual.board.get(key): return "board." + key
	for key in ["unit_decks","stock","row","gear_names","hand","draws","unit_buys","market_buys",
			"fallback","workshop","fence_count","offer_source","fence_offers","pending_offers"]:
		if s.market.get(key) != actual.market.get(key): return "market." + key
	if s.phase == "battle":
		for key in ["winner","reason","left","water","map_survivors","discarded","defeated_gear","frames"]:
			if not client.result.has(key): return "result missing " + key
			if outcome[key] != client.result[key]: return first_difference(outcome[key],client.result[key],"result." + key)
	elif not client.result.is_empty(): return "stale result"
	return ""

func rejected(accepted: bool, revision: int) -> bool:
	if accepted or client.revision != revision or not differences().is_empty(): return false
	# Check the authoritative session too, not just an unchanged local mirror.
	if not client.refresh() or client.revision != revision or not differences().is_empty(): return false
	rejects += 1
	return true

func advance() -> String:
	var s := rules.state
	var rev: int = client.revision
	match s.phase:
		"formation":
			var left := select_command(0)
			var right := select_command(1)
			if left.is_empty() or right.is_empty(): return "formation trace"
			var teams := [left[1], right[1]]
			var invalid := teams.duplicate(true)
			invalid[1][0].map_id = 0
			if not rejected(client.enter_battle(invalid), rev): return "invalid second lineup"
			if not client.enter_battle(teams.duplicate(true)): return "atomic formation"
			outcome = rules.enter_battle(teams, true).battle
			battles += 1
		"battle":
			if not client.step(): return "battle completion"
			rules.finish_battle(outcome)
			outcome = {}
		"score":
			var chooser := rules.first_chooser()
			var starter := -1
			if chooser >= 0:
				var choice := select_command(chooser)
				if choice.is_empty(): return "starter trace"
				starter = choice[1]
			var keep := rules.strongest(rules.recovering(0)).map(func(u): return u.id)
			if not rejected(client.next_round(1 if chooser == 0 else 0, starter, keep), rev): return "invalid chooser"
			if not client.next_round(chooser, starter, keep): return "native recovery"
			if not rules.next_round(keep, chooser, starter): return "reference recovery"
			rounds += 1
		_:
			var command := select_command(s.active)
			if command.is_empty(): return "command trace"
			if not rejected(client.apply(1-s.active, command), rev): return "wrong seat"
			if not client.apply(s.active, command.duplicate(true)): return "native " + str(command[0])
			if not Search.apply(rules, command): return "reference " + str(command[0])
	if client.revision != rev + 1: return "revision"
	steps += 1
	return differences()

func replay() -> String:
	reference = FileAccess.open("res://tests/match.trace", FileAccess.READ)
	if reference == null: return "missing trace"
	if not client.open(SEED, 10, Rules.new(10, SEED, false).state): return "open"
	if not client.set_capture(true): return "playback"
	if not client.configure(0,"hard",false,true) or not client.configure(1,"hard"): return "AI settings"
	var error := differences()
	if not error.is_empty(): return error
	while rules.state.winner < 0 and steps < 3000:
		error = advance()
		if not error.is_empty(): return error
	var end := reference.get_line().split(" ")
	var s := rules.state
	if end.size() != 9 or end[0] != "END" or reference.get_position() != reference.get_length(): return "footer"
	if s.winner < 0 or s.winner != int(end[4]) or s.round_number != int(end[1]): return "winner"
	if s.scores != [int(end[2]),int(end[3])] or calls != [int(end[5]),int(end[6])]: return "totals"
	if battles == 0 or rounds != s.round_number - 1: return "coverage"
	if not rejected(client.step(), client.revision): return "terminal rejection"
	return ""

func _initialize() -> void:
	var failure := replay()
	if not client.close(): failure += " release"
	if reference != null: reference.close()
	if not failure.is_empty():
		printerr("FAIL manual replay step ", steps, " phase ", rules.state.phase, " field ", failure)
		quit(1)
		return
	print("PASS manual replay ", steps, " commands ", battles, " battles ", rounds, " recoveries ", rejects, " rejections")
	quit()
