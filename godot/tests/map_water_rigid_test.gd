extends "res://tests/map_water_toss_test.gd"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map/tabletop_defaults.json")).Opening
	settings.merge({"bowl_rigid":1.,"bowl_shake":1.,"bowl_travel":.16,"bowl_tilt":11.,"bowl_response":1.,"bowl_click_flick":.8,"bowl_click_cap":9.},true)
	var old := Motion.preview
	Motion.preview = {"animations":true}
	var pile := Pile.new(settings,1)
	var bowl := Bowl.make(1.2,pile) as Bowl
	var badge := Button.new()
	badge.size = Vector2(120,120)
	root.add_child(bowl)
	root.add_child(badge)
	bowl.bind_drag(badge)
	badge.pressed.connect(bowl.shake)
	bowl.position = Vector3(1.,0.,3.)
	var home := bowl.transform
	bowl.display(5,false)
	press(badge)
	move(badge,Vector2(42.,0.))
	check(bowl.rigid_active() and not bowl.is_processing(),"B owns movement exclusively")
	if failures: quit(failures); return
	var world: WeakRef = weakref(bowl._rigid)
	check(bowl._rigid.world_3d!=bowl.get_world_3d() and bowl._rigid.disks.size()==5,"Private collision world")
	var first := bowl.tokens[0].transform
	var height := 0.
	var tilt := 0.
	var rescues := 0
	for tick in 240:
		if tick==7: move(badge,Vector2(-42.,0.))
		if tick==13:
			badge.button_up.emit()
			var release_speed := bowl._speed
			badge.pressed.emit()
			check(bowl._speed == release_speed,"Release does not flick again")
		await physics_frame
		if bowl.rigid_active(): rescues = bowl._rigid.rescues
		for token in bowl.tokens:
			height = maxf(height,token.position.y)
			tilt = maxf(tilt,token.basis.y.angle_to(Vector3.UP))
			check(token.transform.is_finite() and Vector2(token.position.x,token.position.z).length()<.53,"Bounded rigid pose")
		if tick==9:
			check(bowl.rigid_active() and not first.is_equal_approx(bowl.tokens[0].transform),"Real disk movement")
			check(pile.resting and not bowl.in_flight(),"Economy independent of gesture")
		if tick>14 and not bowl.rigid_active(): break
	await process_frame
	await process_frame
	print("Rigid peak ",height," turn degrees ",rad_to_deg(tilt)," emergency catches ",rescues," saved faces ",pile.landed.size())
	check(not bowl.rigid_active() and world.get_ref()==null and bowl.transform.is_equal_approx(home),"Sleep frees collision world")
	check(pile.target==5 and bowl.tokens.size()==5,"Gesture keeps water")
	var final_pose := bowl.tokens[0].transform
	bowl.display(5,false)
	check(final_pose.is_equal_approx(bowl.tokens[0].transform),"Redraw preserves resting orientation")
	var click_strength: float = settings.bowl_click_flick
	settings.bowl_click_flick = 0.
	badge.pressed.emit()
	check(not bowl.rigid_active(),"Zero click strength")
	settings.bowl_click_flick = click_strength
	settings.bowl_shake = 0.
	badge.pressed.emit()
	check(not bowl.rigid_active(),"Global shake disable")
	settings.bowl_shake = 1.
	badge.pressed.emit()
	check(bowl.rigid_active() and bowl._shake_left==0.,"Click uses physical shell only")
	var lift := 0.
	var sideways := 0.
	var rise := 0.
	var click_catches := 0
	var start: Array[float] = []
	for token in bowl.tokens: start.append(token.position.y)
	for tick in 240:
		await physics_frame
		if bowl.rigid_active(): click_catches = bowl._rigid.rescues
		lift = maxf(lift,bowl.position.y-home.origin.y)
		sideways = maxf(sideways,absf(bowl.position.x-home.origin.x))
		for i in bowl.tokens.size(): rise = maxf(rise,bowl.tokens[i].position.y-start[i])
		if not bowl.rigid_active(): break
	print("Click lift ",lift," lateral ",sideways," relative coin rise ",rise," emergency catches ",click_catches)
	check(lift>.02 and sideways>.02 and rise>.015,"Click flick launches the bowl and moves coins")
	check(not bowl.rigid_active() and bowl.transform.is_equal_approx(home) and pile.target==5 and bowl.tokens.size()==5,"Click returns with all water")
	settings.bowl_click_cap = 0.
	badge.pressed.emit()
	check(not bowl.rigid_active(),"Zero cap disables clicks")
	settings.bowl_click_cap = 9.
	badge.pressed.emit()
	var impulse := bowl._speed
	var sandbox := bowl._rigid.get_instance_id()
	var disk := bowl._rigid.disks[0].get_instance_id()
	badge.pressed.emit()
	check(bowl._speed.length()>impulse.length() and is_equal_approx(bowl._speed.length(),9.),"Same frame clicks add up to cap")
	for wait_ticks in [4,6,9]:
		for i in wait_ticks:
			await physics_frame
			check(bowl._offset.length()<=.16001,"Travel limit during repeated clicks")
		var speed := bowl._speed
		badge.pressed.emit()
		check(bowl._speed.is_equal_approx((speed+impulse).limit_length(9.)),"Click adds to current velocity")
		check(bowl._rigid.get_instance_id()==sandbox and bowl._rigid.disks[0].get_instance_id()==disk,"Same world and disks")
		check(bowl._shake_home==home.origin and bowl._home_basis==home.basis,"No drift in home frame")
	for tick in 240:
		await physics_frame
		if not bowl.rigid_active(): break
	check(not bowl.rigid_active() and bowl.transform.is_equal_approx(home) and pile.target==5 and bowl.tokens.size()==5,"Repeated clicks settle and retain water")
	settings.bowl_rigid = 0.
	badge.pressed.emit()
	badge.pressed.emit()
	check(not bowl.rigid_active() and bowl._shake_left>0. and not pile.resting,"Classic keeps existing shake")
	bowl._process(4.)
	settings.bowl_rigid = 1.
	bowl.display(28,false)
	press(badge)
	move(badge,Vector2(-42.,0.))
	await physics_frame
	await physics_frame
	badge.button_up.emit()
	bowl._rigid.stationary = settings.get("bowl_settle_timeout",3.)
	bowl._spring = false
	bowl.transform = home
	for tick in 40:
		await physics_frame
		if not bowl.rigid_active(): break
	check(not bowl.rigid_active() and pile.landed.size()==28,"Timeout retains solved poses")
	for i in pile.landed.size():
		check(bowl.tokens[i].basis.orthonormalized().is_equal_approx(pile.landed[i].basis.orthonormalized()),"No pose change on timeout")
	for c in pile.coins:
		check(is_equal_approx(c.y,pile._support(c)),"Dense timeout re-seats on a supporting surface")
	bowl.cancel_drag()
	for action in ["payment","disable","opening","resize","redraw"]:
		settings.bowl_rigid = 1.
		press(badge)
		var at_rest := bowl.tokens[0].transform
		move(badge,Vector2(0.,-60.))
		await physics_frame
		await physics_frame
		check(bowl.rigid_active() and absf(bowl.basis.y.z)>.001,"Vertical wrist")
		match action:
			"payment":
				bowl.display(2,false)
				check(pile.target==2 and bowl.tokens.size()==2,"Payment wins")
			"disable":
				settings.bowl_rigid = 0.
				bowl.cancel_drag()
				check(bowl.tokens[0].transform.is_equal_approx(at_rest),"Switching off restores painted contacts")
				await physics_frame
				await physics_frame
			"opening":
				bowl.cancel_drag()
				bowl.start_opening()
				bowl.sample_water(.25)
				bowl.end_opening()
			"resize": bowl.resize_coins(1.25)
			"redraw":
				world = weakref(bowl._rigid)
				bowl.queue_free()
				await process_frame
				await process_frame
				check(world.get_ref()==null,"Redraw frees sandbox")
				break
		check(not bowl.rigid_active() and bowl.transform.is_equal_approx(home),"Cleanup "+action)
	badge.queue_free()
	Motion.preview = old
	if failures==0: print("PASS: isolated bowl rigid physics, sleep, payment, disable, opening, resize and redraw")
	quit(failures)
