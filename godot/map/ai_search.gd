extends RefCounted
## Two-stage sampled search. All root actions compete in the same possible
## worlds. Each continuation uses the real rules and a cheap bot for both seats.
const Rules = preload("res://map_rules.gd")
const World = preload("res://map/ai_world.gd")
const Policy = preload("res://map/ai_policy.gd")
var bot := Policy.new()
var game: Rules
var tasks := []
var viewer: int
var root_round: int
var report := []
var _long_worlds := []
var _leader_worlds := []
var _rescue_worlds := []
var _planning_tie := 0
# Never retain an outer sampled state or reuse answers in another decision.
var _answers := {}
var _answer_key: PackedByteArray
var _probing := false
var _refining := false
var _invalid := false
var _finalists := []
const DEEP_WIDTH := 4
const PROBE_WIDTH := 6
const MATCH_LIMIT := 18
var _match_search := false
const PROBE_WORLDS := 2
var _probe
var _role := ""
var _answered := false
var _adapted := false
var _follow_on := false

const Marches = preload("res://map/ai_marches.gd")
const Formation = preload("res://map/ai_formation.gd")
var _opposing_decks := {}

# The full menu and projected visits use identical command ordering and
# legality. A projection can request only the part it is about to sample.
static func _append_draws(r: Rules, actions: Array) -> void:
	for cost in [1,2,3]:
		if r.state.market.can_draw(cost): actions.append(["draw",cost])

static func _append_offer(r: Rules, i: int, actions: Array) -> void:
	var s := r.state
	var seat := s.active
	if not r.can_start_purchase(seat,i): return
	var card: Dictionary = s.cards[s.market.offer_at(i)]
	if card.kind == "unit":
		var pool := r.at(seat,s.order.at)
		if pool.size() >= Rules.CAP:
			# A low-power unit may carry the army's most useful ability.
			for unit in pool: actions.append(["buy",i,unit.id])
			return
	elif card.kind == "support" and s.players[seat].support.size() >= Rules.CAP:
		for j in Rules.CAP: actions.append(["buy",i,j])
		return
	actions.append(["buy",i,-1])

static func _append_sales(r: Rules, actions: Array) -> void:
	var s := r.state
	if not s.market.can_sell() or not s.deployment.is_empty(): return
	var seat := s.active
	for unit in r.recovering(seat):
		if r.sale_cost(unit.id) > 0: actions.append(["sell",unit.id])
	var row: Array = s.players[seat].support
	for i in row.size():
		if r.can_sell_support(i,row[i]): actions.append(["sell_support",i,row[i]])

static func choices(r: Rules, allow_early_finish := false) -> Array:
	var s := r.state
	var seat := s.active
	var actions := []
	match s.phase:
		"score":
			var chooser := r.first_chooser()
			if chooser >= 0:
				actions = [["starter",chooser],["starter",1-chooser]]
		"draft":
			for i in s.draft.size(): actions.append(["draft", i])
		"planning":
			for action in Rules.ACTIONS:
				for field in s.board.stacks.size():
					if r.can_place_order(seat, action, field): actions.append(["plan",action,field])
		"resolve":
			for at in r.exposed(seat): actions.append(["reveal",at])
		"move":
			return Marches.choices(r)
		"produce_move":
			for unit in s.players[seat].units:
				for at in s.board.stacks.size():
					if r.can_produce_shift(unit.id, at): actions.append(["shift",unit.id,at])
			actions.append(["pass"])
		"shop":
			var m := s.market
			if not s.deployment.is_empty():
				for at in s.deployment.options: actions.append(["deploy",at])
				actions.append(["deploy",-1])
			elif not m.ready():
				_append_draws(r,actions)
				# The bell can close an ordinary Shop before either draw.
				# Keep the frozen incumbent's historical menu by default.
				if allow_early_finish and s.order.get("action") == "Shop" and m.fence_offers.is_empty():
					actions.append(["pass"])
			else:
				for i in r.shop_offers().size(): _append_offer(r,i,actions)
				actions.append(["pass"] if m.fence_offers.is_empty() else ["skip"])
			_append_sales(r,actions)
	return actions

func _search_choices(r: Rules) -> Array:
	return choices(r)

