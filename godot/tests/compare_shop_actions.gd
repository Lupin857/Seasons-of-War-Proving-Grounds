extends SceneTree
const Rules = preload("res://shop_rules.gd")
func _initialize():
	var rules = Rules.new()
	var failures = 0
	var cases = JSON.parse_string(FileAccess.get_file_as_string("res://tests/native-fixtures.json"))
	for f in cases:
		rules.setup(f.initial.raid, true, 17)
		var s = f.initial
		for k in ["refill","raid","turn","done","decks","discard","market"]:
			rules.g[k] = s[k].duplicate(true) if typeof(s[k]) in [TYPE_DICTIONARY,TYPE_ARRAY] else s[k]
		for i in 2:
			rules.g.players[i].merge(s.players[i].duplicate(true),true)
		var uid = 0
		var offers = rules.g.market.duplicate()
		for p in rules.g.players:
			offers += p.frozen
			for pool in p.peek.values():
				offers += pool.cards
		for o in offers:
			uid += 1
			o.id = "fixture-%d" % uid
		var res = false
		for a in rules.actions():
			var same = true
			for k in f.query:
				if a.get(k) != f.query[k]:
					same = false
			if same:
				res = rules.act(a.id).ok
				break
		var p = rules.g.players[0]
		if p.writ > 0:
			for n in f.writ:
				for a in rules.actions():
					if a.get("effect") == "writ" and a.name == n:
						rules.act(a.id)
						break
			if p.writ > 0:
				rules.act("finish-writ")
		var actual = {"players":[]}
		for k in ["refill","raid","turn","done","decks","discard","market"]:
			actual[k] = rules.g[k]
		for i in 2:
			var own = {}
			for k in f.expected.players[i]:
				own[k] = rules._income(rules.g.players[i]) if k == "income" else rules.g.players[i][k]
			actual.players.append(own)
		for o in actual.market:
			o.erase("id")
		for pl in actual.players:
			for o in pl.frozen:
				o.erase("id")
			for pool in pl.peek.values():
				for o in pool.cards:
					o.erase("id")
		actual.market.sort_custom(func(x,y): return (x.row * 100 + x.slot) < (y.row*100+y.slot))
		actual.discard.sort()
		var problems = []
		if f.ok != res:
			problems.append("ok")
		for k in f.expected:
			if JSON.parse_string(JSON.stringify(actual[k])) != f.expected[k]:
				if k == "players":
					for i in 2:
						for sub in actual.players[i]:
							if JSON.parse_string(JSON.stringify(actual.players[i][sub])) != f.expected.players[i][sub]:
								problems.append("%s p%s %s vs %s"%[sub,i,actual.players[i][sub],f.expected.players[i][sub]])
				else:
					problems.append("%s %s vs %s"%[k,actual[k],f.expected[k]])
		if not problems.is_empty():
			print(f.label," ",problems)
			failures += 1
	print("REFERENCE DIFFERENCES: ",failures," / ",cases.size())
	quit(int(failures>0))
