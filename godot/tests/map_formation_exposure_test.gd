extends "res://tests/map_formation_battle_test.gd"

# Follow one actual fighter so the print, wear, mesh and material never change.
const Layout = preload("res://map_lab/layout.gd")
const Feel = preload("res://map/feel.gd")
const CELL := Vector2i(144,200)
var sheet := Image.create(CELL.x*4,CELL.y*2,false,Image.FORMAT_RGB8)

func sample(card: MeshInstance3D, index: int, label: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var corners: PackedVector2Array = screen.table._face_quad(card.global_transform)
	var sum := Vector2.ZERO
	var n := Vector2.ZERO
	var clipped := 0
	for y in CELL.y:
		var v := (y+.5)/CELL.y
		var left := corners[0].lerp(corners[3],v)
		var right := corners[1].lerp(corners[2],v)
		for x in CELL.x:
			var pixel := Vector2i(left.lerp(right,(x+.5)/CELL.x))
			if not Rect2i(Vector2i.ZERO,img.get_size()).has_point(pixel):
				clipped += 1
				continue
			var color := img.get_pixelv(pixel)
			sheet.set_pixel(x+CELL.x*(index%4),y+CELL.y*floori(index/4.),color)
			if x<16 or x>=128: continue
			if y>=28 and y<128:
				sum.x += color.get_luminance()
				n.x += 1
			if y>=148 and y<180:
				sum.y += color.get_luminance()
				n.y += 1
	check(clipped==0,"Uncropped print "+label)
	print("Exposure ",index," ",label," art/rules luma ",sum/n," normal ",card.global_basis.y," position ",card.global_position)

func run() -> void:
	Motion.preview["animations"] = false
	await stage(Vector2i(1600,900))
	ring()
	for i in 12: await process_frame
	var view = screen.confirmation.formation
	var fighter: MeshInstance3D = view.units[view.model.deck[1].map_id].card
	var glow: MeshInstance3D = fighter.get_node("SelectionFX")
	var pose := fighter.global_transform
	var t = screen.hover_preview.tuning
	paused = true
	print("Formation glow visible ",glow.visible," opacity ",glow.material_override.get_shader_parameter("opacity") if glow.material_override else glow.mesh.material.get_shader_parameter("opacity")," vignette ",t.battle.vignette)
	await sample(fighter,0,"formation")
	glow.hide()
	await sample(fighter,1,"no glow")
	t._sliders.vignette.value = 0.
	await sample(fighter,2,"no scenery dimming")
	screen.lighting.reflect_cursor(Vector2(-1,-1),screen.rendered_size)
	await sample(fighter,3,"no cursor")
	# Build real hand slots through the planning presenter. Keep only their
	# transform, then move this exact fighter into the middle hand position.
	screen._order_hand(0,screen.tabletop.rect(Vector2(1344,755),Vector2(332,134)),screen.card_height*Layout.HAND_SCALE)
	var hand: Array = screen.hand_meshes[0]
	var slot: MeshInstance3D = hand[floori(hand.size()/2.)].mesh
	var hand_pose := slot.global_transform
	print("Same shader ",slot.get_active_material(0).shader==fighter.get_active_material(0).shader," same mesh ",slot.mesh==fighter.mesh," held ",fighter.get_instance_shader_parameter("held_satin")," vs ",slot.get_instance_shader_parameter("held_satin"))
	for item in hand: item.mesh.hide()
	for extra in view.extras: extra.card.hide()
	fighter.global_transform = hand_pose
	await sample(fighter,4,"planning pose")
	RenderingServer.global_shader_parameter_set("oasis_satin",0.)
	await sample(fighter,5,"planning no satin")
	fighter.global_transform = pose
	await sample(fighter,6,"formation no satin")
	RenderingServer.global_shader_parameter_set("oasis_tent",Vector4.ZERO)
	await sample(fighter,7,"formation no satin or canopy")
	RenderingServer.global_shader_parameter_set("oasis_satin",Feel.values.finish)
	RenderingServer.global_shader_parameter_set("oasis_tent",screen.lighting.transmission)
	check(sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/formation-exposure.png"))==OK,"Save sample sheet")
	paused = false
	quit(failures)