static func _recovery_choices(r: Rules) -> Array:
	# The round keeps everyone automatically unless home overflows.
	var home := r.recovering(0)
	if home.size() <= Rules.CAP: return []
	return r.strongest(home).map(func(u): return u.id)

static func apply(r: Rules, action: Array) -> bool:
	var seat := r.state.active
	match action[0]:
		"starter":
			return r.next_round(_recovery_choices(r), r.first_chooser(), action[1])
		"draft": return r.pick_draft(seat, action[1])
		"plan": return r.place_order(seat, action[1], action[2])
		"reveal": return r.reveal(action[1])
		"deploy": return r.deploy_pipewalker(action[1])
		"draw": return r.draw_units(seat, action[1])
		"shift": return r.produce_shift(action[1], action[2])
		"buy": return r.buy(action[1], action[2])
		"skip": return r.skip_fence()
		"sell": return r.sell(action[1])
		"sell_support": return r.sell_support(action[1],action[2])
		"pass":
			r.finish_order()
			return true
		"move": return r.move(action[1], action[2] if action.size() > 2 else [])
	return false

func start(r: Rules, fast: bool, difficulty: String = "hard", budget_multiplier := 1, probing := false, formation_seat := -1, probe_index := 0) -> void:
	tasks.clear()
	game = null
	_answer_key.clear()
	_answers.clear()
	_leader_worlds.clear()
	_rescue_worlds.clear()
	_invalid = false
	_refining = false
	_probing = probing
	bot = Policy.new()
	_match_search = difficulty == "hard"
	_opposing_decks.clear()
	report.clear()
	_long_worlds.clear()
	_finalists.clear()
	_probe = null
	viewer = r.state.active
	root_round = maxi(1,r.state.round_number)
	if r.state.phase == "score":
		viewer = r.first_chooser()
		root_round = r.state.round_number + 1
	var assembling: bool = r.state.phase == "formation" and formation_seat in [0,1]
	if assembling: viewer = formation_seat
	_planning_tie = 0
	var options := Formation.choices(r,viewer,bot) if assembling else _search_choices(r)
	if probing and options.size() > PROBE_WIDTH:
		var subset := []
		for i in PROBE_WIDTH:
			var offset := floori(float(i) * options.size() / PROBE_WIDTH)
			subset.append(options[(offset + probe_index) % options.size()])
		options = subset
	for action in options:
		var tie := hash([viewer,root_round,action])
		report.append({"action":action,"tie":tie,"samples":0,"wins":0,"quick_wins":0,"quick_losses":0,"deep_quick_losses":0,"rescue":0,"terminal":0,
			"unresolved":0,"losses":0,"estimate":0.0,"screen":0.0,"deep":0,"deep_wins":0,"deep_terminal":0,
			"screen_samples":0,"screen_wins":0,"screen_terminal":0,"deep_quick":0,"refinement":0,
			"probe_nodes":0,"probe_hits":0,"probe_pruned":0,"invalid":0,"finalist":true,
			"replies":0,"adaptations":0,"follow_ons":0,"probe_trials":0})
	if report.size() < 2: return
	var samples := 1 if fast or difficulty == "easy" else (3 if difficulty == "normal" else 5)
	# Repeat the entire budget block so 2x contains the original worlds at
	# their original depth, plus equally many new policy and response worlds.
	var blocks := clampi(budget_multiplier, 1, 4)
	var base_count := samples * blocks
	var extra := blocks if _match_search and not fast else 0
	var rescue := 0
	# A possible loss this round warrants another paired screen if all
	# orders lose. Never inspect hidden identities when choosing its seeds.
	if extra > 0 and not probing and r.state.phase == "planning":
		var ceiling: int = r.state.scores[1-viewer]
		for field in r.state.board.fields: ceiling += int(field.vp)
		if ceiling >= r.state.target:
			rescue = 3 * blocks
			var visible := []
			for site in r.state.board.stacks.size():
				for order in r.state.board.stacks[site]:
					visible.append([site,order.seat,order.action if order.seat == viewer else ""])
			_planning_tie = hash(visible) + 1
	for slot in (base_count + extra + rescue):
		# Use a disjoint seed range so a 2x leader trial never becomes a 4x screen.
		var reserve := slot >= base_count + extra
		var leader := slot >= base_count and not reserve
		var sample := slot if not leader else 10000 + slot - base_count
		# Reply seeds are independent of the root sample and of private actions.
		if reserve: sample = 20000 + slot - base_count - extra
		var seed_base := 104729 + probe_index * 3571 if probing else 1009
		var world := World.sample(r.state, seed_base + root_round * 173 + viewer * 31 + sample * 7919, viewer)
		if game == null: game = Rules.new(world.target,1,false,world)
		if assembling:
			# Sample a legal simultaneous response once per world. The opponent
			# never reads our proposed deck, nor do we read their actual draft.
			game.state = world
			var answers := Formation.choices(game,1-viewer,bot)
			var pick := 0 if sample == 0 else posmod(hash([sample,viewer,root_round]),answers.size())
			_opposing_decks[world] = answers[pick][1]
		if reserve:
			_rescue_worlds.append([world,sample])
		elif leader:
			_leader_worlds.append([world,sample])
		elif sample % samples >= 3 or (probing and sample > 0):
			_long_worlds.append([world,sample])
		else:
			for item in report: tasks.append([world,item,MATCH_LIMIT if _match_search else 1,false,sample])

