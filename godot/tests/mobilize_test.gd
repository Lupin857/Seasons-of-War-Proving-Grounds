extends SceneTree

const Rules = preload("res://shop_rules.gd")
const Draft = preload("res://mobilize_draft.gd")
const Screen = preload("res://mobilize_screen.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, note: String) -> void:
	print("PASS " if ok else "FAIL ",note)
	if not ok: failures+=1

func run() -> void:
	root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
	root.size=Vector2i(360,640)
	var rules=Rules.new()
	rules.setup(false,true,73,true,true)
	var player: Dictionary=rules.g.players[0]
	player.owned={"Drifter":2,"Ration Line":1,"Smithy":1,"Sellsword":2,"Foolish Wanderer":1,"Battle Axe":1,"Zweihander":1}
	player.miracles=["Sacred Lesson","Ambush","Ambush"]
	var draft=Draft.new()
	draft.configure(rules.cards,player,"",{"deck":[]})
	check(draft.add("Sellsword",0) and not draft.add("Sellsword",0),"multiple owned copies share one deck entry")
	check(draft.deck[0].copies==2 and draft.level(draft.deck[0])==2,"owned copies set the unit level")
	check(draft.attach("Zweihander",0) and not draft.attach("arm",0),"Zweihander blocks Might")
	check(draft.detach("Zweihander",0) and draft.attach("arm",0),"taking off gear releases the attachment restriction")
	check(draft.add("Drifter",1) and draft.add("Drifter",2) and not draft.add("Drifter",3),"Drifters retain separate ordered entries")
	check(draft.attach("arm",1,0) and draft.deck[0].arm==0 and draft.deck[1].arm==1,"transferring Might preserves the token budget")
	check(draft.toggle_miracle(0) and draft.attach("tr",0) and not draft.toggle_miracle(0),"a readied miracle grants Training while its token is placed")
	check(draft.add("Ambush",1) and draft.add("Ambush",2) and not draft.add("Ambush",2),"battle miracles use individual owned copies")
	check(draft.spent_miracles()==[2,1,0],"only placed battle miracles and used grants leave the hand")
	check(draft.add("Foolish Wanderer",draft.deck.size()),"another owned unit can join the deck")
	var fresh=Draft.new()
	player.history=["Foolish Wanderer","Drifter","Sellsword","Sellsword","Drifter"]
	fresh.configure(rules.cards,player,"",{})
	check(fresh.deck.map(func(u):return u.name)==["Foolish Wanderer","Drifter","Sellsword","Drifter"],"first human formation follows purchase order and stacks duplicate units")
	player.formations={"":[{"name":"Sellsword","gear":"Battle Axe","arm":1,"tr":0,"sh":0}]}
	player.mobilized_units={"":fresh.purchase_order()}
	player.owned["Dew Collector"]=1
	player.history.append("Dew Collector")
	var next=Draft.new()
	next.configure(rules.cards,player,"",{})
	check(next.deck[0].name=="Sellsword" and next.deck[0].gear=="Battle Axe" and next.deck[0].arm==1 and next.count_name("Foolish Wanderer")==0 and next.count_name("Dew Collector")==1,"previous order, bench choices and legal attachments survive; newly purchased units join")
	var screen=Screen.new()
	root.add_child(screen)
	screen.present(draft,"Round 1 · Mobilize","Your deck","Lock in and battle",true)
	await create_timer(.55).timeout
	check(is_equal_approx(screen.widths[0],screen.widths[1]) and screen.stacks[0].get_child_count()>draft.deck.size(),"face-up deck and attachment strips fit their column")
	var stock = preload("res://card_stock.gd")
	for card in screen.cards_on_mat():
		var name: String=Draft.TOKENS.get(card.get_meta("item").name,card.get_meta("item").name)
		var source: TextureRect=card.get_node("Art")
		check(source.texture==stock.source_art(name) and not source.texture is ViewportTexture,
			"Mobilize draws the full source print for "+name)
		var carried: Button=screen.copy_face(card,true)
		check(carried.size.is_equal_approx(source.size) and not carried.clip_contents,"a lifted card carries the entire print")
		carried.free()
	check(screen.find_children("*","Label",true,false).any(func(l):return l.text=="Sellsword fights first"),"the first deployed unit is named on the draft")
	var before=draft.deck.duplicate(true)
	var src: Dictionary={"type":"unit","index":0,"name":before[0].name,"side":0}
	screen.drop({"side":1,"index":-1},Vector2.ZERO,src,Vector2.ZERO)
	check(draft.count_name("Sellsword")==0 and draft.available("tr")>0,"benching a unit returns its resources")
	check(not screen.find_children("*","Label",true,false).any(func(l):return l.text=="Sellsword fights first"),"the first unit callout updates when the lineup changes")
	for i in 3: await process_frame
	screen.drop({"side":0,"index":0},Vector2.ZERO,{"name":"Sellsword","type":"unit","index":-1,"side":1},Vector2.ZERO)
	check(draft.deck[0].name=="Sellsword","dropping from bench adds a unit at the front")
	screen.inspect({"side":0,"index":0,"type":"unit","name":"Sellsword"})
	check(is_instance_valid(screen.overlay),"a unit opens its artwork and keyboard actions")
	screen.dismiss()
	var saved=draft.saved_state()
	var restored=Draft.new()
	restored.configure(rules.cards,player,"",saved)
	check(restored.saved_state()==saved,"restoring preserves deck order and readied miracles")
	await create_timer(.30).timeout
	var front: Button
	for c in screen.cards_on_mat():
		var item: Dictionary=c.get_meta("item")
		if item.side==0 and item.index==0 and item.type=="unit": front=c
	var point:=front.global_position+front.size*.5
	touch(point,true)
	touch(point,false)
	check(is_instance_valid(screen.overlay),"a real tap reads the front card")
	screen.dismiss()
	var previous_count: int=draft.deck.size()
	touch(point,true)
	await create_timer(.25).timeout
	var dest: Vector2=screen.panels[1].get_global_rect().get_center()
	var drag:=InputEventScreenDrag.new()
	drag.index=0
	drag.position=dest
	drag.relative=dest-point
	root.push_input(drag,true)
	touch(dest,false)
	await create_timer(.25).timeout
	check(draft.deck.size()==previous_count-1,"holding a card then dragging it to the phone bench removes it from the lineup")
	screen.queue_free()
	await process_frame
	quit(failures)

func touch(point: Vector2, pressed: bool) -> void:
	var event:=InputEventScreenTouch.new()
	event.index=0
	event.position=point
	event.pressed=pressed
	root.push_input(event,true)
