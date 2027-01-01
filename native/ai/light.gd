extends SceneTree

const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Search = preload("res://map/ai_search.gd")
const Gear = preload("res://map/equipment.gd")
const CASES = [
	[538733,"easy",false,1,10],
	[3,"normal",false,1,10],
	[10,"normal",true,2,4],
	[1,"hard",true,1,4],
	[17,"easy",true,1,4]
]
var trace: FileAccess
var decisions := 0

func record(bot, action):
	var best = bot.last_report.map(func(row): return row.action).find(action)
	assert(best >= 0)
	trace.store_line("R %d %d" % [best,bot.last_report.size()])
	for row in bot.last_report:
		trace.store_line(" ".join([row.tie,row.samples,row.wins,row.terminal,row.quick_wins,
			row.quick_losses,roundi(row.estimate*1e9)]))
	decisions += 1

func _initialize():
	trace = FileAccess.open(ProjectSettings.globalize_path("res://../.playtest/native-map/light.trace"),FileAccess.WRITE)
	for config in CASES:
		var bot = AI.new(config[1])
		bot.fast = config[2]
		bot.budget_multiplier = config[3]
		bot.use_tree = true # Easy, Normal and fast Hard still use legacy search.
		var g = Rules.new(config[4],config[0],true)
		var s = g.state
		var names = s.cards.keys()
		trace.store_line("G %d" % config[0])
		for i in 3000:
			if s.winner >= 0: break
			if s.phase == "formation":
				var pair := []
				for seat in 2:
					var line = bot.formation(g,seat)
					if bot.difficulty == "hard": record(bot,["formation",line])
					var values := [seat,line.size()]
					for u in line:
						var items = Gear.items(u)
						values.append_array([u.map_id,names.find(u.name),u.arm,u.sh,items.size()])
						for item in items: values.append(names.find(item))
					trace.store_line("F "+" ".join(values))
					pair.append(line)
				g.finish_battle(g.enter_battle(pair,false).battle)
			elif s.phase == "score":
				var chooser = g.first_chooser()
				var starter = bot.choose_starter(g)
				if chooser >= 0: record(bot,["starter",starter])
				assert(g.next_round(Search._recovery_choices(g),chooser,starter))
			else:
				var action = bot.resolve_action(g)
				record(bot,action)
		assert(s.winner >= 0)
		trace.store_line("E %d %d %d %d" % [s.round_number,s.scores[0],s.scores[1],s.winner])
	trace.close()
	print("PASS light ",CASES.size()," games ",decisions," decisions")
	quit()