func _better(a: Dictionary,b: Dictionary) -> bool:
	if is_equal_approx(a.estimate,b.estimate):
		var aq: float = float(a.deep_quick) / a.deep if a.deep else float(a.quick_wins) / maxi(1,a.samples)
		var bq: float = float(b.deep_quick) / b.deep if b.deep else float(b.quick_wins) / maxi(1,b.samples)
		if aq != bq: return aq > bq
		if _planning_tie != 0 and a.estimate == 0.0 and b.estimate == 0.0:
			var al: float = float(a.deep_quick_losses)/a.deep if a.deep else float(a.quick_losses)/maxi(1,a.samples)
			var bl: float = float(b.deep_quick_losses)/b.deep if b.deep else float(b.quick_losses)/maxi(1,b.samples)
			if al != bl: return al < bl
			return hash([_planning_tie,a.tie]) > hash([_planning_tie,b.tie])
		return a.tie > b.tie
	return a.estimate > b.estimate

# At a reply node, screen all emitted alternatives on one actor-relative
# world. Revisit up to three leaders using a second common world.
func _refine() -> void:
	if not _rescue_worlds.is_empty():
		if report.all(func(b): return b.wins == 0) and report.any(func(b): return b.quick_losses > 0):
			for pair in _rescue_worlds:
				for b in report:
					b.rescue += 1
					tasks.append([pair[0],b,MATCH_LIMIT,false,pair[1]])
		_rescue_worlds.clear()
		if not tasks.is_empty(): return
	var ordered := report.duplicate()
	ordered.sort_custom(_better)
	_finalists = ordered.slice(0,3 if _probing else DEEP_WIDTH)
	for item in report: item.finalist = item in _finalists
	for pair in _long_worlds:
		for item in _finalists: tasks.append([pair[0],item,MATCH_LIMIT,not _probing,pair[1]])
	_long_worlds.clear()

# Spend another matched block only when at least two plans are within
# one observed win. This is a budget rule, not a statistical confidence test.
func _refine_leaders() -> void:
	var highest := 0
	for item in _finalists: highest = maxi(highest,item.deep_wins)
	var leaders := _finalists.filter(func(item): return item.deep_wins >= highest-1)
	if leaders.size() > 1:
		_refining = true
		_finalists = leaders
		for item in report: item.finalist = item in _finalists
		for pair in _leader_worlds:
			for item in _finalists: tasks.append([pair[0],item,MATCH_LIMIT,true,pair[1]])
	_leader_worlds.clear()

func _rollout_pick() -> int:
	if _match_search: return bot.draft_pick(game)
	# A cheap continuation for either seat, using only visible options.
	# Actual purchases, placements and extra offers still run through Rules.
	var s := game.state
	var best_value := -INF
	var pick := 0
	for i in s.draft.size():
		var title: String = s.draft[i]
		var value := float(s.cards[title].power)
		match title:
			"Pipewalker":
				for site in s.board.fields.size():
					if game.control(site) == -1 and s.board.can_deploy(site):
						value += 2.0
						break
			"Recruiter":
				if s.players[s.active].water > 0: value += 1.5
			"Scrap Dealer", "Drill Instructor", "Sump Guardsman", "Slinger", "Namaki Spearfisher":
				value += 1.0
			"Ambusher": value += 1.5
			"Dew Collector": value += 0.75
		if value > best_value:
			best_value = value
			pick = i
	return pick

