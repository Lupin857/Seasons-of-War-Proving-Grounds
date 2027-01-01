extends "oracle.gd"
# Use live legality to generate a varied, deterministic transcript. Only
# commands, never expected outcomes, cross into the native transition.
func visit(g,cmds,k):
	var s = g.state
	var p = s.players[s.active]
	var m = s.market
	var is_draft = s.order.action=="Draft"
	if not is_draft and not m.workshop:
		emit_step(g,cmds,[7,0,-1,0],false)
		if k%4==0:
			for u in p.units.duplicate():
				var cost = g.sale_cost(u.id)
				if cost>0:
					emit_step(g,cmds,[10,u.id,0,0],false)
					emit_step(g,cmds,[10,u.id,cost,0])
					break
		if p.support.size()>1: emit_step(g,cmds,[12,0,1,0])
		if k%3==0 and not p.support.is_empty():
			emit_step(g,cmds,[11,0,titles.find(p.support[0]),0])
		for j in 2:
			for d in 3:
				var tier = 1+(k+j+d)%3
				if m.can_draw(tier):
					emit_step(g,cmds,[6,tier,0,0])
					break
	for i in 30:
		if s.phase!="shop": return
		if not s.deployment.is_empty():
			emit_step(g,cmds,[9,4,0,0],false)
			emit_step(g,cmds,[9,-1 if k%2 else s.deployment.options[0],0,0])
			continue
		var options = g.shop_offers()
		var chosen = -1
		for j in options.size():
			var idx = (k+i+j)%options.size()
			if g.can_start_purchase(s.active,idx):
				chosen=idx
				break
		if not m.fence_offers.is_empty() and (chosen<0 or k%5==0):
			emit_step(g,cmds,[8,0,0,0])
			continue
		if chosen<0:
			assert(not is_draft)
			emit_step(g,cmds,[4,0,0,0])
			return
		var repl = -1
		var kind = s.cards[options[chosen]].kind
		var local = g.at(s.active,s.order.at)
		if kind=="unit" and local.size()>=5: repl=local[0].id
		if kind=="support" and p.support.size()>=5: repl=0
		if repl>=0: emit_step(g,cmds,[7,chosen,-1,0],false)
		emit_step(g,cmds,[7,chosen,repl,0])
	assert(false)

func _initialize():
	output=FileAccess.open(ProjectSettings.globalize_path("res://")+"../.playtest/native-map/shops.txt",FileAccess.WRITE)
	for key in range(1,33):
		var g=Rules.new(10,key,true)
		var s=g.state
		var cmds=[]
		if titles.is_empty():
			titles=s.cards.keys()
			output.store_line("T "+"|".join(titles))
		deal(g,key)
		for j in 4:
			emit_step(g,cmds,[0,s.active,key%s.draft.size(),0])
			if s.phase=="shop": visit(g,cmds,key+j)
		for r in 5:
			assert(s.phase=="planning")
			for j in 8:
				var loc=3+s.active
				if j<2 and g.can_place_order(s.active,"Shop",key%3): loc=key%3
				emit_step(g,cmds,[1,s.active,0 if j<4 else 2,loc])
			for step in 60:
				var k = key+step+3*r
				match s.phase:
					"score": break
					"resolve": emit_step(g,cmds,[2,g.exposed(s.active)[0],0,0])
					"shop": visit(g,cmds,k)
					"produce_move":
						var roster = g.at(s.active,3+s.active)
						var dest = 2*s.active
						if not roster.is_empty() and g.control(dest)!=1-s.active and g.can_produce_shift(roster[0].id,dest):
							emit_step(g,cmds,[13,roster[0].id,dest,0])
						else: emit_step(g,cmds,[4,0,0,0])
					_: assert(false)
			assert(s.phase=="score")
			if s.winner>=0: break
			var chooser=g.first_chooser()
			emit_step(g,cmds,[5,chooser,-1 if chooser<0 else key%2,0])
		output.store_line("E")
	output.close()
	print("PASS 32 Shop scenarios")
	quit()
