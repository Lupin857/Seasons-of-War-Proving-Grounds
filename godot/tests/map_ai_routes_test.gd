extends "res://tests/map_ai_tree_openings_test.gd"
const Candidate = preload("res://map/ai_tree.gd")

class CountingTree extends Candidate:
	var requests := 0
	func _search_choices(r: Rules) -> Array:
		requests += 1
		return super._search_choices(r)

var tested := 0
var hits := 0
var misses := 0

# Enumerate every reachable order-count vector, then reach it by dispatching
# actual orders. Change both the existing stacks and the rival's orders.
func _prefix(source: Rules, seat: int, spent: Array, alternate: bool) -> Rules:
	var game := Rules.new(10,1,false,World.fork(source.state))
	game.state.active = seat
	game.state.first = seat
	for title in spent:
		var legal := Search.choices(game,true).filter(func(a): return a[1] == title)
		check(Search.apply(game,legal.back() if alternate else legal.front()),"actor prefix")
		var opposing := Search.choices(game,true)
		check(Search.apply(game,opposing.front() if alternate else opposing.back()),"rival prefix")
	return game

func _compare(tree: CountingTree, game: Rules, key: int, expect_hit: bool) -> void:
	var reference := Rules.new(10,1,false,World.fork(game.state))
	var plain := Candidate.new()
	plain.game = reference
	plain.bot.begin_rollout(key)
	tree.game = game
	tree.bot.begin_rollout(key)
	var menu := Search.choices(reference,true)
	var chosen := plain._sample_continuation(menu)
	var before := tree.requests
	check(Search.apply(reference,chosen) and tree._resolve_turn(),"dispatched planning action")
	check(_stamp(reference.state) == _stamp(game.state),"exact command and resulting position")
	check(tree.requests - before == int(not expect_hit),"only first visit generates a menu")
	for seat in 2:
		check(tree.bot._streams[seat].state == plain.bot._streams[seat].state,"both streams remain aligned")
		check(tree.bot.rollout_index(seat,997) == plain.bot.rollout_index(seat,997),"next draw")
	if tree._base == null:
		check(tree._planning_menus.is_empty(),"standalone projections cannot retain routes")
		return
	if expect_hit: hits += 1
	else: misses += 1
	tested += 1

func _layout(tree: CountingTree, source: Rules) -> void:
	tree.start(source,false)
	check(tree._planning_menus.is_empty() and tree._base == source.state,"fresh search scope")
	var radix := Rules.COPIES_PER_ACTION + 1
	var states := int(pow(radix,Rules.ACTIONS.size()))
	var entries := 0
	for seat in 2:
		for code in states:
			var spent := []
			var value: int = code
			for title in Rules.ACTIONS:
				for i in (value % radix): spent.append(title)
				value = floori(float(value)/radix)
			if spent.size() >= Rules.ORDERS_PER_ROUND: continue
			entries += 1
			for trial in 6:
				var r := _prefix(source,seat,spent,trial%2 == 1)
				var key := [seat]
				for title in Rules.ACTIONS: key.append(r.state.players[seat].orders[title])
				var expected := tree._group_choices(Search.choices(r,true))
				_compare(tree,r,137+trial+code*7,trial > 0)
				check(tree._planning_menus.size() == entries,"unique entry per seat and order vector")
				check(tree._planning_menus.get(key) == expected,"matching commands, intent groups and target order")
				if failures: return

func _initialize() -> void:
	var tree := CountingTree.new()
	tree._enabled = true
	_compare(tree,Rules.new(10,538733,false),91,false)
	var source := Rules.new(10,538733,false)
	var stamp := _stamp(source.state)
	_layout(tree,source)
	check(stamp == _stamp(source.state),"first root unchanged")
	var changed := Rules.new(10,538733,false)
	changed.state.board.fields.reverse()
	check(Search.choices(source,true) != Search.choices(changed,true),"river changes legal locations")
	if not failures: _layout(tree,changed)
	tree.start(source,true)
	check(tree._planning_menus.is_empty() and not tree._enabled,"disabled restart clears previous menus")
	tree.start(Rules.new(1,538733,false),false)
	while not failures and not tree.tasks.is_empty(): tree.step()
	check(not tree.best().is_empty() and tree._planning_menus.is_empty(),"completed decision releases menus")
	if not failures: print("PASS planning command and stream parity ",tested," cases ",misses," misses ",hits," hits")
	quit(int(failures > 0))
