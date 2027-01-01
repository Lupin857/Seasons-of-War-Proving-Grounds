extends "res://tests/map_formation_battle_test.gd"

# Run with -Rendered -FixedStep -UserArgs '--capture'. Leave the particles
# and physics ticking, and keep the crop anchored to the original card.
func capture_erosion(wounds) -> void:
	var center := Vector2i(screen.table.cam.unproject_position(wounds.cubes.front().mesh.global_position))
	var sheet := Image.create(1080,400,false,Image.FORMAT_RGB8)
	var crop := Rect2i(center-Vector2i(135,100),Vector2i(270,200))
	var ticks := [0,4,8,12,16,20,26,38]
	for tick in 39:
		await RenderingServer.frame_post_draw
		if tick not in ticks: continue
		var frame := root.get_texture().get_image()
		frame.convert(Image.FORMAT_RGB8)
		var index := ticks.find(tick)
		sheet.blit_rect(frame,crop,Vector2i(index%4*270,floori(index/4.)*200))
	check(sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/wound-live.png"))==OK,"Continuous wound capture")
