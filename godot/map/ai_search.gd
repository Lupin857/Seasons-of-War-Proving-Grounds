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
var _finalists := []


static func choices(r: Rules) -> Array:
	var s := r.state
	var seat := s.active
	var actions := []
	match s.phase:
		"draft":
			for i in s.draft.size(): actions.append(["draft", i])
		"planning":
			for action in Rules.ACTIONS:
				for field in s.board.stacks.size():
					if r.can_place_order(seat, action, field): actions.append(["plan",action,field])
		"resolve":
			for at in r.exposed(seat): actions.append(["reveal",at])
		"move":
			var origin := r.origins(seat, s.order.at)
			var strongest := r.strongest(origin, mini(s.order.get("pack_limit", Rules.CAP), Rules.CAP))
			# Compare attacking with a small force vs sending everyone. Include
			# singles for low-cost captures, even from a lone garrison.
			var ids := []
			for unit in strongest:
				ids.append(unit.id)
				actions.append(["move",ids.duplicate()])
			for unit in origin:
				if unit != strongest[0]: actions.append(["move",[unit.id]])
			# The Ribs explicitly rewards two attackers. Distinct equal-power
			# pairs may resolve very differently after their abilities trigger.
			if s.order.at == 1 and strongest.size() >= 2:
				for i in strongest.size():
					for j in range(i + 1, strongest.size()):
						if i == 0 and j == 1: continue
						actions.append(["move",[strongest[i].id,strongest[j].id]])
			actions.append(["pass"])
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
				for cost in [1,2,3]:
					if m.can_draw(cost): actions.append(["draw",cost])
			else:
				var offers := r.shop_offers()
				for i in offers.size():
					if not r.can_start_purchase(seat, i): continue
					var card: Dictionary = s.cards[offers[i]]
					var pool := r.at(seat,s.order.at)
					if card.kind == "unit" and pool.size() >= Rules.CAP:
						actions.append(["buy",i,r.strongest(pool).back().id])
					elif card.kind == "support" and s.players[seat].support.size() >= Rules.CAP:
						for j in Rules.CAP: actions.append(["buy",i,j])
					else:
						actions.append(["buy",i,-1])
				if m.can_sell() and (m.unit_buys > 0 or m.market_buys > 0):
					for unit in r.recovering(seat):
						if r.sale_cost(unit.id) > 0: actions.append(["sell",unit.id])
				actions.append(["pass"] if m.fence_offers.is_empty() else ["skip"])
	return actions

static func apply(r: Rules, action: Array) -> bool:
	var seat := r.state.active
	match action[0]:
		"draft": return r.pick_draft(seat, action[1])
		"plan": return r.place_order(seat, action[1], action[2])
		"reveal": return r.reveal(action[1])
		"deploy": return r.deploy_pipewalker(action[1])
		"draw": return r.draw_units(seat, action[1])
		"shift": return r.produce_shift(action[1], action[2])
		"buy": return r.buy(action[1], action[2])
		"skip": return r.skip_fence()
		"sell": return r.sell(action[1])
		"pass":
			r.finish_order()
			return true
		"move":
			var field: int = r.state.order.at
			var moving := r.origins(seat, field).filter(func(u): return u.id in action[1])
			var keep := r.strongest(r.at(seat,field) + moving).map(func(u): return u.id)
			return r.move(action[1], keep)
	return false

func start(r: Rules, fast: bool) -> void:
	viewer = r.state.active
	root_round = maxi(1,r.state.round_number)
	for action in choices(r):
		var tie := 0
		if action[0] == "move" and r.control(r.state.order.at) == 1 - viewer:
			# Prefer robust attacks when sampled opponents all lose. Use
			# guaranteed pre-battle buffs without reading hidden defenders.
			for unit in r.origins(viewer,r.state.order.at):
				if unit.id in action[1]:
					tie += r.strength(unit) + int(unit.name == "Drill Instructor")
			if r.state.board.location_name(r.state.order.at) == "The Ribs" and action[1].size() <= 2: tie += 2
		report.append({"action":action,"tie":tie,"samples":0,"wins":0,"terminal":0,"estimate":0.0})
	if report.size() < 2: return
	game = Rules.new(10, 1, false)
	for sample in (1 if fast else 5):
		var world := World.sample(r.state, 1009 + root_round * 173 + viewer * 31 + sample * 7919)
		if sample >= 3:
			_long_worlds.append(world)
		else:
			for item in report: tasks.append([world,item,1])

func _better(a: Dictionary,b: Dictionary) -> bool:
	if is_equal_approx(a.estimate,b.estimate): return a.tie > b.tie
	return a.estimate > b.estimate

# Spend the terminal playout budget on the two highest-rated continuations.
# Do not compare those refined estimates against unrefined alternatives.
func _refine() -> void:
	var ordered := report.duplicate()
	ordered.sort_custom(_better)
	_finalists = ordered.slice(0,2)
	for world in _long_worlds:
		for item in _finalists: tasks.append([world,item,18])
	_long_worlds.clear()

# One trial advances at most one round per slice. A terminal score always
# overrides the heuristic. Keep the count separate for reporting uncertainty.
func step() -> void:
	var task: Array = tasks.back()
	var item: Dictionary = task[1]
	if task.size() == 3:
		game.state = World.fork(task[0])
		if not apply(game, item.action):
			push_error("Invalid search action " + str(item.action))
			tasks.pop_back()
			return
		task.append(true)
	var s := game.state
	for i in 120:
		match s.phase:
			"score":
				var terminal := s.winner >= 0
				if terminal or s.round_number >= root_round + int(task[2]) - 1: break
				var keep := game.strongest(game.recovering(0)).map(func(u): return u.id)
				if game.next_round(keep): return
				break
			"draft": game.pick_draft(s.active,0)
			"formation":
				var result := game.enter_battle([bot.formation(game,0),bot.formation(game,1)])
				game.finish_battle(result.battle)
			_: bot.resolve(game)
	var terminal_score := s.winner >= 0
	var result_value := float(s.winner == viewer) if terminal_score else _cutoff()
	item.samples += 1
	item.terminal += int(terminal_score)
	item.wins += int(s.winner == viewer)
	item.estimate += (result_value - item.estimate) / item.samples
	tasks.pop_back()
	if tasks.is_empty() and not _long_worlds.is_empty(): _refine()

func _cutoff() -> float:
	# An uncalibrated positional prior for truncated games. No battle power
	# substitutes for a resolved victory. Value permanent units in recovery.
	var lead := 0.0
	for seat in 2:
		var s := game.state
		var p: Dictionary = s.players[seat]
		var score := float(s.scores[seat]) * 0.54 + float(p.water) * 0.075
		score += p.support.size() * 0.15 + p.gear.size() * 0.105
		score += bot.total(game,p.units + p.recover) * 0.075
		for field in 3:
			if game.control(field) == seat: score += 0.22
		lead += score if seat == viewer else -score
	return 1.0 / (1.0 + exp(-lead))

func best() -> Array:
	var pool := report if _finalists.is_empty() else _finalists
	var selected: Dictionary = pool.front()
	for item in pool:
		if _better(item,selected): selected = item
	return selected.action
