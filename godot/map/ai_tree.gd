extends "res://map/ai_search.gd"
## Experimental single-observer information-set tree. Every iteration starts
## with a fresh determinization shared by a batch of competing root actions.
## Only our decisions learn from the outcome. The rival acts via its own
## seeded policy, so it cannot learn our hidden order from a root backup.

const MAX_DEPTH := 12
const EXPLORATION := 1.2
# Keep unusual lines (including early exits and immediate resales) reachable
# on one in eight projected visits. Root and tree menus are always complete.
const SHOP_EXPLORATION_INTERVAL := 8
const MOVE_EXPLORATION_INTERVAL := 8
var _base
var _budget := 0
var _reserve_limit := 0
var _completed := 0
var _batch := 0
var _sources := []
var _trace := []
var _extend := false
var _enabled := false
var _planning_menus := {}

func _trial_budget(multiplier: int) -> int:
	var limit := maxi(3 * report.size() + 4,72) * clampi(multiplier,1,4)
	# Three full sweeps, then paired trials only.
	return limit + (limit - 3 * report.size()) % 2

func start(r: Rules, fast: bool, difficulty: String = "hard", budget_multiplier := 1, probing := false, formation_seat := -1, probe_index := 0) -> void:
	_enabled = difficulty == "hard" and not fast and not probing
	_base = null
	_planning_menus.clear()
	_sources.clear()
	_trace.clear()
	_batch = 0
	_completed = 0
	if not _enabled:
		super.start(r,fast,difficulty,budget_multiplier,probing,formation_seat,probe_index)
		return
	# Reuse Hard's legal root, diagnostics, first paired world and simultaneous
	# formation sampling. Fast Hard gives exactly one screen and no probes.
	super.start(r,true,"hard",1,false,formation_seat)
	_budget = 0 if tasks.is_empty() else _trial_budget(budget_multiplier)
	_reserve_limit = _trial_budget(2 * clampi(budget_multiplier,1,4))
	for item in report:
		item.tree_steps = 0
		item.tree_depth = 0
		item.tree_budget = _budget
		item.tree_reserve = 0
		item.pass_probes = 0
		item.pass_wins = 0
		item.pass_unresolved = 0
		item.gear_probes = 0
		item.gear_worlds = 0
		item.gear_combats = 0
		item.gear_wins = 0
		item.gear_unresolved = 0
		item.gear_decisive = 0
		item.work = 0
		_sources.append({"item":item,"children":{}})
	if tasks.is_empty(): return
	_base = r.state
	_batch = 1
	if r.state.phase == "planning":
		var ceiling: int = r.state.scores[1-viewer]
		for field in r.state.board.fields: ceiling += int(field.vp)
		if ceiling >= r.state.target:
			_planning_tie = hash(_observable_stack(r.state)) + 1

func _search_choices(r: Rules) -> Array:
	return choices(r,_enabled)

func _observable_stack(s) -> Array:
	var result := []
	for at in s.board.stacks.size():
		for order in s.board.stacks[at]:
			result.append([at,order.seat,order.action if order.seat == viewer else ""])
	return result

func _key(s, options: Array) -> PackedByteArray:
	var other: Dictionary = s.players[1-viewer]
	var backs := PackedInt32Array()
	backs.resize(2 * s.board.stacks.size())
	for unit in other.units:
		backs[2 * unit.at + int(unit.name == "Drifter")] += 1
	var m = s.market
	var sizes := [m.unit_decks[0].size(),m.unit_decks[1].size(),m.unit_decks[2].size()]
	var hand := [m.hand,m.fence_offers,m.pending_offers,m.unit_buys,m.market_buys,m.draws,
		m.offer_source,m.fallback,m.workshop,m.fence_count,s.deployment,s.workshop_buys] if s.phase == "shop" else []
	# Structural equality, no world seed, deck order or private enemy actions.
	return var_to_bytes([s.phase,s.round_number,s.first,s.scores,s.players[viewer],
		backs,other.water,other.support,other.arm,other.sh,other.recover.size(),other.gear.size(),
		s.sightings,s.seen_gear,s.unrevealed_orders,_observable_stack(s),s.order,
		s.draft,s.produce_moves,s.pack_route,m.row,sizes,hand,options])

func _ucb(wins: int, visits: int, total: int) -> float:
	if visits == 0: return INF
	return float(wins)/visits + EXPLORATION * sqrt(log(float(total)+1.0)/visits)

