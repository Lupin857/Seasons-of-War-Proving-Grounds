extends SceneTree
## Run with godot --headless --path Oasis --script res://tests/inspector_test.gd

class TestShop extends "res://shop.gd":
	func _restore() -> bool:
		versus_ai=false
		return false
	func _store() -> void:
		pass

var app
var errors = 0

func check(ok,note):
	if not ok:
		errors+=1
		printerr("FAIL ",note)
	else: print("PASS ",note)

func _initialize(): run.call_deferred()
func tick(sec): await create_timer(sec).timeout
func button(pos,pressed):
	var e = InputEventMouseButton.new()
	e.position = pos
	e.global_position = pos
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	return e
func move(pos):
	var e = InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	return e
func send(e):
	root.push_input(e,true)
func click(point):
	send(button(point,true))
	send(button(point,false))
func esc():
	var k=InputEventKey.new()
	k.keycode=KEY_ESCAPE
	k.pressed=true
	send(k)
func settle():
	for i in 600:
		await process_frame
		if not app.busy: return
func fresh(raid=false):
	app._close()
	app.versus_ai = false
	app.raid = raid
	app.rules.setup(raid,false,42)
	app.busy=false
	app.table.show_state(app._snapshot())
	app._refresh(app._snapshot())
	await process_frame
func open_fan(seat,pile):
	app.table._fan_open(seat,pile)
	await tick(.65)
	var entry=app.table.fan.cards[-1]
	var point=app.table.cam.unproject_position(entry.node.global_position)
	click(point)
	await tick(.70)
	return entry
func drag_inspector(dest):
	var center = app.inspector._center(app.inspector.face.polygon)
	send(button(center,true))
	send(move(center+Vector2(12,4)))
	send(move(dest))
	send(button(dest,false))
	await tick(.3)
	await settle()
func run():
	# This fixture clicks projected slots on the desktop table.
	root.size = Vector2i(1280,800)
	Engine.time_scale=3
	app=TestShop.new()
	var table = load("res://table.tscn").instantiate()
	table.name = "Table"
	app.add_child(table)
	root.add_child(app)
	app._leave_mode_picker()
	app._open_table()
	await tick(4)
	await settle()
	await fresh()
	var o=app.rules.g.market[0]
	var seat=app.rules.g.turn
	var physical=app.table.faces[o.id]
	var location=app.table.cam.unproject_position(physical.global_position)
	var slot_pose: Transform3D = physical.global_transform
	physical.set_meta("home",slot_pose.origin)
	physical.set_meta("rest_rot",slot_pose.basis.get_euler())
	physical.global_position += Vector3.UP*.20
	physical.global_rotation.x += .31
	app.table._move_card_to(physical,slot_pose,.80)
	app._inspect(o.id)
	if app.inspector==null: quit(1); return
	app.inspector.close_animated()
	var slot_quad: PackedVector2Array = app.table._face_quad(slot_pose)
	var return_error := 0.0
	for i in 4: return_error += slot_quad[i].distance_to(app.inspector.home[i])
	check(return_error<.1,"quick dismissal aims at the original flat slot")
	await tick(.64)
	check(physical.global_transform.is_equal_approx(slot_pose),"dismissed card is restored flat above the rug")
	click(location)
	await tick(.58)
	check(app.inspector!=null and not physical.visible,"market click opens inspector and hides original")
	if app.inspector==null:
		quit(1);return
	var inspector_texture: Texture2D = app.inspector.face.texture
	var original := preload("res://card_stock.gd").source_art(o.name)
	check(inspector_texture==original and not inspector_texture is ViewportTexture,
		"inspector draws the original artwork directly")
	check(app.inspector.face.uv[2].is_equal_approx(Vector2(original.get_size())),
		"the moving inspection quad samples the entire source at its native size")
	var finish: ShaderMaterial = app.inspector.face.material as ShaderMaterial
	check(finish!=null and finish.shader==preload("res://inspect_card.gdshader"),
		"the inspection print keeps the same rounded corners")
	check(inspector_texture!=preload("res://card_print_view.gd").texture(o.name),
		"the tabletop preview still has its own rendered texture")
	check(app.table.inspector_open,"world input locked while the print is up")
	click(Vector2(5,60))
	await tick(.58)
	check(app.inspector==null and physical.visible,"outside click returns and unhides the original card")
	click(location)
	await tick(.58)
	var own=app.table.cam.unproject_position(app.table._owner_pos(seat,"water"))
	await drag_inspector(own)
	check(app.rules.g.players[seat].owned.has(o.name),"drag from inspector to your row buys the exact card")
	app.rules.act("pass")
	app.table.show_state(app._snapshot())
	app._refresh(app._snapshot())
	var entry=await open_fan(seat,"bought")
	check(app.inspector!=null and not entry.node.visible,"click on fan opens inspector from exact fan sheet")
	if app.inspector==null: quit(1);return
	esc()
	await tick(.6)
	check(app.inspector==null and is_instance_valid(app.table.fan) and entry.node.visible,"Escape dismisses inspector while preserving fan and source sheet")
	var fan_point=app.table.cam.unproject_position(entry.node.global_position)
	click(fan_point)
	await tick(.6)
	await drag_inspector(app.table.cam.unproject_position(app.table._discard_pos()))
	check(app.rules.g.discard.has(o.name),"dragging the inspected owned fan sheet to discard sells it")
	await fresh(true)
	o=app.rules.g.market[0]
	seat=app.rules.g.turn
	var buy=app.rules.actions().filter(func(a): return a.kind=="buy" and a.enabled and a.offer_id==o.id and a.role=="Offense")[0]
	app.rules.act(buy.id)
	app.rules.act("pass")
	app.table.show_state(app._snapshot())
	app._refresh(app._snapshot())
	await open_fan(seat,"attack")
	if app.inspector==null: quit(1);return
	await drag_inspector(app.table.cam.unproject_position(app.table._owner_pos(seat,"defense")))
	check(app.rules.g.players[seat].roster.Defense.has(o.name),"inspect a Raid offense sheet and drop onto defense to transfer")
	print("INSPECTOR FAILURES ",errors)
	app.queue_free()
	await process_frame
	quit(errors)
