extends "res://tests/map_formation_battle_test.gd"

# Step the real transport without depending on frame rate or renderer.
func advance(view, seconds: float) -> void:
	for track in view.motion_tracks:
		if not track.is_valid(): continue
		track.pause()
		track.set_speed_scale(1.)
		if not track.custom_step(seconds): track.kill()
	view._process(0.)

func run() -> void:
	seed(7239)
	Motion.preview = {"animations":false,"battle_sounds":false}
	await stage(Vector2i(1600,900))
	screen.rules.state.players[0].sh = 2
	ring()
	await process_frame
	await process_frame
	var row = screen.confirmation.formation
	for i in [0,1]: check(row.model.attach("sh",i,-1),"Attach shield to fighter %d" % i)
	row._layout_extras()
	var origin: Dictionary = row.gather_sources()
	var tuning = screen.hover_preview.tuning
	tuning.battle.merge({"deck_compress_ms":200.,"gather_ms":550.,"gather_stagger":40.,
		"deck_drop_ms":180.,"extend_ms":220.,"deck_puff":100.,"deck_puff_ms":350.,"pre_charge_ms":420.},true)
	Motion.preview.animations = true
	row.lock_formation()
	var view = screen.confirmation.playback
	view._pause_playback()
	var snap: Array = view.frames.front().snap
	var lead: int = snap[0].deck[0].uid
	var next: int = snap[0].deck[1].uid
	var last: int = snap[0].deck.back().uid
	var front: MeshInstance3D = view.attached["%s/sh" % lead]
	var rear: MeshInstance3D = view.attached["%s/sh" % next]
	var spread := absf(front.position.z)
	check(front.visible and rear.visible and spread > 0.,"All friendly gear starts extended")
	for enemy in snap[1].deck:
		check(view.meshes[enemy.uid].global_basis.y.y < 0,"Rival starts face down")
		for card in view.attached.values():
			if card.get_parent() == view.meshes[enemy.uid]: check(not card.visible,"Rival gear hidden")
	advance(view,.10)
	check(absf(front.position.z) < spread and absf(front.position.z) > 0.,"Gear retracts before flight")
	var half := front.position
	tuning.battle_changed.emit()
	check(front.position.is_equal_approx(half),"Slider change preserves compression")
	advance(view,.20)
	check(not front.visible and not rear.visible,"Both sheets hidden in flight")
	check(view.meshes[lead].global_transform.is_equal_approx(origin[view.keys[lead]]),"Vanguard waits")
	check(not view.meshes[last].global_transform.is_equal_approx(origin[view.keys[last]]),"Bottom moves first")
	advance(view,.54)
	for id in view.poses:
		check(is_equal_approx(view.meshes[id].position.y-view.poses[id].origin.y,.27),"Both ordered piles halfway through drop")
	check(not front.visible,"No early reveal")
	advance(view,.14)
	for id in view.poses:
		check(view.meshes[id].transform.is_equal_approx(view.poses[id]),"All cards landed")
	check(view.slams.size()==3 and view.slams.all(func(fx): return is_instance_valid(fx._dust) and is_instance_valid(fx._grains)),"Both decks and attacking standard kick up dust")
	check(front.visible and absf(front.position.z)<spread and not rear.visible,"Only front shield extends")
	check(view.entrance_active and view.next_button.disabled and view.step==0,"Charge held during reveal")
	advance(view,.50)
	advance(view,.016) # Retire tweens completed during the preceding tick.
	check(not view.entrance_active and view.slams.is_empty() and is_equal_approx(view._reading_hold(),.42),"Impact cleanup and initial hold")
	check(is_equal_approx(absf(front.position.z),spread) and not rear.visible,"Final sheet layout")
	var promoted := false
	for i in range(1,view.frames.size()):
		var deck: Array = view.frames[i].snap[0].deck
		if deck.is_empty() or deck.front().uid != next: continue
		view._seek(i-1,false)
		view._seek(i,true)
		check(not rear.visible,"Promoted sheet begins tucked")
		advance(view,10.)
		check(rear.visible and is_equal_approx(absf(rear.position.z),spread),"Second fighter extends shield")
		view._seek(0,false)
		check(not rear.visible and front.visible,"Rewind restores original front only")
		promoted = true
		break
	check(promoted,"Promotion exercised")
	for key in ["deck_compress_ms","gather_ms","deck_drop_ms","deck_puff_ms","extend_ms","pre_charge_ms"]:
		view.timing[key] = 0.
	view._gather(origin)
	for tick in 3: advance(view,.016)
	check(not view.entrance_active and front.visible and not rear.visible and view.slams.is_empty(),"Zero durations settle without puff")
	view.timing.gather_ms = 550.
	view._gather(origin)
	Motion.preview.animations = false
	view.apply_preview_settings()
	check(not view.entrance_active and view.board.visible and front.visible and not rear.visible,"Skipping an active entrance restores an inspectable pile")
	Motion.preview.clear()
	if not failures: print("PASS: compress, gather, paired impact, reveal, promotion and rewind")
	quit(failures)
