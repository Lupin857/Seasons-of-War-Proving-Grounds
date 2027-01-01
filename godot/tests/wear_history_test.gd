extends SceneTree

const History = preload("res://map/wear_history.gd")
const Rules = preload("res://map_rules.gd")
const Combat = preload("res://map/battle_effects.gd")
var failed := false

func check(condition: bool, description: String) -> void:
	if not condition:
		push_error(description)
		failed = true

func _initialize() -> void:
	var game := Rules.new(10,42,false)
	var formation := [[{"name":"Drifter","map_id":70,"gear":"Buckler"}],[{"name":"Drifter","map_id":90,"arm":16}]]
	var state := {"map_mode":true,"first":0,"round":1,"raid":false,"raid_attacker":0,
		"players":[{"caravan":{}},{"caravan":{}}],"labels":Rules.SEATS,"scores":[0,0],
		"phase":"battle","battlefield":game.state.board.location_name(1)}
	var frames: Array = Combat.new().resolve(state,formation,game.state.combat).frames
	var cfg := {"wear_field_min":100,"wear_field_max":100,"wear_bend":100,"wear_edge":100,
		"wear_top":100,"wear_left":0,"wear_right":0,"wear_bottom":0,"wear_participate":0,"wear_hit":0}
	var h := History.new()
	var original := frames.duplicate(true)
	var seed_before: int = game.state.rng.state
	h.record("abc",frames,1,cfg)
	var clashes := 0
	for i in frames.size():
		if frames[i].kind == "Fight":
			clashes += 1
			if clashes == 1:
				check(h.profile(70,i).chips.is_empty(),"Shield prevented edge damage")
				check(h.gear_profile(70,"sh",0,i).get("abrasion",0.) > 0.,"Shield scuff")
	check(frames == original and game.state.rng.state == seed_before,"No gameplay mutation")
	check(h.profile(70,0).is_empty(),"No future wear before fight")
	check(clashes >= 2 and h.profile(-101).scratches.size()==clashes,"Once per clash")
	check(h.profile(70).battles==1 and h.gear_profile(70,"Buckler").battles==1,"Once per participating card")
	check(h.profile(70).corners != Vector4.ZERO and h.profile(90).corners==Vector4.ZERO,"Overkill bend on recipient only")
	check(h.profile(70).chips.size()>0,"Overkill chips")
	for c in h.profile(70).chips: check(c.y==0.,"Local top edge")
	var before := h.profile(70).duplicate(true)
	h.record("abc",frames,1,cfg)
	check(h.profile(70)==before,"Replay safe")
	var second := History.new()
	second.record("abc",frames,1,cfg)
	check(second.profile(70)==before,"Same seed")
	h.record("def",frames,1,cfg)
	check(h.profile(70).battles==2 and h.profile(70,0)==before,"Continuous match history")
	check(h.profile(1).is_empty() and h.profile(-100).is_empty(),"No wear on unrelated cards")
	var sheet := {"title":"Buckler"}
	h.bind_gear(sheet,70,0)
	h.bind_gear(sheet,0,0)
	h.bind_gear(sheet,90,0)
	h.commit_gear([sheet])
	check(h.gear_profile(70,"Buckler").is_empty() and h.gear_profile(90,"Buckler").battles==2,"Gear follows player transfers")
	var temp := {"map_id":-1,"uid":13,"pow":1}
	var reserve := {"map_id":-1,"uid":14,"pow":1}
	var side := {"charge":temp,"deck":[reserve],"grave":[]}
	h.record("spawn",[{"kind":"Fight","events":[],"snap":[side]}],1,cfg)
	h.adopt_summons(side,[{"id":93},{"id":94}])
	check(h.profile(93).get("battles",0)==1 and h.profile(94).is_empty(),"Distinct summoned copies keep the correct wear after allocation")
	h.record("later",[],1,cfg)
	check(h.profile(History.card_id(temp)).is_empty() and h.profile(93).get("battles",0)==1,"Temporary slots expire after handoff")
	if not failed: print("PASS: Wear history, real shield, overkill, simultaneous strikes, replay and persistence")
	quit(1 if failed else 0)