func _next_batch() -> void:
	# A zero-win screen may hide a narrow continuation. Extend once, using
	# the same paired worlds as the larger explicit budget (at most 4x).
	if _completed >= _budget and _budget < _reserve_limit and report.all(func(row): return row.wins == 0):
		_budget = _reserve_limit
	if _completed >= _budget:
		_base = null
		_planning_menus.clear()
		_sources.clear()
		_opposing_decks.clear()
		return
	var rows := report.duplicate()
	if _batch >= 3:
		for row in rows: row.priority = _ucb(row.wins,row.samples,_completed)
		rows.sort_custom(func(a,b): return a.priority > b.priority if a.priority != b.priority else a.tie > b.tie)
		rows.resize(2)
	var world := World.sample(_base,1009 + root_round*173 + viewer*31 + _batch*7919,viewer)
	if report[0].action[0] == "formation":
		game.state = world
		var answers := Formation.choices(game,1-viewer,bot)
		_opposing_decks.clear()
		_opposing_decks[world] = answers[posmod(hash([_batch,viewer,root_round]),answers.size())][1]
	for row in rows: tasks.append([world,row,MATCH_LIMIT,false,_batch])
	_batch += 1

# Progressive widening. The action list is part of this observation, so a
# legal menu can never be reused against an incompatible sampled position.
func _select(options: Array) -> Array:
	var parent: Dictionary = _trace.back()
	var key := _key(game.state,options)
	if not parent.children.has(key):
		parent.children[key] = {"visits":0,"offset":posmod(hash(key),options.size()),"edges":[]}
		# A private hand may occur only once. On its first observation use
		# a coherent visit instead of committing a random sale or pass.
		# No tree edge owns that rollout. Widen normally on a repeat.
		if game.state.phase == "shop":
			_extend = false
			return []
	var node: Dictionary = parent.children[key]
	var edges: Array = node.edges
	var width := mini(options.size(),1 + floori(sqrt(float(node.visits))))
	var chosen: Dictionary
	if edges.size() < width:
		chosen = {"index":(node.offset + edges.size()) % options.size(),"wins":0,"visits":0,"children":{}}
		edges.append(chosen)
		_extend = false
	else:
		var best_value := -INF
		for edge in edges:
			var value := _ucb(edge.wins,edge.visits,node.visits)
			if value > best_value:
				chosen = edge
				best_value = value
	node.visits += 1
	_trace.append(chosen)
	return options[chosen.index]

# Group equivalent intents before sampling. An offer with five possible
# replacements gets one draw, as does selling regardless of roster size.
# Planning picks an order first, then one of its legal destinations.
func _group_choices(options: Array) -> Array:
	var groups := {}
	for action in options:
		var key: Variant = action
		match action[0]:
			"plan", "buy", "move": key = action[1]
			"sell", "sell_support": key = "sell"
		if not groups.has(key): groups[key] = []
		groups[key].append(action)
	return groups.values()

func _sample_groups(groups: Array) -> Array:
	var seat := game.state.active
	var index := bot.rollout_index(seat,groups.size())
	if index < 0: return []
	var targets: Array = groups[index]
	var target := bot.rollout_index(seat,targets.size())
	return targets[target] if target >= 0 else []

func _sample_continuation(options: Array) -> Array:
	return _sample_groups(_group_choices(options))

# One search fixes the field layout. OrderRules.can_place_order then depends
# only on whose planning turn this is and that actor's remaining copies.
# Cache ordered legal commands only. Redraw both choices on every visit.
func _sample_plan() -> Array:
	var seat := game.state.active
	var orders: Dictionary = game.state.players[seat].orders
	var key := [seat]
	for action in Rules.ACTIONS: key.append(orders[action])
	if not _planning_menus.has(key):
		_planning_menus[key] = _group_choices(_search_choices(game))
	return _sample_groups(_planning_menus[key])

# Snapshot before the first simulated action, including a root purchase.
# Unit IDs increase. New supports append after any replacement, so even
# identical support titles can be separated using the surviving old prefix.
func _shop_entry(s) -> Dictionary:
	return {"last_id":s.board.next_id, "supports":s.players[s.active].support.size()}

