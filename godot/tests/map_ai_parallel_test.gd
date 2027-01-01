extends "res://tests/map_ai_tree_openings_test.gd"
## Offline throughput diagnostic, one --workers=N per process, optional --tree.
## Compare PARALLEL_JOB against TREE_COST from the unthreaded --cost-only run.
## Each worker owns a contiguous slice of the same twelve opening decisions.
const WORKERS := [1,2,4,6,12]

class DecisionGroup:
	extends RefCounted
	# Populated on the main thread, including a separate catalog for each game.
	var games := []
	var bots := []

	func run() -> Array:
		var results := []
		for i in games.size():
			var tick := Time.get_ticks_usec()
			var action: Array = bots[i]._choose(games[i])
			var elapsed := Time.get_ticks_usec() - tick
			results.append([action,bots[i].last_report,elapsed])
		return results

func _verify(game: Rules, fixture: Dictionary, result: Variant) -> Dictionary:
	if not result is Array or result.size() != 3 or not result[0] is Array or not result[1] is Array or not result[2] is int:
		check(false,"missing decision %d" % fixture.index)
		return {}
	var action: Array = result[0]
	var ledger: Array = result[1]
	check(_stamp(game.state) == fixture.stamp and game.state.phase == fixture.phase,"unchanged fixture")
	check(not action.is_empty() and ledger.size() > 1 and result[2] > 0,"real decision")
	var selected := false
	var total := 0
	for b in ledger:
		if not b is Dictionary or not b.has_all(["action","invalid","samples","wins","losses","terminal","unresolved"]):
			check(false,"missing branch")
			return {}
		check(b.invalid == 0 and b.has("tree_depth") == fixture.tree and b.samples > 0,"valid branch")
		check(b.wins + b.losses == b.terminal and b.terminal + b.unresolved == b.samples,"accounted outcomes")
		if b.action == action: selected = true
		total += b.samples
	check(selected,"chosen action in ledger")
	if failures: return {}
	var digest := HashingContext.new()
	check(digest.start(HashingContext.HASH_SHA256) == OK,"digest start")
	check(digest.update(var_to_bytes([action,ledger])) == OK,"digest update")
	var fingerprint := digest.finish().hex_encode()
	check(fingerprint.length() == 64,"decision digest")
	check(Search.apply(game,action),"move applies")
	return {"action":action,"branches":ledger.size(),"samples":total,"digest":fingerprint,"us":result[2]}

func _batch(workers: int, tree: bool) -> void:
	var phases := ["draft","planning","shop"]
	var count := FRESH.size() * phases.size()
	if count != 12 or count % workers != 0:
		check(false,"expected twelve evenly distributed fixtures")
		return
	var stride := floori(float(count) / workers)
	var groups := []
	var fixtures := []
	for i in workers:
		var group := DecisionGroup.new()
		for slot in stride:
			var index := i * stride + slot
			var seed_value: int = FRESH[floori(float(index) / phases.size())]
			var phase: String = phases[index % phases.size()]
			var game := _position(seed_value,phase)
			var ai := AI.new("hard")
			ai.use_tree = tree
			group.games.append(game)
			group.bots.append(ai)
			fixtures.append({"index":index,"workers":workers,"tree":tree,"phase":phase,
				"seed":seed_value,"seat":game.state.active,"stamp":_stamp(game.state)})
		groups.append(group)
	if failures: return

	# No main-thread inspection, validation or early exit until all joins.
	var threads: Array[Thread] = []
	var returned := []
	var began := Time.get_ticks_usec()
	for group in groups:
		var thread := Thread.new()
		var status := thread.start(group.run)
		if status != OK: break
		threads.append(thread)
	for thread in threads:
		returned.append(thread.wait_to_finish())
	var elapsed := Time.get_ticks_usec() - began
	check(threads.size() == workers,"worker failed to start")
	if failures: return

	var total := 0
	var longest := 0
	for i in workers:
		if not returned[i] is Array or returned[i].size() != stride:
			check(false,"incomplete worker %d" % i)
			return
		for slot in stride:
			var fixture: Dictionary = fixtures[i * stride + slot]
			var row := _verify(groups[i].games[slot],fixture,returned[i][slot])
			if failures: return
			total += row.us
			longest = maxi(longest,row.us)
			fixture.merge(row)
	check(longest <= elapsed and elapsed > 0,"batch timing")
	if failures: return
	for row in fixtures: print("PARALLEL_JOB ",JSON.stringify(row))
	print("PARALLEL_BATCH ",JSON.stringify({"workers":workers,"tree":tree,"jobs":count,
		"us":elapsed,"job_sum_us":total,"job_max_us":longest}))

func _initialize() -> void:
	var workers := 0
	var tree := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--tree" and not tree:
			tree = true
		elif arg.begins_with("--workers=") and workers == 0:
			var value := arg.trim_prefix("--workers=")
			workers = value.to_int()
			check(workers in WORKERS and str(workers) == value,"expected --workers=1,2,4,6 or 12")
		else:
			check(false,"unknown or repeated argument " + arg)
	if not failures:
		check(workers in WORKERS,"supply --workers=N")
	if not failures: _batch(workers,tree)
	if not failures: print("PASS parallel opening decision workload")
	quit(int(failures > 0))
