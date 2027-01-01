extends SceneTree
const Rules=preload("res://map_rules.gd")
const Base=preload("res://map/ai_search.gd")
const Policy=preload("res://map/ai_policy.gd")
class Diagnostic extends "res://map/ai_tree.gd":
	var out:FileAccess
	func _select(options:Array)->Array:
		var key=_key(game.state,options)
		out.store_line("X "+key.hex_encode())
		var a=super._select(options)
		out.store_line("K %d %d %d" % [hash(key),options.size(),options.find(a)])
		return a
	func record()->void:
		var s=game.state
		out.store_line("P "+" ".join([s.round_number,s.scores[0],s.scores[1],s.players[0].water,s.players[1].water,bot._streams[0].state,bot._streams[1].state]))
	func project_next_round()->bool:
		record()
		return super.project_next_round()
	func step()->void:
		var task=tasks.back()
		if task.size()==5: out.store_line("T %d %d" % [task[4],report.find(task[1])])
		super.step()
		if game.state.phase=="score" and game.state.round_number>=root_round+MATCH_LIMIT-1: record()
func _initialize():
	var target=int(OS.get_cmdline_user_args()[0])
	var folder=ProjectSettings.globalize_path("res://../.playtest/native-map/")
	var input=FileAccess.open(folder+"match.trace",FileAccess.READ)
	var g=Rules.new(10,538733,true)
	var s=g.state
	var lines=[]
	for j in target+1:
		if s.phase=="score" and g.first_chooser()<0: assert(g.next_round(Base._recovery_choices(g)))
		var args=input.get_line().split(" ")
		var seat=int(args[1])
		var opts=Base.Formation.choices(g,seat,Policy.new()) if s.phase=="formation" else Base.choices(g,seat==0)
		assert(s.phase==args[3] and opts.size()==int(args[5]))
		if j==target:
			assert(seat==0)
			var bot=Diagnostic.new()
			bot.out=FileAccess.open(folder+"gd.steps",FileAccess.WRITE)
			bot.start(g,false,"hard",1,false,seat if s.phase=="formation" else -1)
			while not bot.tasks.is_empty(): bot.step()
			bot.out.close()
			print("PASS trace ",j)
			break
		for i in opts.size():input.get_line()
		var a=opts[int(args[4])]
		if s.phase=="formation":
			lines.append(a[1])
			if seat==1:
				g.finish_battle(g.enter_battle(lines,false).battle)
				lines=[]
		else: assert(Base.apply(g,a))
	quit()