func _shop_track(entry: Dictionary, s, action: Array) -> void:
	var removed := -1
	if action[0] == "sell_support":
		removed = action[1]
	elif action[0] == "buy" and action[2] >= 0 and s.cards[s.market.offer_at(action[1])].kind == "support":
		removed = action[2]
	if removed >= 0 and removed < entry.supports: entry.supports -= 1

# Price a sale sequence through Rules. The probe never draws, buys or
# looks at future stock. An optional retry preserves unit-sale triggers.
func _funding_capacity(sales: Array, ceiling: int, funding: Array, units_first := false) -> int:
	var seat := game.state.active
	var probe := Rules.new(game.state.target,1,false,World.fork(game.state))
	var first := []
	var later := []
	for action in sales:
		if action[0] == "sell": first.append(action)
		elif units_first: later.append(action.duplicate())
		else: first.append(action.duplicate())
	for pool in [first,later]:
		while not pool.is_empty():
			var sale: Array = pool.pop_at(bot.rollout_index(seat,pool.size()))
			if not apply(probe,sale): return -1
			funding.append({"command":sale,"water":probe.state.players[seat].water})
			if probe.state.players[seat].water >= ceiling: return probe.state.players[seat].water
			if sale[0] == "sell_support":
				for other in pool:
					if other[0] == "sell_support" and other[1] > sale[1]: other[1] -= 1
	return probe.state.players[seat].water

func _sales_needed(funding: Array, price: int) -> int:
	for i in funding.size():
		if funding[i].water >= price: return i + 1
	return 2147483647

func _planned_sales(entry: Dictionary) -> Array:
	var menu := []
	_append_sales(game,menu)
	var sales := []
	for action in menu:
		if action[0] == "sell" and action[1] <= entry.last_id: sales.append(action)
		elif action[0] == "sell_support" and action[1] < entry.supports: sales.append(action)
	return sales

func _planned_shop_action(entry: Dictionary, plan: Dictionary) -> Array:
	var s := game.state
	var m := s.market
	var seat := s.active
	if not s.deployment.is_empty() or not m.fence_offers.is_empty():
		return _sample_continuation(_search_choices(game))
	if not m.ready():
		# Choose a deck before observing the pair. Even a saving plan can
		# draw into a bonus offer, which has its own purchase allowance.
		var draws := []
		_append_draws(game,draws)
		return _sample_continuation(draws)
	if plan.remaining == 0: return ["pass"]
	var water: int = s.players[seat].water
	var sales := []
	if plan.slot < 0:
		var offers := game.shop_offers()
		var targets := []
		var prices := []
		prices.resize(offers.size())
		var ceiling := water
		for i in offers.size():
			if not m.allows(i): continue
			prices[i] = game.shop_price(offers[i])
			ceiling = maxi(ceiling,prices[i])
			targets.append(i)
		plan.funding.clear()
		var capacity := water
		var retry := []
		if ceiling > water:
			sales = _planned_sales(entry)
			if not sales.is_empty():
				capacity = _funding_capacity(sales,ceiling,plan.funding)
				if capacity < 0: return []
			var reachable := capacity
			# A mixed sequence may reach the price but spend an extra asset
			# by removing a support that would boost a later sale.
			if (capacity < ceiling or plan.funding.size() > 1) and sales.any(func(a): return a[0] == "sell") and sales.any(func(a): return a[0] == "sell_support"):
				var alternative := _funding_capacity(sales,ceiling,retry,true)
				if alternative < 0: return []
				reachable = maxi(capacity,alternative)
			targets = targets.filter(func(i): return prices[i] <= reachable)
		if targets.is_empty(): return ["pass"]
		plan.slot = targets[bot.rollout_index(seat,targets.size())]
		var price: int = prices[plan.slot]
		if price > water and not retry.is_empty() and _sales_needed(retry,price) < _sales_needed(plan.funding,price):
			plan.funding = retry
		plan.hand = m.hand.size()
	# Selling the last available unit can reopen a draw on an exhausted
	# market. Keep a public target attached to its slot after the draw.
	if plan.slot >= plan.hand:
		plan.slot += m.hand.size() - plan.hand
		plan.hand = m.hand.size()
	if game.shop_price(m.offer_at(plan.slot)) > water:
		# Only execute the shortest prefix still needed at the real price.
		if sales.is_empty(): sales = _planned_sales(entry)
		if plan.funding.is_empty() or plan.funding.front().command not in sales: return []
		return plan.funding.pop_front().command
	var buys := []
	_append_offer(game,plan.slot,buys)
	return _sample_continuation(buys)

