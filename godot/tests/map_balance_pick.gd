extends "res://tests/map_balance_run.gd"
## Replay an alternative first pick on the same seed. Keep outside unrestricted aggregates.
var alternative := ""
var alternative_actions := []
func _initialize() -> void:
	options.goal = 10
	options.budget = 2
	options["other-budget"] = 2
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pick="): alternative = arg.trim_prefix("--pick=").replace("_"," ")
		elif arg.begins_with("--seed="): options.seed = int(arg.trim_prefix("--seed="))
	if alternative.is_empty() or int(options.seed) <= 0:
		quit(2)
		return
	var row := _play(options.seed, ["hard","hard"], false)
	print("OASIS_ALTERNATIVE ", JSON.stringify({"seed":row.seed,"scores":row.scores,"winner":row.winner,"rounds":row.rounds,"draft":row.draft,"error":row.error,"options":alternative_actions}))
	quit(0 if row.error.is_empty() else 1)

func _decision(rules: Rules, bot: AI, row: Dictionary) -> String:
	if not row.actions.is_empty(): return super._decision(rules,bot,row)
	var s := rules.state
	var seat := s.active
	if s.phase != "draft" or not alternative in s.draft: return "Requested pick unavailable"
	var slot := s.draft.find(alternative)
	var expected := bot.pick_draft(rules)
	for entry in bot.last_report:
		alternative_actions.append([s.draft[entry.action[1]],entry.estimate,entry.samples,entry.action[1]==expected])
	if not rules.pick_draft(seat,slot): return "Rejected pick"
	row.actions.append([s.round_number,"draft",seat,["draft",slot]])
	row.draft.append({"seat":seat,"card":alternative})
	return ""
