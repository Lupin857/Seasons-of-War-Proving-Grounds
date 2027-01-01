extends "res://tests/map_formation_battle_test.gd"

# Compare each scene with environment dimming off and at its saved strength.
func _luma(image: Image, zone: Rect2) -> float:
	var sample := image.get_region(Rect2i(zone))
	sample.resize(1,1,Image.INTERPOLATE_LANCZOS)
	return sample.get_pixel(0,0).get_luminance()

func _compare(label: String, faces: Array) -> void:
	var tuning = screen.hover_preview.tuning
	var direction: float = tuning.lighting.light_direction
	await _pair(label,faces)
	tuning._set_lighting({"light_direction":wrapf(direction+180.,-180.,180.)})
	await _pair(label+"-reverse",faces)
	tuning._set_lighting({"light_direction":direction})

func _pair(label: String, faces: Array) -> void:
	var t = screen.hover_preview.tuning
	var original: float = t.battle.vignette
	var pair := Image.create(2240,630,false,Image.FORMAT_RGB8)
	var plain := []
	paused = true
	for i in 2:
		var strength := maxf(original,.5) * i
		t._sliders.vignette.value = strength
		for tick in 4: await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var averages := []
		for face in faces:
			averages.append(_luma(image,Rect2(face.get_center()-face.size*.27,face.size*.54)))
		averages.append(_luma(image,Rect2(60,220,190,400)))
		print(label," dim ",strength," card and scenery luminance ",averages)
		if i == 0:
			plain = averages
		else:
			for j in faces.size():
				check(absf(plain[j]-averages[j]) <= .012,label+" preserves card light")
			check(plain.back()-averages.back() > .012,label+" dims the surrounding table")
		image.convert(Image.FORMAT_RGB8)
		image.resize(1120,630,Image.INTERPOLATE_LANCZOS)
		pair.blit_rect(image,Rect2i(0,0,1120,630),Vector2i(i*1120,0))
	check(pair.save_png(ProjectSettings.globalize_path("res://../.playtest/"+label+"-surroundings.png"))==OK,"Capture scene")
	t._sliders.vignette.value = original
	paused = false

func run() -> void:
	Motion.preview["animations"] = false
	await stage(Vector2i(1600,900))
	ring()
	for i in 5: await process_frame
	var formation = screen.confirmation.formation
	await _compare("formation",[formation.slots.front(),formation.extras.front().hit.get_global_rect()])
	ring()
	await process_frame
	var view = screen.confirmation.playback
	view._pause_playback()
	view._seek(0,false)
	await process_frame
	await _compare("combat",[view._projected(view.anchors[0][0]),view._projected(view.anchors[1][0])])
	Motion.preview.clear()
	quit(failures)
