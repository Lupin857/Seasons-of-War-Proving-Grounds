extends SceneTree

const Bowl = preload("res://map/water_bowl.gd")
const Pile = preload("res://map/water_pile.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: ",message)
		failures += 1

func _initialize() -> void:
	var settings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map/tabletop_defaults.json")).Opening
	for seed_value in [1,2]:
		var pile := Pile.new(settings,seed_value)
		pile.set_count(2,false)
		var bowl = Bowl.make(1.2,pile)
		bowl.display(2,false)
		bowl.start_opening()
		bowl.sample_water(-0.1)
		check(bowl.tokens.is_empty(),"Empty bowl enters before first drop")
		bowl.sample_water(0.04)
		check(bowl.tokens.size()==1 and bowl.in_flight(),"First token falls alone")
		check(bowl.tokens[0].transparency>0 and bowl.tokens[0].transparency<1,"First coin fades into view")
		bowl.sample_water(0.25)
		check(bowl.tokens[0].transparency==0,"First coin fully visible")
		check(bowl.tokens.size()==2 and bowl.in_flight(),"Second token follows")
		var first: Transform3D = bowl.tokens[0].transform
		bowl.sample_water(3.0)
		check(pile.resting and not bowl.in_flight(),"Coins settle")
		var pose: Transform3D = bowl.tokens[0].transform
		bowl.sample_water(-0.1)
		bowl.sample_water(0.25)
		check(first.is_equal_approx(bowl.tokens[0].transform),"Scrubbing is deterministic")
		bowl.end_opening()
		check(pose.is_equal_approx(bowl.tokens[0].transform),"Skip and natural finish agree")
		bowl.free()
		bowl = Bowl.make(1.2,pile)
		bowl.display(2,true)
		check(pose.is_equal_approx(bowl.tokens[0].transform),"Redraw preserves the pile")
		pile.shake(1.0)
		check(not pile.resting and not pile.coins[0].sleeping,"Shake wakes resting tokens")
		pile.advance(0.06)
		check(not pose.origin.is_equal_approx(Vector3(pile.coins[0].pos.x,pile.coins[0].y,pile.coins[0].pos.y)),"Shake moves tokens")
		pile.shake(1.0)
		pile.advance(4.0)
		check(pile.resting and pile.target == 2 and pile.coins.size() == 2,"Repeated shakes preserve the water count")
		bowl.display(5,true)
		check(not pile.resting and pile.coins.size()==3,"One new coin wakes the bowl")
		for coin in pile.coins:
			check(not coin.sleeping,"Every existing coin wakes on arrival")
		pile.advance(4.0)
		check(pile.resting and pile.coins.size()==5,"Production settles at the new count")
		for coin in pile.coins:
			check(coin.sleeping and coin.pos.length()<0.31 and coin.y>=Pile.FLOOR,"All coins sleep in the bowl")
		bowl.display(0,true)
		check(bowl.tokens.is_empty(),"Payment clears the display")
		bowl.display(99,false)
		check(bowl.tokens.size()==Pile.MAX_SHOWN,"Cap is visual only")
		for factor in [.7,1.25,1.]:
			bowl.resize_coins(factor)
			pile.shake(1.5)
			pile.advance(4.)
			check(pile.resting and pile.coins.size()==28,"Resized pile settles")
			for c in pile.coins:
				check(c.pos.length()+pile.coin_radius<=.40701,"Resized coin containment")
				check(c.y+.00001>=Pile.wall_height(c.pos.length()+pile.coin_radius)+Pile.THICK*.5,"Wall clearance")
		bowl.free()
	if failures == 0: print("PASS: Water opening, seek, skip, redraw, wake, production, payment and cap")
	quit(failures)
