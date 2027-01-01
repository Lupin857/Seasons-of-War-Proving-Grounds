extends "res://tests/map_formation_battle_test.gd"

const PREVIEW := Rect2(966,510,366,506)

func mean_ink(img: Image, q: PackedVector2Array) -> float:
	var sum := 0.
	for x in range(12,48):
		for y in range(14,52):
			var p := q[0].lerp(q[1],x*.01).lerp(q[3].lerp(q[2],x*.01),y*.01)
			sum += img.get_pixelv(Vector2i(p)).get_luminance()
	return sum*255./(36.*38.)

func run() -> void:
	seed(540314)
	root.size = Vector2i(1920,1080)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var t = screen.hover_preview.tuning
	var v = screen.hover_preview.view
	t._set_lighting({"light_motion":0.,"light_cursor_strength":0.,"light_dust_amount":0.})
	await create_timer(1.4).timeout
	var src: MeshInstance3D = screen.hand_meshes[0][0].mesh
	check(screen.hand_meshes[0][0].action=="Shop","Shop source")
	v.present(src,PREVIEW,false)
	v.set_pointer(Vector2.ZERO)
	await create_timer(.7).timeout
	paused = true
	var hand: PackedVector2Array = screen.table._face_quad(src.global_transform)
	print("Hand corners ",hand)
	var face := PackedVector2Array([PREVIEW.position,PREVIEW.position+Vector2.RIGHT*PREVIEW.size.x,PREVIEW.end,PREVIEW.position+Vector2.DOWN*PREVIEW.size.y])
	var baseline := "--baseline" in OS.get_cmdline_user_args()
	var sun: float = t.lighting.light_direction
	var gloss: float = t.lighting.light_card_gloss
	var sweep: float = t.lighting.get("light_preview_satin",1.)
	for reverse in [false,true]:
		for satin in [true,false]:
			var ref_hand := 0.
			var matched := 0.
			var settings := {"light_direction":sun+180. if reverse else sun,"light_card_gloss":gloss if satin else 0.}
			for mode in (["before"] if baseline else ["original","matched","dim"]):
				if not baseline:
					settings.light_preview_satin = 1. if mode=="original" else sweep
					settings.light_preview_match = 0. if mode=="original" else 1.
					settings.light_preview_brightness = .75 if mode=="dim" else 1.
				t._set_lighting(settings)
				for i in 5: await RenderingServer.frame_post_draw
				var shot := root.get_texture().get_image()
				var h := mean_ink(shot,hand)
				var p := mean_ink(shot,face)
				if mode=="original": ref_hand = h
				if mode=="matched":
					matched = p
					check(absf(h-ref_hand)<.1,"Changing preview lighting leaves the fan alone")
					check(absf(p-h)<(4. if satin else 1.),"Matched Shop artwork")
					check(v._stage.stock.global_basis.y.normalized().dot(src.global_basis.y.normalized())>.999,"Source inclination")
				if mode=="dim":
					check(p<matched-4. and absf(h-ref_hand)<.1,"Independent preview brightness")
				print("Shop ",mode," reverse ",reverse," satin ",satin," hand ",h," preview ",p," gap ",p-h)
				if satin and mode!="dim":
					var path: String = "res://../.playtest/shop-light-"+mode+("-reverse" if reverse else "")+".png"
					check(shot.save_png(ProjectSettings.globalize_path(path))==OK,"Saved capture")
	paused = false
	app.queue_free()
	for f in 4: await process_frame
	quit(failures)
