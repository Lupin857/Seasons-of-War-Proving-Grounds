extends "res://tests/map_ai_tree_guard_test.gd"
## Test-only observer. Never serialize a world, action, key or private card.
class Observer extends "res://map/ai_tree.gd":
	var ids := {}
	var file: FileAccess

	func _select(options: Array) -> Array:
		var key := _key(game.state,options)
		if not ids.has(key): ids[key] = ids.size()
		var action := super._select(options)
		file.store_line("S %d %d %d %d %d" % [ids[key],options.size(),
			posmod(hash(key),options.size()),int(game.state.phase == "shop"),
			-1 if action.is_empty() else _trace.back().index])
		return action

	func _finish_trial() -> void:
		file.store_line("F %d %d" % [game.state.winner,int(game.state.round_number == root_round)])
		super._finish_trial()

	func record(source: Rules, multiplier: int, output: FileAccess) -> bool:
		file = output
		start(source,false,"hard",multiplier)
		file.store_line("R %d %d %d %d %d %d" % [report.size(),multiplier,viewer,
			int(_planning_tie != 0),_budget,_reserve_limit])
		for row in report:
			file.store_line("%d %d" % [row.tie,hash([_planning_tie,row.tie])])
		while not tasks.is_empty():
			var task: Array = tasks.back()
			if task.size() == 5:
				file.store_line("T %d %d" % [task[4], report.find(task[1])])
			step()
			if _invalid: return false
		var action := best()
		if action.is_empty(): return false
		file.store_line("E %d %d" % [report.map(func(row): return row.action).find(action),_completed])
		for row in report:
			file.store_line("%d %d %d %d %d %d %d" % [row.samples,row.wins,row.quick_wins,
				row.quick_losses,row.tree_steps,row.tree_depth,row.tree_reserve])
		return true

func _initialize() -> void:
	var output := FileAccess.open(ProjectSettings.globalize_path("res://../.playtest/ai-tree.trace"),FileAccess.WRITE)
	if output == null:
		quit(1)
		return
	for seat in 2:
		for phase in ["planning","shop","score"]:
			for multiplier in [1+seat,3+seat]:
				for twin in [false,true]:
					var source := position(seat,phase,twin)
					var before := snapshot(source)
					check(Observer.new().record(source,multiplier,output),"valid tree")
					check(before == snapshot(source),"unchanged source")
	if failures == 0:
		output.store_line("END")
		print("PASS AI tree oracle 24 searches")
	output.close()
	quit(int(failures > 0))
