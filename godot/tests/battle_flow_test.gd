extends SceneTree

const Flow = preload("res://battle_flow.gd")
const Playback = preload("res://battle_screen.gd")
var failures := 0
var proceeded := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		push_error(note)

func game(raid: bool) -> Dictionary:
	var player := {"owned":{},"caravan":{},"roster":{"Offense":{},"Defense":{}},"water":2}
	return {"players":[player.duplicate(true),player.duplicate(true)],"raid":raid,"phase":"mobilize","first_attacker":0,
		"first":0,"bout":0,"round":1,"formations":[[],[]],"scores":[0,0]}

func run() -> void:
	var result := {"winner":0,"left":[3,0],"reason":"Player 1 has units remaining.","frames":[]}
	var state := game(false)
	state.players[0].caravan.Cathedral = 1
	state.scores = [2,0]
	result.winner = -1
	Flow.finish(state,result,{})
	check(state.phase == "battle","Cathedral cannot win a game on a draw")
	state.phase = "mobilize"
	result.winner = 0
	Flow.finish(state,result,{})
	check(state.phase == "over" and state.winner == 0,"Cathedral owner wins after winning battle")
	Flow.finish(state,result,{})
	check(state.scores == [3,0],"reopening the report cannot score twice")
	for target in [4,5]:
		state = game(false)
		state.target = target
		state.scores = [target-2,0]
		Flow.finish(state,result,{})
		check(state.phase == "battle","a first-to-%d match continues below its target" % target)
		state.phase = "mobilize"
		Flow.finish(state,result,{})
		check(state.phase == "over" and state.winner == 0,"a first-to-%d match ends when the leader reaches its target" % target)
	state = game(false)
	state.round = 20
	result.winner = -1
	Flow.finish(state,result,{})
	check(state.phase == "over" and state.winner == -1,"round limit supports a tied match")
	state = game(true)
	result.winner = 0
	state.scores = [6,7]
	Flow.finish(state,result.duplicate(true),{})
	check(state.raid_points == [3,0] and state.scores == [6,7] and Flow.next_action(state)=="counterattack","Raid points stay pending")
	state.bout = 1
	state.phase = "mobilize"
	result.winner = 1
	result.left = [0,2]
	Flow.finish(state,result,{})
	check(state.scores == [9,9] and state.phase == "battle","Raid matches continue when tied above eight")
	check(Flow.shop_order_winner(state)==-1,"tied Raid shops alternate first purchase")
	state.scores = [7,6]
	check(Flow.shop_order_winner(state)==0,"Raid trails shop first")
	state = game(false)
	var unit := {"name":"Arsonist","uid":1,"lvl":1,"pow":2,"dmg":0,"gear":"","sh":0,"arm":0,"tr":0}
	var rival:=unit.duplicate()
	rival.uid=2
	rival.name="Man-at-arms"
	var lane := {"charge":null,"deck":[unit],"grave":[]}
	var charged := {"charge":unit,"deck":[],"grave":[]}
	result.frames = [{"label":"Mobilize","lines":["Decks ready."],"snap":[lane,lane]},
		{"label":"Charge","lines":["Arsonist deals damage."],"snap":[charged,{"charge":rival,"deck":[],"grave":[]}],
		"notes":[{"seat":0,"source":"Arsonist","kind":"unit","uid":1,"level":2,"targets":[2]},
		{"seat":1,"source":"Shield","kind":"shield","uid":2,"level":1,"targets":[2]}]}]
	Flow.finish(state,result,{})
	var screen = Playback.new()
	root.add_child(screen)
	screen.present(state,["Player 1","Player 2"],{"Arsonist":{"art":"art/Arsonist.webp","text":"Reveal: deal 1/2/4 damage."}})
	screen.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	screen.size=Vector2(350,480)
	screen.show_ability_notes=true
	await process_frame
	check(screen._brief_line("Player 1’s Ambusher gives Player 1’s Ambusher 3 Might.")=="Ambusher gains 3 Might.","compact self-target summary")
	check(screen.step==0 and screen.next_button.disabled==false,"start of replay")
	screen._seek(1)
	check(screen.next_button.disabled and screen.notice.text.contains("Score"),"final snapshot explains the score")
	var notes=screen.note_layer
	check(notes.columns.size()==2 and notes.wires.size()==2,"two simultaneous triggers get separately linked phone notes")
	var text=notes.rules_for(result.frames[1].notes[0],"Arsonist")
	check(text=="Reveal: deal 2 damage.","note resolves the unit level")
	var token=notes.find_children("*","Button",true,false).filter(func(b):return b.text.begins_with("Reveal"))[0]
	token.focus_entered.emit()
	check(notes.active_keyword=="Reveal" and is_instance_valid(notes.tip),"keyboard focus explains a battle keyword")
	token.pressed.emit()
	check(notes.tip.visible,"tap exposes the keyword definition")
	var title=notes.find_children("*","Button",true,false).filter(func(b):return b.text=="Arsonist")[0]
	title.pressed.emit()
	check(notes.folded["0/unit/Arsonist/1"],"a source note independently collapses")
	screen._inspect(unit,0)
	check(is_instance_valid(screen.popup) and screen.popup.visible,"unit card opens")
	screen._close_inspect()
	result.frames[0].notes=result.frames[1].notes
	screen._skip_or_replay()
	check(screen.step==0 and screen.popup==null,"replay and inspector close")
	screen.play_entrance()
	screen._seek(1)
	check(screen.step==0 and screen.next_button.disabled,"Battle transport waits for the decks to land")
	await create_timer(1.1).timeout
	check(not screen.next_button.disabled,"Battle transport enables after deck landing")
	screen._toggle_auto()
	check(screen.timer.wait_time>=2.5 and not notes.columns.is_empty(),"autoplay holds ability notes where the player can read them")
	var current_term=notes.find_children("*","Button",true,false).filter(func(b):return b.text.begins_with("Reveal"))[0]
	current_term.pressed.emit()
	check(not screen.auto_play and screen.timer.is_stopped() and is_instance_valid(notes.tip),"opening a definition pauses playback and keeps the note visible")
	screen._toggle_auto()
	screen._cycle_speed()
	screen._auto_step()
	check(screen.step==1 and not screen.auto_play and screen.timer.is_stopped(),"autoplay stops at last frame")
	screen.proceed.connect(func(): proceeded = true)
	screen.continue_button.pressed.emit()
	check(proceeded,"battle end navigation")
	screen.queue_free()
	await process_frame
	print("Battle flow and playback checks: ",failures," failure(s)")
	quit(failures)