# Keys use the ACTOR'S redetermined world and the matching outer seed.
# Include the whole simulated supply, legal menu and RNG state. A packed
# structural key checks equality even if two different inputs hash alike.
# Only public branch counts go into reports, never the key or private reply.
func _node_key() -> PackedByteArray:
	var key := [tasks.back()[4],_probe.report.map(func(row): return row.action),_world_key(_probe.tasks[0][0])]
	for pair in _probe._long_worlds: key.append(_world_key(pair[0]))
	return var_to_bytes(key)

func _world_key(s) -> Array:
	var m = s.market
	return [s.active,s.phase,s.first,s.target,s.round_number,
		s.scores,s.board.fields,s.board.stacks,s.board.next_id,s.players,s.sightings,
		s.seen_gear,s.unrevealed_orders,s.draft,s.order,s.produce_moves,s.workshop_buys,
		s.pack_route,s.deployment,s.rng.state,m.unit_decks,m.stock,m.row,m.hand,m.draws,
		m.unit_buys,m.market_buys,m.fallback,m.workshop,m.fence_count,m.fence_offers,
		m.offer_source,m.pending_offers,m.gear_names]

# Replies run to the same match limit without starting another probe.
# Each actor samples from its own observation, never the root's hidden truth.
func _start_probe() -> bool:
	var s := game.state
	if _adapted or s.phase not in ["planning","resolve","move","produce_move","shop"]: return false
	if s.phase == "shop" and not s.market.ready() and s.deployment.is_empty(): return false
	if s.phase == "resolve" and game.exposed(s.active).size() < 2: return false
	if s.active != viewer:
		if _answered: return false
		_role = "replies"
	elif _answered:
		_role = "adaptations"
	elif _follow_on and s.phase in ["shop","move","produce_move"]:
		_role = "follow_ons"
	else: return false
	_probe = get_script().new()
	_probe.start(game,true,"hard",PROBE_WORLDS,true,-1,tasks.back()[4])
	if _probe.tasks.is_empty():
		_probe = null
		return false
	_answer_key = _node_key()
	var item: Dictionary = tasks.back()[1]
	if _answers.has(_answer_key):
		item.probe_hits += 1
		_probe = null
		_commit_response(item,_answers[_answer_key])
		# Yield even on hits, keeping at most one decision per slice.
		return true
	item.probe_nodes += 1
	return true

func _fail(item: Dictionary) -> void:
	_invalid = true
	item.invalid += 1
	push_error("Invalid search action at " + game.state.phase)
	tasks.clear()

func _probe_slice(item: Dictionary) -> void:
	_probe.step()
	if _probe._invalid:
		_fail(item)
		return
	# Screen completion can immediately queue the second paired wave.
	if _probe.tasks.is_empty() or _probe.tasks.back().size() == 5:
		item.probe_trials += 1
	if not _probe.tasks.is_empty(): return
	item.probe_pruned += _probe.report.size() - _probe._finalists.size()
	var response: Array = _probe.best()
	_probe = null
	_answers[_answer_key] = response.duplicate(true)
	_commit_response(item,response)

func _commit_response(item: Dictionary,response: Array) -> void:
	if not apply(game,response):
		_fail(item)
		return
	item[_role] += 1
	if _role == "replies": _answered = true
	if _role == "adaptations": _adapted = true
	_follow_on = false

func _begin_trial() -> bool:
	var task: Array = tasks.back()
	var item: Dictionary = task[1]
	if task.size() == 5:
		if _match_search: bot.begin_rollout(hash([viewer,root_round,task[4]]))
		game.state = World.fork(task[0])
		if item.action[0] == "formation":
			var decks := [[],[]]
			decks[viewer] = item.action[1]
			decks[1-viewer] = _opposing_decks[task[0]]
			var result := game.enter_battle(decks,false)
			game.finish_battle(result.battle)
		elif not apply(game, item.action):
			_fail(item)
			return false
		_answered = false
		_adapted = false
		_follow_on = item.action[0] in ["draw","reveal","buy","sell","sell_support"]
		task.append(true)
	return true

# The offline tree can override projected choices without changing Hard's policy.
func _resolve_turn() -> bool:
	bot.resolve(game)
	return true

