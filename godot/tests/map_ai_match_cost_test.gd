extends "res://tests/map_ai_speed_test.gd"
## Development timing only. Require --seat0=tree|hard --seat1=tree|hard.
## --smoke shortens the target to 1 VP. Never accept a validation seed.
const DEV_SEED := 538733
var policies := ["",""]

class AuditedBot extends TimedBot:
	var seat := -1
	var policy := ""
	var problem := ""
	var decisions := []

	func _choose(rules, formation_seat := -1) -> Array:
		var s = rules.state
		var phase: String = s.phase
		var round_id: int = s.round_number
		var actor: int = rules.first_chooser() if phase == "score" else s.active
		if phase == "formation": actor = formation_seat
		var menu := Search.Formation.choices(rules,actor,Search.Policy.new()) if phase == "formation" else Search.choices(rules,use_tree)
		var before := elapsed
		var action := super._choose(rules,formation_seat)
		if s != rules.state or phase != s.phase or round_id != s.round_number:
			problem = "search advanced the live position"
		if actor != seat or difficulty != "hard" or fast or use_tree != (policy == "tree") or budget_multiplier != 1:
			problem = "wrong seat or policy"
		if action.is_empty() or action not in menu or last_report.map(func(b): return b.action) != menu:
			problem = "missing action or mismatched legal menu"
		var forced := menu.size() == 1
		var counts := {"samples":0,"probe_trials":0,"unresolved":0,"tree_reserve":0,"pass_probes":0,"gear_combats":0}
		var tree_rounds := 0
		for b in last_report:
			if b.has("tree_depth") != use_tree or b.invalid != 0 or (b.samples == 0) != forced:
				problem = "invalid branch or search fallback"
			if b.wins + b.losses != b.terminal or b.terminal + b.unresolved != b.samples:
				problem = "trial accounting"
			for k in counts: counts[k] += b.get(k,0)
			tree_rounds += b.get("work",0)
		counts.tree_rounds = tree_rounds
		counts.work = counts.samples + counts.probe_trials
		if use_tree and not last_report.is_empty() and counts.samples != last_report[0].get("tree_budget",-1) + counts.tree_reserve:
			problem = "tree budget accounting"
		decisions.append({"round":round_id,"phase":"starter" if phase == "score" else phase,
			"action":action.duplicate(true),"forced":forced,"us":elapsed-before,"counts":counts})
		return action

func _make_bot(_level: String) -> AI:
	var bot := AuditedBot.new()
	bot.seat = players.size()
	bot.policy = policies[bot.seat]
	bot.use_tree = bot.policy == "tree"
	players.append(bot)
	return bot

func _decision(rules: Rules, bot: AI, row: Dictionary) -> String:
	for player in players:
		if not player.problem.is_empty(): return player.problem
	var audit := bot as AuditedBot
	var before := audit.decisions.size()
	var error := super._decision(rules,bot,row)
	if not error.is_empty(): return error
	if audit.decisions.size() != before + 1: return "expected one search per dispatched command"
	# The runner records ordinary commands after dispatch. The last draft
	# choice (including a pending bonus) advances round zero to round one.
	audit.decisions.back().round = rules.state.round_number
	return audit.problem

