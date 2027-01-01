extends "../map/encounters.gd"

# Seeded cheap continuations use one stream per actor. Trace both streams
# alongside authoritative state so a skipped random draw cannot go unnoticed.
func _initialize() -> void:
	output = FileAccess.open(ProjectSettings.globalize_path("res://")+"../.playtest/native-map/policy.trace", FileAccess.WRITE)
	var steps := 0
	for key in range(1,21):
		var g = Rules.new(10,key,true)
		var s = g.state
		var bot = Policy.new()
		var seeded := key <= 16
		var rollout := 7919 * key + 1009
		if seeded: bot.begin_rollout(rollout)
		if titles.is_empty(): titles = s.cards.keys()
		output.store_line("G %d %d" % [key,rollout if seeded else -1])
		for step in 3000:
			if s.winner >= 0: break
			match s.phase:
				"draft":
					var pick = bot.draft_pick(g) if seeded else 0
					assert(g.pick_draft(s.active,pick))
				"formation":
					var decks := []
					for seat in 2:
						var team = bot.formation(g,seat)
						if seeded and key % 2 == 0:
							team = Search.Formation.projected(g,seat,bot,team)
						decks.append(team)
					result = g.enter_battle(decks,false).battle
					clashes += 1
				"battle": g.finish_battle(result)
				"score":
					var keep = Search._recovery_choices(g)
					assert(g.next_round(keep,g.first_chooser(),bot.projected_starter(g)))
				_: bot.resolve(g)
			var state := snapshot(s)
			var stream0 = bot._streams[0].state if seeded else 0
			var stream1 = bot._streams[1].state if seeded else 0
			output.store_line("S "+" ".join([stream0,stream1,s.rng.state,state.size()]+state))
			steps += 1
		assert(s.winner >= 0)
		output.store_line("E")
	output.close()
	print("PASS policy 20 games ",steps," steps ",clashes," battles")
	quit()