# Local to one visit. No intended purchase, sale history or private hand
# survives a phase change. The actual commands still run through Rules.
func _project_shop(planned: bool, entry: Dictionary = {}) -> bool:
	var s := game.state
	if s.phase != "shop": return false
	var seat := s.active
	var m := s.market
	var plan := {"remaining":0, "slot":-1, "hand":0, "funding":[]}
	if planned:
		if entry.is_empty(): entry = _shop_entry(s)
		var quota := m.unit_buys + m.market_buys
		if m.fallback: quota = mini(1,quota)
		plan.remaining = bot.rollout_index(seat,quota+1)
		if plan.remaining < 0: return false
	for i in 120:
		var action := _planned_shop_action(entry,plan) if planned else _sample_continuation(_search_choices(game))
		if action.is_empty(): return false
		if planned:
			_shop_track(entry,s,action)
			if action[0] == "buy" and m.fence_offers.is_empty():
				plan.remaining -= 1
				plan.slot = -1
		if not apply(game,action): return false
		if s.phase != "shop" or s.active != seat: return true
	return false

func _visit_shop(entry: Dictionary = {}) -> bool:
	var draw := bot.rollout_index(game.state.active,SHOP_EXPLORATION_INTERVAL)
	return draw >= 0 and _project_shop(draw != 0,entry)

func _projected_lineup(seat: int) -> Array:
	var base := super._projected_lineup(seat)
	if not _enabled: return base
	if base.size() == 1 and base[0].map_id >= 0 and Formation.Gear.capacity(base[0]) == 1 \
			and not game.state.players[seat].gear.is_empty() and _can_close_round(seat):
		var best := _contested_gear(seat)
		if not best.is_empty(): return best
	return Formation.projected(game,seat,bot,base)

# Compare fully committed single-slot alternatives. The formation owner
# determines which tokens can legally accompany each piece of equipment.
func _contested_gear(seat: int) -> Array:
	var by_item := {}
	for option in Formation.choices(game,seat,bot):
		var fighter: Dictionary = option[1][0]
		var gear := Formation.Gear.items(fighter)
		if gear.size() != 1: continue
		var name: String = gear[0]
		if by_item.has(name):
			var previous: Dictionary = by_item[name][0]
			if fighter.arm < previous.arm or fighter.sh < previous.sh: continue
		by_item[name] = option[1]
		if by_item.size() > 2: return []
	if by_item.size() != 2: return []

	var s := game.state
	var row: Dictionary = tasks.back()[1] if not tasks.is_empty() else {}
	row.gear_probes = row.get("gear_probes",0) + 1
	var trial: int = tasks.back()[4] if not tasks.is_empty() and tasks.back().size() > 4 else 0
	var kits := by_item.values()
	var robust := [true,true]
	var unresolved := false
	for sample_id in 2:
		# Redetermine from the actor's own observations. Neither a private
		# proposed enemy lineup nor its hidden reserve determines the seed.
		var key := hash(["gear",seat,s.round_number,s.battle.at,trial,sample_id])
		var world := World.sample(s,1 if key == 0 else key,seat)
		row.gear_worlds = row.get("gear_worlds",0) + 1
		var sampled := Rules.new(s.target,1,false,world)
		var replies := Formation.choices(sampled,1-seat,bot)
		if replies.is_empty() or replies.size() > 2: return []
		for reply in replies:
			for i in kits.size():
				var probe := Rules.new(s.target,1,false,World.fork(world))
				var decks := [[],[]]
				decks[seat] = kits[i].duplicate(true)
				decks[1-seat] = reply[1].duplicate(true)
				var battle := probe.enter_battle(decks,false)
				probe.finish_battle(battle.battle)
				row.gear_combats = row.get("gear_combats",0) + 1
				var terminal := probe.state.phase == "score" and probe.state.winner >= 0
				var win := terminal and probe.state.winner == seat
				row.gear_wins = row.get("gear_wins",0) + int(win)
				row.gear_unresolved = row.get("gear_unresolved",0) + int(not terminal)
				if not terminal: unresolved = true
				if not win: robust[i] = false
	if unresolved or robust[0] == robust[1]: return []
	row.gear_decisive = row.get("gear_decisive",0) + 1
	return kits[0] if robust[0] else kits[1]