func _projected_lineup(seat: int) -> Array:
	return bot.formation(game,seat)

func _resolve_formation() -> void:
	# Both players commit before either lineup is applied.
	var result := game.enter_battle([_projected_lineup(0),_projected_lineup(1)],false)
	game.finish_battle(result.battle)

# Advance one round, yielding whenever a response search begins.
func advance_round(allow_probe := false) -> void:
	var s := game.state
	for i in 120:
		if allow_probe and _start_probe(): return
		match s.phase:
			"score": return
			"draft": game.pick_draft(s.active,_rollout_pick())
			"formation": _resolve_formation()
			_:
				if not _resolve_turn():
					_fail(tasks.back()[1])
					return
	if s.phase != "score": _fail(tasks.back()[1])

func project_next_round() -> bool:
	if game.state.phase != "score" or game.state.winner >= 0: return false
	return game.next_round(_recovery_choices(game), game.first_chooser(), bot.projected_starter(game))

# One call evaluates at most one round, including when a response is pending.
func step() -> void:
	var task: Array = tasks.back()
	if _probe != null:
		_probe_slice(task[1])
		return
	if not _begin_trial(): return
	advance_round(task[3])
	if _probe != null or _invalid: return
	if game.state.phase != "score": return
	if game.state.round_number < root_round + int(task[2]) - 1 and project_next_round(): return
	_finish_trial()

func _finish_trial() -> void:
	var task: Array = tasks.back()
	var item: Dictionary = task[1]
	var s := game.state
	var terminal_score := s.winner >= 0
	item.samples += 1
	item.terminal += int(terminal_score)
	item.wins += int(s.winner == viewer)
	var immediate_loss := int(s.winner == 1-viewer and s.round_number == root_round)
	item.quick_losses += immediate_loss
	item.quick_wins += int(s.winner == viewer and s.round_number == root_round)
	item.unresolved = item.samples - item.terminal
	item.losses = item.terminal - item.wins
	if task[3]:
		item.deep += 1
		item.refinement += int(_refining)
		item.deep_terminal += int(terminal_score)
		item.deep_wins += int(s.winner == viewer)
		item.deep_quick_losses += immediate_loss
		item.deep_quick += int(s.winner == viewer and s.round_number == root_round)
	if _match_search:
		# Conservative win fraction. Unfinished trials never earn a win.
		item.estimate = float(item.deep_wins) / item.deep if item.deep else float(item.wins) / item.samples
	else:
		var result_value := float(s.winner == viewer) if terminal_score else cutoff()
		item.estimate += (result_value - item.estimate) / item.samples
	if not task[3]:
		item.screen = item.estimate
		item.screen_samples = item.samples
		item.screen_wins = item.wins
		item.screen_terminal = item.terminal
	tasks.pop_back()
	if tasks.is_empty():
		if not _long_worlds.is_empty(): _refine()
		elif not _leader_worlds.is_empty(): _refine_leaders()

func cutoff() -> float:
	# An uncalibrated positional prior for truncated games. No battle power
	# substitutes for a resolved victory. Value permanent units in recovery.
	var lead := 0.0
	var s := game.state
	var distance := s.target - maxi(s.scores[0],s.scores[1])
	var horizon := clampf(float(distance) / 4.0, 0.15, 1.0)
	for seat in 2:
		var p: Dictionary = s.players[seat]
		# A stockpile loses marginal value beyond two tier-3 purchases.
		# At match point, territory and deployable strength matter most.
		var economy: float = mini(p.water,6) * 0.075 + p.support.size() * 0.15
		var score: float = float(s.scores[seat]) * 0.62 + economy * horizon
		score += p.gear.size() * 0.105 + bot.total(game,p.units) * 0.075
		score += bot.total(game,p.recover) * 0.055 * horizon
		for field in s.board.fields.size():
			if game.control(field) == seat:
				score += float(s.board.fields[field].vp) * (0.40 - 0.16 * horizon)
		lead += score if seat == viewer else -score
	return clampf(1.0 / (1.0 + exp(-lead)), 0.03, 0.97)

func best() -> Array:
	var pool := report if _finalists.is_empty() else _finalists
	if pool.is_empty() or _invalid: return []
	var selected: Dictionary = pool.front()
	for item in pool:
		if _better(item,selected): selected = item
	return selected.action
