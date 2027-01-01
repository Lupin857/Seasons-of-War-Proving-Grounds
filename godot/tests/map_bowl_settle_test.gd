extends "res://tests/map_water_toss_test.gd"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map/tabletop_defaults.json")).Opening
	settings.bowl_rigid = 1.
	Motion.preview = {"animations":true}
	var mode := "baseline"
	if OS.get_cmdline_user_args().has("--damp"): mode = "damp"
	if OS.get_cmdline_user_args().has("--inelastic"): mode = "inelastic"
	print("SETTLE ", mode," count trial tick saved stationary rescues late_spin_ticks last_spin normal_jump tilt_change")
	for count in [2,5,10,20]:
		for trial in 6:
			var pile := Pile.new(settings,trial+1)
			var bowl := Bowl.make(1.2,pile) as Bowl
			var badge := Button.new()
			badge.size = Vector2(120,120)
			root.add_child(bowl)
			root.add_child(badge)
			bowl.bind_drag(badge)
			bowl.display(count,false)
			if trial%2:
				press(badge)
				move(badge,Vector2(42.,0.))
			else: bowl.shake()
			var previous: Array[Transform3D] = []
			var rescues := 0
			var jitter := 0
			var spin := 0.
			var last_time := 0.
			for tick in int((settings.get("bowl_settle_timeout",3.)+2.)*Engine.physics_ticks_per_second):
				if trial%2 and tick==7: move(badge,Vector2(-42.,0.))
				if trial%2 and tick==13: badge.button_up.emit()
				previous.clear()
				for token in bowl.tokens: previous.append(token.transform)
				await physics_frame
				if not bowl.rigid_active():
					var jump := 0.
					var tilt := 0.
					for i in previous.size():
						jump = maxf(jump,rad_to_deg(previous[i].basis.y.angle_to(bowl.tokens[i].basis.y)))
						var a := previous[i].basis.y.angle_to(Vector3.UP)
						var b := bowl.tokens[i].basis.y.angle_to(Vector3.UP)
						tilt = maxf(tilt,rad_to_deg(absf(minf(a,PI-a)-minf(b,PI-b))))
					print("SETTLE ",[count,trial,tick,pile.landed.size(),snappedf(last_time,.01),rescues,jitter,snappedf(spin,.01),snappedf(jump,.01),snappedf(tilt,.01)])
					check(pile.landed.size()==count and tilt<10.,"Final frame retains coin lean")
					var survivor := bowl.tokens[0].transform
					bowl.display(count-1,true)
					check(bowl.tokens[0].transform.is_equal_approx(survivor),"Payment preserves the first surviving pose")
					bowl._process(1./60.)
					check(bowl.tokens[0].basis.is_equal_approx(survivor.basis),"Falling survivor keeps its lean")
					bowl._process(4.)
					bowl.display(count,true)
					check(bowl.tokens[0].basis.is_equal_approx(survivor.basis),"Delivery preserves the survivor")
					break
				rescues = bowl._rigid.rescues
				last_time = bowl._rigid.stationary
				if last_time>.45 and mode!="baseline":
					for disk in bowl._rigid.disks:
						if mode=="damp": disk.angular_damp = 12.
						else: disk.physics_material_override.bounce = 0.
				if last_time>2.:
					spin = 0.
					for disk in bowl._rigid.disks:
						spin = maxf(spin,disk.angular_velocity.length())
					if spin>.25: jitter+=1
			check(not bowl.rigid_active(),"Released bowl must settle")
			bowl.free()
			badge.free()
	print("Bowl settle diagnostic completed")
	quit(failures)