# The public score ceiling is a cheap rejection test, never an evaluation.
func _can_close_round(actor: int) -> bool:
	var s := game.state
	for stack in s.board.stacks:
		if not stack.is_empty(): return false
	var ceiling: int = s.scores[actor]
	for field in s.board.fields: ceiling += maxi(0,int(field.vp))
	return ceiling >= s.target

# Only an immediate, rules-confirmed win can override a projected move.
func _winning_pass() -> bool:
	var s := game.state
	var actor := s.active
	if not _can_close_round(actor): return false
	# Fork the already sampled world. A pass can still leave a follow-up
	# decision or overtime. Inspect only the outcome, never the rotated stock.
	var probe := Rules.new(s.target,1,false,World.fork(s))
	if not apply(probe,["pass"]): return false
	var terminal := probe.state.phase == "score" and probe.state.winner >= 0
	var won := terminal and probe.state.winner == actor
	if not tasks.is_empty():
		var item: Dictionary = tasks.back()[1]
		item.pass_probes = item.get("pass_probes",0) + 1
		item.pass_wins = item.get("pass_wins",0) + int(won)
		item.pass_unresolved = item.get("pass_unresolved",0) + int(not terminal)
	return won

# Share this path for the rival inside the tree and both actors beyond it.
func _resolve_turn() -> bool:
	if not _enabled: return super._resolve_turn()
	var s := game.state
	if s.phase == "shop": return _visit_shop()
	if s.phase == "move":
		# Always consider holding a last garrison on friendly moves. Sample
		# the wider march menu occasionally elsewhere, including on attacks.
		var origins := game.origins(s.active,s.order.at)
		if origins.is_empty(): return super._resolve_turn()
		if _winning_pass(): return apply(game,["pass"])
		var garrisons_only := game.control(s.order.at) == s.active and bot._marching_units(game,origins).is_empty()
		if not garrisons_only and bot.rollout_index(s.active,MOVE_EXPLORATION_INTERVAL) != 0:
			return super._resolve_turn()
	elif s.phase != "planning":
		return super._resolve_turn()
	var action := _sample_plan() if s.phase == "planning" and _base != null else _sample_continuation(_search_choices(game))
	return not action.is_empty() and apply(game,action)

func _prefix(item: Dictionary, entry: Dictionary) -> void:
	var s := game.state
	for i in 120:
		if not _extend or _trace.size() >= MAX_DEPTH:
			_extend = false
			if s.phase == "shop" and not entry.is_empty() and not _visit_shop(entry): _fail(item)
			return
		if s.phase != "shop": entry = {}
		if s.phase == "score": return
		if s.phase == "formation":
			_resolve_formation()
		elif s.active != viewer:
			if s.phase == "draft": game.pick_draft(s.active,bot.draft_pick(game))
			elif not _resolve_turn():
				_fail(item)
				return
		else:
			var options := _search_choices(game)
			if options.is_empty():
				_fail(item)
				return
			var action: Array = options.front() if options.size() == 1 else _select(options)
			if action.is_empty():
				if s.phase != "shop" or not _visit_shop(entry): _fail(item)
				return
			if s.phase == "shop":
				if entry.is_empty(): entry = _shop_entry(s)
				_shop_track(entry,s,action)
			if not apply(game,action):
				_fail(item)
				return
	_fail(item)

func step() -> void:
	if not _enabled:
		super.step()
		return
	var task: Array = tasks.back()
	var item: Dictionary = task[1]
	var entry := {}
	if task.size() == 5:
		_trace = [_sources[report.find(item)]]
		_extend = true
		if task[0].phase == "shop":
			entry = _shop_entry(task[0])
			_shop_track(entry,task[0],item.action)
	if not _begin_trial(): return
	item.work += 1
	if _extend: _prefix(item,entry)
	if _invalid: return
	if game.state.phase != "score": advance_round()
	if _invalid: return
	if game.state.round_number < root_round + MATCH_LIMIT - 1 and project_next_round(): return
	item.tree_steps += _trace.size()
	item.tree_depth = maxi(item.tree_depth,_trace.size())
	for i in range(1,_trace.size()):
		_trace[i].visits += 1
		_trace[i].wins += int(game.state.winner == viewer)
	_trace.clear()
	if _completed >= item.tree_budget: item.tree_reserve += 1
	_finish_trial()
	_completed += 1
	if tasks.is_empty(): _next_batch()
