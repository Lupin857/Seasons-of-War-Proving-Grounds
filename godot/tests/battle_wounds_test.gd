extends SceneTree

const Battle=preload("res://battle_screen.gd")
const Wounds=preload("res://battle_wounds.gd")
const Motion=preload("res://game_motion.gd")
var failures:=0

func _initialize():
	run.call_deferred()

func check(value:bool,message:String):
	if not value:
		push_error(message)
		failures+=1

func unit(uid:int,title:String,damage:int,shields:int,might:int) -> Dictionary:
	return {"uid":uid,"name":title,"dmg":damage,"pow":7,"lvl":1,"arm":might,"tr":0,"sh":shields,"gear":""}

func side(deck:Array,charge:Variant,grave:Array=[]) -> Dictionary:
	return {"deck":deck,"charge":charge,"grave":grave}

func frame(title:String,sides:Array,events:Array=[]) -> Dictionary:
	return {"label":title,"lines":[],"snap":sides,"events":events}

func run():
	var a:=unit(1,"Ambusher",1,0,2)
	var b:=unit(2,"Brawler",0,1,0)
	var hurt_a:=unit(1,"Ambusher",3,0,2)
	var hurt_b:=unit(2,"Brawler",1,0,0)
	var charged:=unit(1,"Ambusher",3,0,0)
	var healed:=unit(2,"Brawler",0,0,0)
	var dead:=unit(1,"Ambusher",0,0,0)
	var frames:=[
		frame("Battle start",[side([a],null),side([],b)]),
		frame("Step 1 · Fight",[side([hurt_a],null),side([],hurt_b)],[
			{"kind":"hit","from_uid":2,"to_uid":1,"value":2,"text":""},
			{"kind":"shield","from_uid":1,"to_uid":2,"value":1,"text":""}]),
		frame("Step 2 · Charge",[side([],charged),side([],healed)]),
		frame("Casualties",[side([],null,[dead]),side([],healed)])]
	var state:={"round":1,"first":0,"raid":false,"phase":"battle","scores":[0,1],"players":[{"caravan":{}},{"caravan":{}}],
		"battle":{"winner":1,"reason":"One army remains.","frames":frames}}
	var screen:=Battle.new()
	root.add_child(screen)
	screen.present(state,["You","Rival"],{"Ambusher":{"art":"art/Ambusher.webp"},"Brawler":{"art":"art/Brawler.webp"}})
	screen.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	screen.size=Vector2(350,480)
	await process_frame
	var initial:Wounds=screen.slot_faces[0][0].get_node("Wounds")
	check(initial.count==1 and not initial.animated,"resting wounds belong to the revealed unit")
	check(initial.cubes[0].mesh is MeshInstance3D and initial.surface.transparent_bg,"real 3D wood blocks render on a transparent viewport")

	screen._seek(1)
	var left:Wounds=screen.slot_faces[0][0].get_node("Wounds")
	var right:Wounds=screen.slot_faces[1][1].get_node("Wounds")
	check(left.count==3 and right.count==1 and left.animated and right.animated,"simultaneous damage drops on the correct cards")
	check(left.cubes[1].height!=left.cubes[2].height,"cubes in one hit have distinct fall heights")
	check(left.cubes[0].kind==0 and left.cubes[2].kind==1,"a new hit leaves existing damage in place")
	left.draw_at(.27)
	var flight_position:Vector3=left.cubes[2].mesh.position
	left.draw_at(2)
	check(left.cubes[2].mesh.position.z<flight_position.z and not left.animated,"blocks land on the card")
	for i in left.cubes.size():
		var point:Vector2=left._floor_point(i)+left.position
		check(Rect2(Vector2.ONE*left.side*.48,left.face_size-Vector2.ONE*left.side*.96).has_point(point),"landed cube stays inside printed bounds")
	var glowing=screen.slot_faces[1][1].get_children().filter(func(c):return c.get_meta("token","")=="Shield")
	check(glowing.size()==1,"an absorbed shield stays tucked in for the blocked-hit step")

	# Playback waits for finite effects before beginning its reading pause.
	screen.auto_play=true
	screen._schedule_next()
	check(screen.timer.is_stopped(),"Auto starts its reading pause after motion and wounds settle")
	screen._pause_playback()

	screen._seek(2)
	var flying:Array=screen.ghosts.find_children("Wounds","",true,false)
	check(flying.size()==1 and flying[0].count==3,"wounds ride the charging card during its flight")
	var removal:Wounds=screen.slot_faces[1][1].get_node("Wounds")
	check(removal.count==0 and removal.cubes[0].kind==-1,"healing lifts the existing cube")
	var broken:Array=screen.ghosts.get_children()
	check(broken.filter(func(n):return n.get_meta("broken_token","")=="Shield").size()==2,"one spent Shield cracks into two textured pieces")
	check(broken.filter(func(n):return n.get_meta("broken_token","")=="Might").size()==4,"both lost Might tokens break")
	screen._seek(3)
	flying=screen.ghosts.find_children("Wounds","",true,false)
	check(flying.size()==1 and flying[0].count==0 and flying[0].cubes.size()==3,"all wounds lift from the defeated card")
	check(not screen.slot_faces[0][2].has_node("Wounds"),"the settled graveyard card is clear")
	screen._seek(1)
	check(screen.ghosts.get_child_count()==0 and not screen.slot_faces[0][0].get_node("Wounds").animated,"Back clears flung tokens and restores exact wounds")
	var settled_ink := screen.get_node_or_null("BattleInk")
	check(settled_ink!=null and settled_ink.get_child_count()>0,"Back restores the recorded step's settled ink")
	screen._seek(3,false)
	check(screen.ghosts.get_child_count()==0 and screen.board.find_children("Wounds","",true,false).is_empty(),"Skip cancels pending flights")
	var reduced:=Motion.reduced
	Motion.reduced=true
	screen._seek(0)
	screen._seek(1)
	check(not screen.slot_faces[0][0].get_node("Wounds").animated and screen.ghosts.get_child_count()==0,"reduced motion renders settled cubes immediately")
	Motion.reduced=reduced
	# This casualty frame puts one card in a visible lower layer and delays a replacement.
	var replacement := unit(4,"Drifter",0,0,0)
	var both_defeated := frame("Casualties",[
		side([],replacement,[dead,b]),side([],null)])
	both_defeated.moves = [
		{"uid":1,"seat":0,"kind":"defeat","from":"charge","to":"grave","index":0},
		{"uid":2,"seat":0,"kind":"defeat","from":"deck","to":"grave","index":0},
		{"uid":4,"seat":0,"kind":"arrive","from":"new","to":"charge","index":0}]
	screen.frames = [
		frame("Battle start",[side([b],charged),side([],null)]),
		both_defeated,
		frame("Result",[side([],replacement,[dead,b]),side([],null)])]
	screen._seek(0,false)
	screen._seek(1)
	var buried = screen.slot_faces[0][2].get_children().filter(func(c):return c.get_meta("grave_uid",-1)==1)
	check(buried.size()==1 and not buried[0].visible,"a lower casualty owns its own hidden landing layer")
	var arriving = screen.ghosts.get_children().filter(func(c):return c.get_meta("move_kind","")=="arrive")
	check(arriving.size()==1 and not arriving[0].visible,"a replacement starts behind both casualty landings")
	screen.auto_play=true
	screen._schedule_next()
	check(screen.timer.is_stopped(),"Auto waits while casualties or arrivals are still on the move")
	await create_timer(1.52).timeout
	check(screen.timer.time_left>0,"Auto begins its reading pause when arrivals settle")
	check(not buried.is_empty() and buried[0].visible,"the lower casualty appears at its own landing")
	screen._pause_playback()
	screen.queue_free()
	await process_frame
	print("Battle wound, token and seek checks: ",failures," failure(s)")
	quit(failures)