# A starter fallback or a policy-only formation can be legal and still bypass
# search. Compare every decision to the actual commands, including both armies.
func _coverage_error(row: Dictionary) -> String:
	var cursor := [0,0]
	for entry in row.actions:
		var phase: String = entry[1]
		if phase == "recover" or (phase == "starter" and entry[2] < 0): continue
		for seat in 2:
			if phase != "formation" and entry[2] != seat: continue
			var events: Array = players[seat].decisions
			if cursor[seat] >= events.size():
				return "missing search seat %d round %d phase %s" % [seat,entry[0],phase]
			var event: Dictionary = events[cursor[seat]]
			var command: Array
			match phase:
				"formation": command = ["formation",entry[2][seat]]
				"starter": command = ["starter",entry[3]]
				_: command = entry[3]
			if event.round != entry[0] or event.phase != phase or event.action != command:
				return "seat %d decision %d expected round %d %s, recorded round %d %s, action equal %s" % [
					seat,cursor[seat],entry[0],phase,event.round,event.phase,str(event.action == command)]
			cursor[seat] += 1
	for bot in players:
		var trials := 0
		for event in bot.decisions: trials += event.counts.work
		if bot.invalid or not bot.problem.is_empty() or cursor[bot.seat] != bot.calls or bot.calls != bot.decisions.size() or trials != bot.work:
			return "seat %d covered %d/%d calls, %d/%d trials, %d invalid, %s" % [
				bot.seat,cursor[bot.seat],bot.calls,trials,bot.work,bot.invalid,bot.problem]
	return ""

# Count forced calls separately. Latency percentiles describe real choices.
func _summary(events: Array) -> Dictionary:
	var data := {"choices":0,"us":0,"forced":0,"forced_us":0,"mean_us":0,"p95_us":0,"max_us":0}
	var times := []
	for event in events:
		if event.forced:
			data.forced += 1
			data.forced_us += event.us
			continue
		times.append(event.us)
		data.us += event.us
		for k in event.counts: data[k] = data.get(k,0) + event.counts[k]
	if not times.is_empty():
		times.sort()
		data.choices = times.size()
		data.mean_us = roundi(float(data.us)/times.size())
		data.p95_us = times[ceili(0.95*times.size())-1]
		data.max_us = times.back()
	return data

func _initialize() -> void:
	var smoke := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--smoke" and not smoke:
			smoke = true
			continue
		var seat := 0 if arg.begins_with("--seat0=") else (1 if arg.begins_with("--seat1=") else -1)
		if seat < 0 or policies[seat] != "" or arg.substr(8) not in ["tree","hard"]:
			printerr("FAIL invalid diagnostic option ",arg)
			quit(2)
			return
		policies[seat] = arg.substr(8)
	if "" in policies or "tree" not in policies:
		printerr("FAIL specify both seats, including at least one tree")
		quit(2)
		return
	options.goal = 1 if smoke else 10
	var tick := Time.get_ticks_usec()
	# Preserve the original fixture's Hard difficulty and trace format.
	var row := _play(DEV_SEED,["hard","hard"],policies[0] == "hard")
	var duration := Time.get_ticks_usec()-tick
	var error := _coverage_error(row) if row.error.is_empty() else str(row.error)
	if not error.is_empty() or row.winner < 0:
		printerr("FAIL match or search coverage ",error," winner=",row.winner)
		quit(1)
		return
	var grouped := {}
	for bot in players:
		if not grouped.has(bot.policy): grouped[bot.policy] = []
		grouped[bot.policy].append_array(bot.decisions)
		print("MATCH_SEAT ",JSON.stringify({"seat":bot.seat,"policy":bot.policy,"calls":bot.calls,
			"us":bot.elapsed,"work":bot.work,"branches":bot.digest.finish().hex_encode()}))
	for policy in grouped:
		var phases := {}
		for event in grouped[policy]:
			if not phases.has(event.phase): phases[event.phase] = []
			phases[event.phase].append(event)
		for phase in phases: phases[phase] = _summary(phases[phase])
		print("MATCH_POLICY ",JSON.stringify({"policy":policy,"total":_summary(grouped[policy]),"phases":phases}))
	var trace := HashingContext.new()
	trace.start(HashingContext.HASH_SHA256)
	trace.update(var_to_bytes(row))
	print("MATCH_COST ",JSON.stringify({"us":duration,"trace":trace.finish().hex_encode(),
		"seats":policies,"seed":row.seed,"goal":row.goal,"rounds":row.rounds,"battles":row.battles.size(),
		"scores":row.scores,"winner":row.winner}))
	print("PASS development match cost and search coverage")
	quit(0)
