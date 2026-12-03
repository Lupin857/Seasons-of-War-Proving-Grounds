extends SceneTree
var failed := 0
var inspected: Array = []
var sold: Array = []
func _initialize(): run.call_deferred()
func check(passed:bool,label:String):
	print("PASS " if passed else "FAIL ",label)
	if not passed: failed+=1
func run():
	var r=load("res://shop_rules.gd").new()
	var t=load("res://table.tscn").instantiate()
	root.add_child(t)
	t.inspect_owned.connect(func(n): inspected.append([n,t.held_owner]))
	t.sell_card.connect(func(n): sold.append(n))
	for raid in [false,true]:
		r.setup(raid,not raid,21)
		r.g.turn=0
		for i in 2:
			for n in ["Smithy","Smithy","Wind Farm","Moisture Harvester","Moisture Harvester","Moisture Harvester"]:
				r._grant(r.g.players[i],n,"","")
		var st=r.snapshot()
		st.view_seat=0
		await t.show_state(st)
		var all=t.picks.filter(func(p): return p.pile=="caravan")
		check(all.size()==10,"two five-slot Caravans, mode "+str(raid))
		for i in 2:
			var slots=all.filter(func(p): return p.seat==i)
			var title=slots.map(func(p): return p.name)
			check(title==["Smithy","Wind Farm","Moisture Harvester","Moisture Harvester","Moisture Harvester"],"support duplicates stack, Harvesters separate, seat "+str(i))
			for hit in slots:
				var pt=t.cam.unproject_position(hit.node.global_position)
				t._press(pt)
				t._release(pt)
				check(inspected.back()==[hit.name,i],"direct inspect "+str(i)+" "+str(hit.name))
				await create_timer(.035).timeout
			var near=slots[0]
			t._press(t.cam.unproject_position(near.node.global_position))
			var dst=t.cam.unproject_position(t._discard_pos())
			t._release(dst)
			check(sold.size()==(2 if raid else 1),"only local seat can sell, mode="+str(raid)+" seat="+str(i))
		var kinds=t.picks.filter(func(p):return p.seat==0 and p.pile!="caravan").map(func(p):return p.pile)
		check(kinds==(["attack","defense","deck"] if raid else ["deck","bought","miracles"]),"inventory layout "+str(kinds))
	t.queue_free()
	await process_frame
	await process_frame
	quit(failed)
