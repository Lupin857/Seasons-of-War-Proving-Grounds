extends SceneTree
const Rules=preload("res://map_rules.gd")
const Search=preload("res://map/ai_search.gd")

func _initialize():
	var trace=FileAccess.open(ProjectSettings.globalize_path("res://../.playtest/native-map/hard.trace"),FileAccess.WRITE)
	for seed_value in [538733,1,3,10]:
		var g=Rules.new(10,seed_value,true)
		var s=g.state
		for i in 5:
			if i==4 and s.phase!="planning": break
			var ai=Search.new()
			ai.start(g,false,"hard")
			while not ai.tasks.is_empty(): ai.step()
			assert(not ai._invalid)
			var a=ai.best()
			var index=ai.report.map(func(x):return x.action).find(a)
			trace.store_line("R %d %d %d %d" % [seed_value,i,index,ai.report.size()])
			for x in ai.report:
				trace.store_line(" ".join([x.tie,x.samples,x.wins,x.terminal,x.quick_wins,x.quick_losses,x.deep,x.deep_wins,x.probe_trials,x.probe_hits,x.replies,x.adaptations,x.follow_ons]))
			trace.flush()
			assert(Search.apply(g,a))
			if s.phase!="draft" and s.phase!="planning": break
	trace.store_line("END")
	trace.close()
	print("PASS Hard reference decisions")
	quit()
