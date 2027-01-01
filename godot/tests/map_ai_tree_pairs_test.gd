extends SceneTree
## Held-out last-round comparison. The independent unit is one board, not a seat.
## --control runs Hard against itself. --smoke uses only a separate development seed.
## No simulated VP tiebreaks: ties mean real overtime, unplayed in this exam.
const AI = preload("res://map_ai.gd")
const Rules = preload("res://map_rules.gd")
const Rounds = preload("res://map/round_rules.gd")
const SEEDS := [391127,416327,492811,535741,577757,624137,690419,727733,765241,824339,897971,976709]
var control := false
var failed := false
var stats := []

func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL paired endgame ",why)

func position(key: int, profile: int, first: int) -> Rules:
	var r := Rules.new(10,key,true)
	var s := r.state
	# Prepared rosters drawn without replacement. Preserve the seeded field deal.
	s.market.unit_decks[0].append_array(s.draft)
	s.draft.clear()
	s.first = first
	s.round_number = 6
	s.scores = [9,9]
	Rounds.begin_round(s)
	for side in 2:
		var flank := 2 * side
		for slot in 4:
			var place: int = flank if slot < 2 else Rules.BASES[side]
			if profile == 2 and slot == 1 and side == first: place = 1
			var tier := (slot + profile) % 3
			r.add_unit(side,s.market.unit_decks[tier].pop_front(),place)
		s.players[side].sh = int(profile == 1)
		s.players[side].arm = int(profile == 2)
	# Cross attacks, simultaneous interest in the centre, or cross attacks
	# with a centre garrison that can join the march at the risk of losing VP.
	for order in ["Mobilize","Shop","Produce","Produce"]:
		for turn in 2:
			var actor := s.active
			var dest: int = Rules.BASES[actor]
			if order == "Mobilize": dest = 1 if profile == 1 else 2 * (1-actor)
			check(r.place_order(actor,order,dest),"order prefix")
	for turn in 6:
		var actor := s.active
		check(r.reveal(Rules.BASES[actor]),"reveal prefix")
		if s.phase == "shop":
			check(r.draw_units(actor,1) and r.draw_units(actor,1),"declined shop")
			r.finish_order()
	check(s.phase == "resolve","prefix reached final orders")
	return r

func record(ai: AI, engine: int, start: int) -> void:
	var t: Dictionary = stats[engine]
	t.us += Time.get_ticks_usec() - start
	t.calls += 1
	check(not ai.last_report.is_empty(),"missing decision report")
	if ai.last_report.size() > 1: t.choices += 1
	for b in ai.last_report:
		check(b.get("invalid",0) == 0,"invalid rollout")
		check(b.has("tree_steps") == (engine == 1 and not control),"unexpected search implementation")
		t.max_depth = maxi(t.max_depth,b.get("tree_depth",0))
		t.follow_steps += maxi(0,b.get("tree_steps",0) - b.samples)
		t.samples += b.samples
		t.probes += b.get("probe_trials",0)
		t.unresolved += b.get("unresolved",0)

func play(key: int, profile: int, first: int, candidate: int) -> Dictionary:
	var r := position(key,profile,first)
	var s := r.state
	var bots := [AI.new("hard"),AI.new("hard")]
	if not control: bots[candidate].use_tree = true
	var line := []
	for turn in 2:
		if failed: return {}
		var actor := s.active
		var exposed := r.exposed(actor)
		if exposed.size() != 1 or not r.reveal(exposed.front()) or s.phase != "move":
			check(false,"expected one exposed Mobilize")
			return {}
		var start := Time.get_ticks_usec()
		var move: Array = bots[actor].resolve_action(r)
		record(bots[actor],int(actor == candidate),start)
		check(not move.is_empty(),"empty march")
		line.append(move)
		if s.phase == "formation":
			var decks := []
			for side in 2:
				start = Time.get_ticks_usec()
				var deck: Array = bots[side].formation(r,side)
				record(bots[side],int(side == candidate),start)
				check(deck.size() == s.battle.armies[side].size(),"incomplete formation")
				decks.append(deck)
			if failed: return {}
			line.append(hash(decks))
			var battle := r.enter_battle(decks)
			r.finish_battle(battle.battle)
	check(s.phase == "score","round did not score")
	return {"winner":s.winner,"vp":s.scores,"moves":line}

# Exact two-sided paired sign test, conditioning on non-neutral pairs.
func sign_p(plus: int, minus: int) -> float:
	var n := plus + minus
	var term := pow(0.5,n)
	var tail := term
	for i in mini(plus,minus):
		term *= float(n-i) / (i+1)
		tail += term
	return minf(1.0,2.0 * tail)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	control = "--control" in args
	var seeds := [182441] if "--smoke" in args else SEEDS
	for engine in 2:
		stats.append({"us":0,"calls":0,"choices":0,"samples":0,"probes":0,"unresolved":0,
			"max_depth":0,"follow_steps":0})
	var wins := 0
	var losses := 0
	var plus := 0
	var minus := 0
	for i in seeds.size():
		var rows := []
		var edge := 0
		for seat in 2:
			var row := play(seeds[i],i % 3,i % 2,seat)
			if failed:
				quit(1)
				return
			rows.append(row)
			if row.winner == seat:
				edge += 1
				wins += 1
			elif row.winner >= 0:
				edge -= 1
				losses += 1
		if control: check(rows[0] == rows[1],"Hard self-comparison diverged")
		plus += int(edge > 0)
		minus += int(edge < 0)
		print("TREE_PAIR ",JSON.stringify({"seed":seeds[i],"profile":i % 3,"first":i % 2,"games":rows}))
	var n := seeds.size()
	for t in stats: check(t.choices >= n * 2 and t.samples > 0,"insufficient search activity")
	check(is_equal_approx(sign_p(0,0),1.0) and is_equal_approx(sign_p(3,0),0.25),"sign test")
	if not failed:
		print("TREE_PAIRS ",JSON.stringify({"control":control,"positions":n,"wins":wins,"losses":losses,
			"overtime":2*n-wins-losses,"share":0.5 + float(wins-losses)/(4*n),
			"positive":plus,"negative":minus,"neutral":n-plus-minus,"sign_p":sign_p(plus,minus),
			"hard":stats[0],"candidate":stats[1]}))
		print("PASS paired endgame scoring and search validity")
	quit(int(failed))
