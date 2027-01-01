extends SceneTree

const Bowl = preload("res://map/water_bowl.gd")
const Pile = preload("res://map/water_pile.gd")
const Motion = preload("res://game_motion.gd")
var failures := 0
var peak_turn := 0.
var peak_lift := 0.
var inverted := false

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: ",label)
		failures += 1

func press(badge: Button) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = badge.size*.5
	event.pressed = true
	badge.gui_input.emit(event)

func move(badge: Button, offset: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = badge.size*.5 + offset
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	badge.gui_input.emit(event)

func wrist(bowl: Bowl, badge: Button) -> void:
	var home := bowl.transform
	var cfg := bowl.pile.cfg
	var vertices: PackedVector3Array = bowl.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var rim := bowl.mesh.get_aabb().end.y
	var peak := 0.
	var angle := 0.
	for mode in ["normal","off","still"]:
		cfg.bowl_tilt = 0. if mode=="off" else 15.
		cfg.bowl_flick = 0. if mode=="off" else 1.
		cfg.coin_spin = 0. if mode=="still" else 1.
		bowl.display(0,false)
		bowl.display(1,false)
		press(badge)
		move(badge,Vector2(40.,0.))
		bowl._process(.6)
		check(is_equal_approx(rad_to_deg(bowl.basis.y.angle_to(Vector3.UP)),cfg.bowl_tilt*cfg.bowl_lean),"Held wrist angle")
		move(badge,Vector2(-40.,0.))
		for tick in 340:
			if tick==7: badge.button_up.emit()
			bowl._process(Pile.STEP)
			var c := bowl.pile.coins[0]
			if tick<36:
				var patch := bowl.transform*bowl._shade.transform
				check(patch.basis.is_equal_approx(home.basis) and is_equal_approx(patch.origin.y,home.origin.y+.003*home.basis.y.y),"Grounded contact patch")
				var low := INF
				for v in vertices: low = minf(low,(bowl.transform*v).y)
				check(absf(low-home.origin.y)<.0001,"Foot touches rug")
			if mode=="normal":
				peak = maxf(peak,c.y)
				angle = maxf(angle,absf(c.tilt))
			elif mode=="off":
				check(c.y<rim and bowl.basis.is_equal_approx(home.basis),"No lateral toss or tilt when disabled")
			else: check(c.tilt==0. and c.spin==0.,"Zero tumble")
			if tick>7 and not bowl.is_processing(): break
		check(bowl.transform.is_equal_approx(home) and bowl.pile.resting and not bowl.is_processing(),"Wrist returns and sleeps")
	check(peak>rim and angle>PI*.5,"Wrist sends a turning coin above the rim")
	print("Wrist height ",peak," rim ",rim," turn ",angle)
	cfg.coin_spin = 1.
	cfg.bowl_tilt = 11.
	for hz in [60,120]:
		for duration in [.1,.4]:
			bowl.display(0,false)
			bowl.display(1,false)
			press(badge)
			move(badge,Vector2(40.,0.))
			bowl._process(3.)
			var disk := bowl.pile.coins[0]
			disk.pos = Vector2.ZERO
			disk.y = Pile.FLOOR
			bowl.pile.jostle(Vector3(0.,-.01,0.))
			bowl._process(.3)
			check(disk.pos.x>.005,"Held bowl slides coin to low side")
			var samples := roundi(hz*duration)
			var high := 0.
			for i in samples:
				move(badge,Vector2(lerpf(40.,-40.,float(i+1)/samples),0.))
				bowl._process(1./hz)
				high = maxf(high,disk.y)
			badge.button_up.emit()
			for i in 60:
				bowl._process(Pile.STEP)
				high = maxf(high,disk.y)
			check((high>rim)==(duration<.2),"Sampled sweep %d Hz %.2fs peak %.3f"%[hz,duration,high])
			bowl._process(3.)
	cfg.bowl_shake = 0.
	press(badge)
	move(badge,Vector2(100.,0.))
	check(not bowl._spring and bowl.pile.resting,"Zero shake")
	cfg.bowl_shake = 1.
	move(badge,Vector2(100.,0.))
	bowl._process(.05)
	bowl.cancel_drag()
	check(bowl.transform.is_equal_approx(home) and not bowl._spring,"Opening snapshots home")
	bowl.display(0,false)
	bowl.display(2,false)
	var pair := bowl.pile.coins
	for i in 2:
		pair[i].pos = Vector2.ZERO
		pair[i].y = Pile.FLOOR+i*Pile.THICK
	bowl.pile.jostle(Vector3.ZERO,4.2)
	bowl.pile.advance(3.)
	check(bowl.pile.resting and pair[0].pos.distance_to(pair[1].pos)>.07,"Aligned loose coins slide apart on landing")

func _initialize() -> void:
	var settings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map/tabletop_defaults.json")).Opening
	settings.merge({"bowl_shake":1.,"coin_gravity":16.,"coin_spin":1.,"bowl_tilt":11.,"bowl_lean":.25,"bowl_travel":.16,"bowl_flick":1.},true)
	var previous := Motion.preview
	Motion.preview = {"animations":true}
	for seat in [1,2]:
		for size_factor in [.7,1.,1.25]:
			var pile := Pile.new(settings,seat)
			var bowl = Bowl.make(1.25,pile)
			var badge := Button.new()
			badge.size = Vector2(120,120)
			badge.pressed.connect(bowl.shake)
			bowl.bind_drag(badge)
			var home := Vector3(1.,.002,2.)
			bowl.position = home
			bowl.resize_coins(size_factor)
			bowl.display(2,false)
			bowl.shake()
			bowl._process(Pile.STEP)
			check(bowl.tokens[0].transparency==0. and bowl.tokens[1].transparency==0.,"Settled coins stay opaque on click")
			bowl._process(3.)
			bowl.display(0,false)
			bowl.display(2,false)
			bowl.display(3,true)
			check(bowl.tokens[0].transparency==0. and bowl.tokens[1].transparency==0.,"Only new coins fade")
			for count in [0,1,5,28]:
				bowl.display(count,false)
				press(badge)
				move(badge,Vector2(1.,-2.))
				check(not bowl._spring,"Click dead zone")
				move(badge,Vector2(0.,-80.))
				for i in 5: bowl._process(Pile.STEP)
				check(bowl.position.y>home.y,"Bowl lifts")
				badge.button_up.emit()
				badge.pressed.emit()
				check(bowl._shake_left==0.,"Drag suppresses click")
				var bounded := true
				for i in 340:
					bowl._process(Pile.STEP)
					bounded = bounded and bowl.position.distance_to(home)<.18*1.25 and bowl.position.y>=home.y
					for idx in pile.coins.size():
						var c := pile.coins[idx]
						var normal: Vector3 = bowl.tokens[idx].basis.y
						if normal.y < -.9: inverted = true
						var edge := Vector2(normal.x,normal.z).length()*pile.coin_radius
						var needed := Pile.wall_height(c.pos.length()+pile.coin_radius)+Pile.THICK*.5+edge
						if bounded and c.y+.0001<needed:
							printerr("Wall overlap ",needed-c.y," count ",count," size ",size_factor," tick ",i," y ",c.y," edge ",edge)
							bounded = false
						peak_turn = maxf(peak_turn,absf(c.tilt))
						if count==1: peak_lift = maxf(peak_lift,c.y-Pile.FLOOR)
						bounded = bounded and c.pos.length()+pile.coin_radius<=.408 and c.touched
					if pile.resting and not bowl._spring: break
				check(bounded and pile.resting and bowl.position.is_equal_approx(home),"Settles in bounds count %d, bounded %s, asleep %s, home %s" % [count,bounded,pile.resting,bowl.position.is_equal_approx(home)])
				check(pile.target==count and pile.coins.size()==count and not bowl.in_flight(),"Cosmetic only")
			press(badge)
			move(badge,Vector2(0.,-60.))
			bowl._process(3.)
			check(not bowl.is_processing() and pile.resting,"Stationary held bowl sleeps")
			move(badge,Vector2(0.,45.))
			check(bowl.is_processing(),"Reversal wakes held bowl")
			bowl._process(.04)
			check(not pile.resting,"Late reversal still jostles coins")
			badge.button_up.emit()
			bowl._process(3.)
			press(badge)
			move(badge,Vector2(120.,0.))
			bowl._process(.05)
			bowl.display(0,true)
			badge.button_up.emit()
			bowl._process(.8)
			check(bowl.tokens.is_empty() and bowl.position.is_equal_approx(home),"Payment during drag")
			if size_factor == 1.: wrist(bowl,badge)
			badge.free()
			bowl.free()
	Motion.preview = previous
	check(inverted and peak_turn>PI and peak_lift>.1,"Energetic flick turns an exposed coin")
	print("Peak turn ",peak_turn," rad, single coin height ",peak_lift)
	if failures==0: print("PASS: bowl drag, coin inertia, containment, payment and release")
	quit(failures)
