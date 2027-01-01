extends "res://tests/map_formation_battle_test.gd"

# Two distinct failure modes from the 3440x1377 formation reports:
# a sheet can drift above its own fighter or cover a different fighter
# even while perfectly tucked. Probe the same physical hits as the player.
const Stack = preload("res://map/attachment_stack.gd")
var view
var axe: Dictionary

func _probe(label: String, check_neighbor := false) -> void:
	var cfg: Dictionary = screen.hover_preview.tuning.battle
	var owner: MeshInstance3D = view.units[axe.owner_id].card
	var expected := Stack.tucked(Transform3D.IDENTITY,axe.depth,cfg)
	var local_pose: Transform3D = owner.global_transform.affine_inverse()*axe.card.global_transform
	var drift := local_pose.origin-expected.origin
	var center: Vector2 = screen.table.cam.unproject_position(owner.global_position)
	var above: bool = screen._front_card(center) == axe.hit
	print(label," axe local drift=",drift," y=",local_pose.origin.y," covers owner=",above)
	check(axe.card.get_parent()==owner and drift.length()<.0001 and local_pose.basis.is_equal_approx(expected.basis),label+" Axe retains its local tuck")
	check(not above,label+" Axe stays under its owner")
	if not check_neighbor: return
	var buried := 0
	var extent := Stack.Layout.Stock.FACE_SIZE
	for x in range(30,49,2):
		for z in range(-42,43,4):
			var p := owner.global_transform*Vector3(x*.01*extent.x,Stack.Layout.TileStock.FACE_Y,z*.01*extent.y)
			var hit = screen._front_card(screen.table.cam.unproject_position(p))
			if hit and hit != view.units[axe.owner_id].hit:
				for item in view.extras:
					if item.hit==hit and item.owner_id!=axe.owner_id: buried += 1
	print(label," adjacent equipment over middle face=",buried," / 220")
	check(buried==0,label+" Neighbor's attachments leave the middle print clear")

func _swap_to(target_index: int) -> void:
	var owner: MeshInstance3D = view.units[axe.owner_id].card
	var start: Vector2 = screen.table.cam.unproject_position(owner.global_position)
	var end: Vector2 = view.slots[target_index].get_center()
	mouse(start,false)
	mouse(start,true,true)
	if not check(view.held.get("id",-1)==axe.owner_id,"Drag starts on equipped fighter"): return
	for i in range(1,7):
		mouse(start.lerp(end,i/6.),true)
		await process_frame
	mouse(end,false,true)
	mouse(Vector2(8,8),false)
	await create_timer(.85).timeout
	check(view.model.deck[target_index].map_id==axe.owner_id,"Equipped fighter lands in requested slot")
	_probe("after reorder "+str(target_index))

func run() -> void:
	Motion.preview["animations"] = false
	await stage(Vector2i(3440,1377))
	screen.rules.state.players[0].gear.append_array(["Battle Axe","Heirloom Blade"])
	screen.rules.state.players[0].sh = 2
	ring()
	await process_frame
	await process_frame
	view = screen.confirmation.formation
	if not check(view.model.deck.size()>=3,"Three units for the reported overlap"):
		quit(1)
		return
	for title in ["Heirloom Blade","arm","sh","sh","Battle Axe"]:
		var item: Dictionary = view.extras.filter(func(r): return r.source<0 and r.title==title).front()
		var slot := 1 if title=="Battle Axe" else 0
		var start: Vector2 = screen.table.cam.unproject_position(item.card.global_position)
		var end: Vector2 = view.slots[slot].get_center()
		mouse(start,false)
		mouse(start,true,true)
		mouse(end,true)
		mouse(end,false,true)
		await process_frame
		if not check(item.source==slot,"Attach "+title):
			quit(1)
			return
		if slot==1: axe=item
	mouse(Vector2(8,8),false)
	await process_frame
	Motion.preview["animations"] = true
	_probe("initial",true)
	await _swap_to(2)
	await _swap_to(1)
	mouse(view.slots[1].get_center(),false)
	await create_timer(.5).timeout
	_probe("while hovering")
	mouse(Vector2(8,8),false)
	await create_timer(.85).timeout
	_probe("after hover",true)
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var tag := "before" if "--before" in OS.get_cmdline_user_args() else "after"
		var crop := frame.get_region(Rect2i(920,170,1600,940))
		check(crop.save_png(ProjectSettings.globalize_path("res://../.playtest/gear-"+tag+".png"))==OK,"Capture saved")
	Motion.preview.clear()
	if not failures: print("PASS: attachment order and neighbor clearance")
	quit(failures)
