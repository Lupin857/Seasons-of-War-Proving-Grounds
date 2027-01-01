extends "res://tests/map_formation_battle_test.gd"

func check_section_settings(t, page: String, heading: String, keys: Array, defaults: Dictionary) -> void:
	var nav = t.navigation
	nav._filter(heading)
	check(not nav.matches.is_item_disabled(0),"Find "+heading)
	nav._jump(0)
	for i in 3: await process_frame
	if not check(str(t.pages.get_current_tab_control().name)==page,"Jump to "+page+" for "+heading): return
	var controls: Dictionary = t.attack_sliders if page=="Attack" else t._sliders
	for key in keys:
		var slider: HSlider = controls[key]
		check(is_equal_approx(slider.value,defaults[key]),"Saved setting "+key)
		for value in [slider.min_value,slider.max_value]:
			slider.value = value
			check(is_equal_approx(t.current_settings()[key],value),"Live settings payload "+key)
	t._reset()
	for key in keys:
		check(is_equal_approx(t.current_settings()[key],defaults[key]) and is_equal_approx(controls[key].value,defaults[key]),"Reset setting "+key)

func run() -> void:
	root.size = Vector2i(1440,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var t = screen.hover_preview.tuning
	var saved_tabs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map/tabletop_defaults.json"))
	check(t.battle == saved_tabs.Battle and t.opening == saved_tabs.Opening,"Fresh Battle and Opening defaults")
	t._panel.show()
	var nav = t.navigation
	for i in t.pages.get_tab_count():
		t.pages.current_tab = i
		check(nav.chooser.text == str(t.pages.get_current_tab_control().name),"Menu maps page "+str(i))
	for c in t.find_children("*","HSlider",true,false):
		check(not c.tooltip_text.is_empty(),"Tooltip for "+str(c.get_path()))
	for entry in nav.entries:
		check(not entry.control.tooltip_text.is_empty(),"Help for "+entry.label)
	check(nav.entries.size() == t._sliders.size()+t.attack_sliders.size(),"All settings indexed")
	var assigned := {}
	for topic in nav.Catalog.TOPICS:
		for section in nav.Catalog.TOPICS[topic]:
			check(nav.sections.has(section),"Directory has a destination for "+section)
			assigned[section] = true
	for entry in nav.entries + nav.shortcuts:
		check(assigned.has(entry.section),"Give this section a subject: "+entry.label)
		check(is_instance_valid(entry.control) and entry.page.is_ancestor_of(entry.control),"Valid destination for "+entry.label)
	for page in saved_tabs:
		var actual := {}
		for entry in nav.entries:
			if entry.page.name == page: actual[entry.control] = true
		check(actual.size()==saved_tabs[page].size(),"Saved controls indexed in "+page)
	nav._browse(nav.Catalog.TOPICS.keys().find("Bowls and coins")+1)
	check(nav.matches.visible and not t._copy.get_parent().visible,"Browsing hides tab actions")
	check(nav.matches.get_item_metadata(0).page.name==&"Materials" and nav.matches.get_item_metadata(1).page.name==&"Opening","Bowl settings grouped across tabs")
	if DisplayServer.get_name() != "headless":
		for i in 5: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/f6-subjects.png"))
	nav._jump(1)
	for i in 3: await process_frame
	check(t.pages.get_current_tab_control().name==&"Opening" and t._copy.get_parent().visible,"Jump restores owning tab and actions")
	check(t.current_settings()==saved_tabs.Opening,"Browsing leaves tab payload intact")
	nav._browse(1)
	nav.matches.grab_focus()
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	t._input(escape)
	check(not nav.matches.visible and t.pages.visible,"Escape returns from subject browsing")
	nav._filter("flag replacement")
	check(nav.matches.item_count==1 and not nav.matches.is_item_disabled(0),"Find replacement preview")
	nav._jump(0)
	for i in 3: await process_frame
	check(t.pages.get_current_tab_control().name==&"Standards" and not is_instance_valid(t.get_node("StandardPreview").take),"Finding the preview does not start it")
	await check_section_settings(t,"Standards","Winning sweep",preload("res://map/standard_settings.gd").OPTIONS.keys(),saved_tabs.Standards)
	var lab = t.get_node("StandardPreview")
	var phase = screen.rules.state.phase
	check(phase!="battle","Preview fixture starts outside a battle")
	lab.replay()
	if check(is_instance_valid(lab.take),"Replacement preview available outside battle"):
		lab._seek(1.)
		t._sliders.standard_sand_ms.value = 1450.
		lab._seek(.45)
		check(lab.take.markers[1].is_visible_in_tree(),"Scrub after changing dissolve duration restores loser")
		t._reset()
		lab.replay()
		await process_frame
		t.pages.current_tab = t.pages.get_node("Battle").get_index()
		await process_frame
		check(not is_instance_valid(lab.take) and screen.rules.state.phase==phase,"Leaving preview preserves the match")
	await check_section_settings(t,"Battle","Lift and tuck overlap",["attachment_overlap"],saved_tabs.Battle)
	await check_section_settings(t,"Battle","Surroundings dimming",["vignette","vignette_in_ms","vignette_out_ms"],saved_tabs.Battle)
	await check_section_settings(t,"Attack","Battle tokens",["token_cascade_ms","token_close_start","token_close_ease","token_overlap","token_lift"],saved_tabs.Attack)
	await check_section_settings(t,"Battle","Deck gathering",["deck_compress_ms","gather_ms","gather_stagger","deck_drop_ms","deck_puff","deck_puff_ms","extend_ms","pre_charge_ms"],saved_tabs.Battle)
	await check_section_settings(t,"Battle","Wound sand",["cube_sand_ms","cube_linger_ms","cube_density","cube_grain_size","cube_opacity","cube_wind","cube_swirl","cube_cursor","cube_red","cube_gold_ms","cube_fade","cube_spread"],saved_tabs.Battle)
	await check_section_settings(t,"Attack","Discarded token sand",["token_sand","token_flow","attack_grain_size","token_linger_ms","token_life_scale","token_opacity","token_cursor","token_swirl","token_gold_ms","token_fade","token_spread"],saved_tabs.Attack)
	nav._filter("flick lift")
	nav._jump(0)
	for i in 4: await process_frame
	check(t.pages.get_current_tab_control().name == &"Opening","Jump to bowl handling")
	var rigid: CheckButton = t._sliders.bowl_rigid
	var old_mode := rigid.button_pressed
	for enabled in [not old_mode,old_mode]:
		rigid.button_pressed = enabled
		check(t.current_settings().bowl_rigid == float(int(enabled)),"Bowl mode included in Opening payload")
		for bowl in screen.tabletop.bowls.values():
			check(bowl.pile.cfg.bowl_rigid == float(int(enabled)),"Bowl mode reaches both seats")
	for key in ["bowl_tilt","bowl_lean","bowl_travel","bowl_flick","coin_gravity","coin_bounce","coin_spin","bowl_response","bowl_rock","bowl_grip","bowl_damping","bowl_drag","bowl_return","bowl_click_flick","bowl_click_cap","bowl_settle_delay","bowl_settle_drag","bowl_settle_speed","bowl_settle_timeout"]:
		var control: HSlider = t._sliders[key]
		var original := control.value
		for value in [control.min_value,control.max_value,original]:
			control.value = value
			check(is_equal_approx(t.current_settings()[key],value),"Opening payload "+key)
			for bowl in screen.tabletop.bowls.values():
				check(is_equal_approx(bowl.pile.cfg[key],value),"Live bowl "+key)
	nav._filter("walnut planks")
	check(nav.matches.item_count == 1 and not nav.matches.is_item_disabled(0),"Find wood by name")
	nav._jump(0)
	for i in 4: await process_frame
	check(t.pages.get_current_tab_control().name == &"Materials","Jump to Materials")
	var toggle: CheckButton = t._sliders.wood_planks
	var saved: bool = toggle.button_pressed
	toggle.button_pressed = not saved
	check(screen.tabletop.walnut.enabled != saved,"Toggle changes the table")
	check(t.current_settings().wood_planks == float(int(not saved)),"Toggle included in tab payload")
	var size_slider: HSlider = t._sliders.coin_diameter
	for factor in [size_slider.min_value,1.0,size_slider.max_value]:
		size_slider.value = factor
		check(is_equal_approx(t.current_settings().coin_diameter,factor),"Coin diameter in Materials payload")
		for bowl in screen.tabletop.bowls.values():
			check(is_equal_approx(bowl.pile.coin_radius,.102*factor),"Live collision size")
			check(is_equal_approx(bowl.tokens[0].scale.x,factor),"Live coin size")
			check(is_equal_approx(bowl.material_override.get_shader_parameter("coin_scale"),factor),"Live contact size")
		if DisplayServer.get_name() != "headless":
			for i in 5: await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/coin-size-%d.png"%roundi(factor*100)))
	if DisplayServer.get_name() != "headless":
		for i in 8: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/f6-wood.png"))
	t._reset()
	check(toggle.button_pressed == saved and screen.tabletop.walnut.enabled == saved,"Materials reset")
	nav._filter("bowl brass")
	check(nav.matches.item_count==6,"All bowl finish controls searchable")
	nav._jump(nav.matches.item_count-1)
	for i in 5: await process_frame
	var keys := preload("res://map/water_bowl.gd").FINISH_KEYS
	var before: Dictionary = t.current_settings()
	var lighting: Dictionary = t.lighting.duplicate()
	if DisplayServer.get_name() != "headless":
		for i in 5: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/f6-bowl.png"))
	for key in keys:
		var slider: HSlider = t._sliders[key]
		slider.value = slider.min_value if slider.value != slider.min_value else slider.max_value
		check(is_equal_approx(t.current_settings()[key],slider.value),"Bowl finish in payload "+key)
		for bowl in screen.tabletop.bowls.values():
			check(is_equal_approx(bowl.material_override.get_shader_parameter(key),slider.value),"Both seats "+key)
	screen.render()
	await process_frame
	check(t.lighting==lighting,"Bowl tuning leaves global lighting unchanged")
	for bowl in screen.tabletop.bowls.values():
		for key in keys:
			check(is_equal_approx(bowl.material_override.get_shader_parameter(key),t.finishes[key]),"Redraw "+key)
	t._reset()
	for key in keys:
		check(is_equal_approx(t.finishes[key],before[key]),"Reset "+key)
	nav.query.text = "brass"
	nav._filter("brass")
	check(nav.matches.item_count >= 4,"Find brass settings")
	if DisplayServer.get_name() != "headless":
		for i in 3: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/f6-find.png"))
	nav._filter("lighting brass")
	nav._jump(0)
	for i in 4: await process_frame
	check(t.pages.get_current_tab_control().name == &"Lighting","Jump to brass")
	print("INDEXED ",nav.entries.size())
	if DisplayServer.get_name() != "headless":
		root.size = Vector2i(3440,1440)
		root.content_scale_size = root.size
		nav._browse(nav.Catalog.TOPICS.keys().find("Formation and gear")+1)
		for i in 6: await RenderingServer.frame_post_draw
		check(t._panel.get_global_rect().end.x<=root.size.x,"Ultrawide tuning fits")
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/f6-subjects-wide.png"))
	app.queue_free()
	for i in 3: await process_frame
	if not failures: print("PASS: F6 navigation and wood toggle")
	quit(failures)
