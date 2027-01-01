extends SceneTree
## Manual smoke comparison, excluded from *_test.gd. Inputs are matched market seeds.
## Run with --headless --script res://tests/map_opening_smoke.gd -- 7
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Search = preload("res://map/ai_search.gd")
const MIX := [{"Produce":2,"Shop":1,"Mobilize":1},{"Produce":1,"Shop":1,"Mobilize":2}]

func _initialize() -> void:
	var seeds := OS.get_cmdline_user_args()
	if seeds.is_empty(): seeds.append("7")
	var start := Time.get_ticks_msec()
	var wins := [0,0]
	for key in seeds:
		if int(key) <= 0:
			quit(1)
			return
		for eco in 2:
			var winner := _play(int(key),eco)
			if winner < 0:
				quit(1)
				return
			wins[int(winner != eco)] += 1
			print("elapsed ms ",Time.get_ticks_msec()-start)
	print("Completed games ",2*seeds.size()," double Produce vs double Mobilize wins ",wins)
	quit()

func _play(key: int, eco: int) -> int:
	var game := Rules.new(10,key,true)
	var s := game.state
	var ai := AI.new()
	var remaining := MIX.duplicate(true)
	print("Seed ",key," double Produce seat ",eco," draft ",s.draft)
	var plan := [[],[]]
	for step in 1200:
		if s.phase == "planning" and s.round_number == 1:
			# Restrict the root choices only. Keep the live rules, opponent's
			# hidden order pool, and rollout bots unaware of the experiment.
			var counts: Dictionary = remaining[int(s.active != eco)]
			var search := Search.new()
			search.start(game,false)
			search.report = search.report.filter(func(item): return counts[item.action[1]] > 0)
			search.tasks = search.tasks.filter(func(task): return counts[task[1].action[1]] > 0)
			if search.report.is_empty(): return -1
			while not search.tasks.is_empty(): search.step()
			var action := search.best()
			counts[action[1]] -= 1
			plan[s.active].append(action[1] + str(action[2]))
			if not Search.apply(game,action): return -1
		elif s.phase == "formation":
			var result := game.enter_battle([ai.formation(game,0),ai.formation(game,1)])
			game.finish_battle(result.battle)
		elif s.phase == "score":
			if s.round_number == 1:
				if remaining.any(func(counts): return counts.values().any(func(n): return n != 0)): return -1
				print("Order placements ",plan," first scores ",s.scores)
			if s.winner >= 0:
				print("Winner ",s.winner," round ",s.round_number," final scores ",s.scores)
				return s.winner
			var keep := game.strongest(game.recovering(0)).map(func(unit): return unit.id)
			if not game.next_round(keep, game.first_chooser(), ai.choose_starter(game)): return -1
		else:
			ai.resolve(game)
	return -1
