extends "res://tests/map_formation_battle_test.gd"

const L = preload("res://map_lab/layout.gd")

func run() -> void:
	Motion.preview["animations"] = false
	await stage(Vector2i(1600,900))
	ring()
	await process_frame
	await process_frame
	var cam: Camera3D = screen.table.cam
	var rest := cam.transform
	var lens := cam.fov
	Motion.preview["animations"] = true
	Motion.preview["battle_sounds"] = false
	if not await fight_from_bell():
		quit(1)
		return
	var view = screen.confirmation.playback
	check(view.entrance_active, "Gather and camera move together")
	for i in 240:
		if not view.entrance_active: break
		await process_frame
	view._pause_playback()
	check(not view.entrance_active and cam.fov < lens, "Combat lens in place")
	var battle_lens := cam.fov
	view.timing.zoom_percent = 80
	await process_frame
	await process_frame
	check(cam.fov > battle_lens, "Live lens update")
	for seat in 2:
		var pose: Transform3D = view.anchors[seat][0]
		var card := L.Stock.FACE_SIZE * Vector2(pose.basis.x.length(),pose.basis.z.length())
		check(card.is_equal_approx(L.WORLD_CARD), "Combat uses map stock")
		var hit = view.slot_faces[seat][0]
		var center := cam.unproject_position(pose.origin)
		check(hit._has_point(center-hit.global_position), "Reprojected pile is clickable")
		check(not hit._has_point(center-hit.global_position+Vector2.RIGHT*card.x*300), "Empty table is not clickable")
	view._seek(view.frames.size()-1,false)
	await process_frame
	await process_frame
	ring()
	for i in 240:
		if screen.rules.state.phase != "battle" and not screen.resolving_motion: break
		await process_frame
	check(screen.rules.state.phase == "resolve", "Bell returns to Map")
	check(cam.transform.is_equal_approx(rest) and is_equal_approx(cam.fov,lens), "Exact table camera restored")
	Motion.preview.clear()
	if failures == 0: print("PASS: Map animated camera, tuning, pile hits and Return")
	quit(failures)
