extends SceneTree
const Rules = preload("res://shop_rules.gd")
func _initialize():
	var failures = 0
	var cases = JSON.parse_string(FileAccess.get_file_as_string("res://tests/openings.json"))
	for f in cases:
		var r = Rules.new()
		r.setup(f.raid,f.miracles,33,true,f.battleMir)
		var pool = r.g.decks.duplicate(true)
		for o in r.g.market:
			pool[o.row].append(o.name)
			pool[o.row].append_array(o.miracles)
			pool[o.row].append_array(o.pair)
		for row in 2: pool[row].sort()
		if pool != f.pool:
			print("pool failed ", f.raid, " ",f.miracles," ",f.battleMir)
			failures += 1
		r.g.market=[]
		r.g.decks=f.decks.duplicate(true)
		r._fill_rows(true)
		var deals=[]
		for o in r.g.market: deals.append([o.name,o.slot,o.miracles,o.pair])
		if r.g.decks!=f.after or JSON.parse_string(JSON.stringify(deals))!=f.market:
			print("opening deal mismatch ", r.g.decks, " vs ", f.after, " ", deals, " vs ", f.market)
			failures += 1
	print("CATALOG POOL AND OPENING DIFFERENCES ",failures," / ",cases.size()*2)
	quit(int(failures>0))
