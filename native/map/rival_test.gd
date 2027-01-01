extends SceneTree
const Rival = preload("res://rival.gd")
const Rules = preload("res://native_rules.gd")
var rules := Rules.new(10,538733,true)
var rival := Rival.new()
var calls := 0

func exercise() -> String:
	if not rules.is_ready() or not rival.bind_match(rules): return "setup"
	if not rules.client.configure(0,"hard",false,true): return "tree"
	var steps := 0
	while rules.state.winner < 0 and steps < 350:
		steps += 1
		var s = rules.state
		if s.phase == "battle":
			if rival.bind_match(rules): return "configuration changed during playback"
			rules.finish_battle(rules._settlement.duplicate(true))
			continue
		var formation: bool = s.phase == "formation"
		var actor: int = rules.first_chooser() if s.phase == "score" else s.active
		if not formation and actor != 1:
			if not rules.client.step(): return "local action"
			continue
		if calls == 0:
			if not await rival.think(rules,self): return "first result"
			if not rival.bind_match(rules) or rival.pick_draft(rules) != -1: return "obsolete result"
		if formation:
			for level in ["easy","normal"]:
				var other := Rival.new(level)
				if not other.bind_match(rules) or not await other.think(rules,self,1): return "formation "+level
				if other.formation(rules,1).is_empty(): return "empty formation "+level
				other.cancel()
			if not rival.bind_match(rules): return "restore hard"
		if not await rival.think(rules,self,1 if formation else -1): return "thread"
		calls += 1
		match s.phase:
			"formation":
				var local := rules.client.choose(0)
				if local.is_empty() or rules.enter_battle([local[1],rival.formation(rules,1)]).is_empty(): return "lineups"
			"score":
				var keep := rules.strongest(rules.recovering(0)).map(func(u): return u.id)
				if not rules.next_round(keep,1,rival.choose_starter(rules)): return "starter"
			"draft":
				if not rules.pick_draft(1,rival.pick_draft(rules)): return "draft"
			"planning":
				var plan := rival.plan_order(rules)
				if plan.is_empty() or not rules.place_order(1,plan.action,plan.at): return "plan"
			"resolve":
				if not rules.reveal(rival.reveal_at(rules)): return "reveal"
			_:
				if rival.resolve_action(rules).is_empty(): return "resolve"
		if not rival.take(rules).is_empty(): return "double delivery"
	if calls != 153 or rules.state.scores != [8,10] or rules.state.winner != 1: return "totals"
	return ""

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var failure := await exercise()
	rival.cancel()
	if not rules.close(): failure += " cleanup"
	if not failure.is_empty():
		printerr("FAIL threaded rival ",calls," ",failure)
		quit(1)
		return
	print("PASS threaded rival ",calls," choices")
	quit()
