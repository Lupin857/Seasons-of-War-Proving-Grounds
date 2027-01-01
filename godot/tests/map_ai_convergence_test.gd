extends SceneTree
## Fixed evaluation set. Do not tune weights against these choices.
## Identical actions on a nested set of samples measure stability, not optimality.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Policy = preload("res://map/ai_policy.gd")
const SEEDS := [870211, 870223, 870239, 870241]
const BUDGETS := [1, 2, 4]
var failures := 0
var cases := 0
var changes := [0, 0]
var elapsed_us := [0, 0, 0]
var wins := [0, 0, 0]

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: " + label)
		failures += 1

# The prefix is independent of the tested bot. Replay public picks and shop
# follow-ups through real commands rather than cloning a sampled hidden world.
func _position(key: int, phase: String) -> Rules:
	var r := Rules.new(10, key, true)
	if phase == "draft": return r
	var bot := Policy.new()
	var s := r.state
	for step in 32:
		if s.phase == "planning": break
		if s.phase == "draft":
			check(r.pick_draft(s.active, 0), "draft prefix")
		else:
			bot.resolve(r)
	check(s.phase == "planning", "draft did not finish")
	if phase == "planning":
		check(r.place_order(0,"Mobilize",0), "opening hidden order")
		return r
	for order in ["Produce","Produce","Shop","Shop"]:
		for seat in 2:
			check(r.place_order(seat,order,Rules.BASES[seat]), "shop prefix")
	check(r.reveal(Rules.BASES[0]), "shop reveal")
	check(r.draw_units(0,1) and r.draw_units(0,2), "shop draws")
	return r

func _probe(key: int, phase: String) -> void:
	var actions := []
	var times := []
	var trials := []
	var initial := 0
	for i in BUDGETS.size():
		var r := _position(key,phase)
		var s := r.state
		var stamp := hash([s.players,s.board.fields,s.board.stacks,s.market.unit_decks,
			s.market.stock,s.market.row,s.market.hand,s.draft,s.phase,s.active,s.rng.state])
		if i == 0: initial = stamp
		check(s.phase == phase and stamp == initial,"position mismatch")
		var ai := AI.new("hard")
		ai.budget_multiplier = BUDGETS[i]
		var start := Time.get_ticks_usec()
		var action := ai.resolve_action(r)
		var duration := Time.get_ticks_usec() - start
		times.append(duration)
		elapsed_us[i] += duration
		check(not action.is_empty() and ai.last_report.size() > 1, "expected a real choice")
		var total := 0
		var extra := 0
		var response_trials := 0
		var reuse := 0
		for item in ai.last_report:
			total += int(item.samples)
			extra += int(item.refinement)
			response_trials += int(item.probe_trials)
			reuse += int(item.probe_hits)
			check(item.invalid == 0 and item.refinement in [0,BUDGETS[i]],"legal actions and bounded refinement")
		var finalists := mini(4,ai.last_report.size())
		check(total == (3 * ai.last_report.size() + 2 * finalists) * BUDGETS[i] + extra and extra <= finalists * BUDGETS[i], "incomplete search")
		trials.append(total)
		print("OASIS_WORK ",key," ",phase," ",BUDGETS[i]," response trials ",response_trials," reuse ",reuse," added ",extra)
		if i > 0 and actions.back() != action: changes[i-1] += 1
		actions.append(action)
	cases += 1
	print("OASIS_SEARCH ",JSON.stringify({"seed":key,"phase":phase,"actions":actions,
		"trials":trials,"us":times,"budgets":BUDGETS}))

# Independent correctness checks, excluded from agreement rates. These
# reproduce retain_center and hold from map_ai_strength_test on both seats.
func _tactical(seat: int, hold: bool) -> void:
	for i in BUDGETS.size():
		var r := Rules.new(10,47,false)
		var s := r.state
		s.active = seat
		s.first = seat
		s.round_number = 6
		s.scores = [9,9]
		s.phase = "move"
		s.order = {"action":"Mobilize","seat":seat,"at":0}
		s.players[1-seat].units[0].at = 2
		s.players[seat].units[0].at = 1
		if hold: s.players[seat].units[1].at = 0
		var ai := AI.new("hard")
		ai.budget_multiplier = BUDGETS[i]
		var action := ai.resolve_action(r)
		var won := s.phase == "score" and s.winner == seat
		check(won, "missed win seat=%d hold=%s budget=%d action=%s" % [seat,str(hold),BUDGETS[i],str(action)])
		if won: wins[i] += 1

func _initialize() -> void:
	for key in SEEDS:
		for phase in ["draft","planning","shop"]: _probe(key, phase)
	for seat in 2:
		for hold in [false,true]: _tactical(seat,hold)
	print("OASIS_STABILITY ",JSON.stringify({"budgets":BUDGETS,"positions":cases,
		"changed_on_doubling":changes,"total_decision_us":elapsed_us,"forced_wins":wins,
		"puzzles_per_budget":4,"failures":failures}))
	if not failures: print("PASS: matched search budgets and forced wins. Agreement is descriptive only.")
	quit(int(failures > 0))
