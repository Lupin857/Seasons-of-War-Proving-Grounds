extends "res://tests/map_formation_battle_test.gd"

func run() -> void:
	Motion.preview["animations"] = false
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	var game = screen.rules
	var snapshot = game.state.players.duplicate(true)
	var lab = screen.battle_lab
	var tuning = screen.hover_preview.tuning
	tuning.pages.current_tab = 6
	tuning._panel.show()
	await process_frame
	var anchor: Vector2 = tuning._panel.position
	check(tuning.current_settings().size() == tuning.BATTLE.size(),"All Battle controls included in Send")
	var section: FoldableContainer = tuning._sliders.cube_gravity.get_parent().get_parent()
	section.folded = true
	check(tuning.current_settings().has("cube_gravity"),"Folded settings included in Send")
	check(not tuning.current_settings().has("cube_drop_ms"),"Drop duration is driven by physics")
	for key in tuning.BATTLE_GROUPS["Damage physics"]:
		var slider: HSlider = tuning._sliders[key]
		check(is_equal_approx(slider.value,tuning.BATTLE[key]),"%s default is on a slider step" % key)
		var sample := slider.min_value if slider.value > slider.min_value else slider.max_value
		slider.value = sample
		check(is_equal_approx(tuning.current_settings()[key],sample),"%s sent while folded" % key)
		check(not tuning._format(key).ends_with(" ms"),"%s uses physical units" % key)
	tuning._reset()
	check(tuning.current_settings() == tuning.BATTLE,"Reset restores Battle physics and timings")
	for field in 3:
		for attacker in 2:
			lab.field.select(field)
			lab.start(screen,attacker)
			check(tuning.is_open() and tuning.pages.current_tab == 6 and tuning._panel.position == anchor and section.folded, "Battle tests preserve F6 tab, folds and position")
			check(lab.active(),"Starts from the live map")
			for turn in 2:
				var seat := (attacker+turn)%2
				if seat == 0:
					var site: int = screen.rules.exposed(0).front()
					await screen._reveal_order(site)
					var ids: Array = screen.rules.at(0,0 if site==1 else 3).map(func(u):return u.id)
					await screen._stage_move(ids)
					screen._confirm_move()
				for i in 100:
					if screen.rules.state.phase == "formation": break
					await process_frame
				if not check(screen.rules.state.phase == "formation","Reached formation"):
					quit(1)
					return
				check(screen.rules.state.battle.attacker==seat,"Correct attacker")
				check(screen.rules.state.battle.armies[0].size()==3 and screen.rules.state.battle.armies[1].size()==3,"Three on each side")
				await process_frame
				screen.confirmation.activate(screen)
				await process_frame
				var view = screen.confirmation.playback
				view._seek(view.frames.size()-1,false)
				await process_frame
				await process_frame
				screen.confirmation.activate(screen)
				await process_frame
			check(screen.confirmation.label(screen) == "Back to match", "Trial stops after the second order")
			screen.confirmation.activate(screen)
			await process_frame
			check(screen.rules==game and game.state.players==snapshot,"Restores suspended match")
	Motion.preview.clear()
	if failures==0: print("PASS: both Mobilize orders in both directions for all three battlefields")
	quit(failures)
