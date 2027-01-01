extends "res://tests/merchant_case_preview.gd"
## Isolated motion storyboard. The actual market remains open and input is paused.
## Reuse the case fixture's camera, stock clearance tests and nine real piles.
const HALF_OPEN := 4.09
const HALF_PEEK := 2.88
const SERIES := [0.,.24,.5,.64,.745,.835,.90,.945,1.,.94,.84,.63,.5,.27,0.]
var rig: Node3D
var model: Node3D
var pivots := []
var fabric := []
var row := {}
var inventory := {}
var prefix: String
var dock_x: float
var peek_x: float
var rest_camera: Transform3D
var pull_right: Node3D
var rival: bool

func run() -> void:
	if not check(DisplayServer.get_name() != "headless","Use -Rendered"):
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	rival = "--rival" in args
	root.size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
	root.content_scale_size = root.size
	prefix = ProjectSettings.globalize_path("res://../.playtest/roll-%d-%s-" % [root.size.x,"rival" if rival else "local"])
	seed(472391)
	Motion.preview.animations = true
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var tuning = screen.hover_preview.tuning
	tuning._set_lighting(tuning.daylight_settings("Open tent"))
	await create_timer(1.8).timeout
	var state = screen.rules.state
	state.active = int(rival)
	state.phase = "resolve"
	for stack in state.board.stacks: stack.clear()
	for seat in 2:
		state.board.stacks[3+seat].append({"action":"Shop","seat":seat,"at":3+seat})
	screen.render()
	await process_frame
	if not check(screen.rules.reveal(3+int(rival)),"Reveal Shop"):
		quit(1)
		return
	screen.render()
	await create_timer(2.).timeout
	var shop = screen.merchant
	if not check(shop.stacks.size()==9,"Nine settled stacks"):
		quit(1)
		return
	paused = true
	shop.controls.hide()
	var tray: MeshInstance3D = shop.group.get_node("MerchantTray")
	var span := tray.mesh.get_aabb().size
	var gray := StandardMaterial3D.new()
	gray.albedo_color = Color(.26,.26,.26).linear_to_srgb()
	gray.roughness = .62
	tray.material_override = gray
	rest_camera = screen.table.cam.global_transform
	await _save("before")
	tray.mesh = null
	rig = Node3D.new()
	shop.group.add_child(rig)
	rig.position = Vector3(tray.position.x,shop.well_height,tray.position.z)
	rig.scale = Vector3(span.x / CASE_SIZE.x,span.x / CASE_SIZE.x,span.z / CASE_SIZE.y)
	var doc := GLTFDocument.new()
	var data := GLTFState.new()
	if not check(doc.append_from_file(ProjectSettings.globalize_path("res://../.playtest/roll.glb"),data)==OK,"Import roll"):
		quit(1)
		return
	model = doc.generate_scene(data) as Node3D
	rig.add_child(model)
	for part in ["Velvet","BindingNear","BindingFar"]:
		var mesh := model.find_child(part,true,false) as MeshInstance3D
		if not check(mesh != null,"Cloth "+part):
			quit(1)
			return
		fabric.append(mesh)
	for part in ["RollLeft","RollRight"]:
		var pivot := model.find_child(part,true,false) as Node3D
		if not check(pivot != null,"Pivot "+part):
			quit(1)
			return
		pivots.append(pivot)
	pull_right = model.find_child("PullRight",true,false) as Node3D
	for i in shop.stacks.size():
		for card in shop.stacks[i]:
			if i in [4,5,6,7]: row[card] = card.transform
			else: inventory[card] = card.transform
	for coin in shop.group.find_children("Inlay*","Node3D",false,false):
		inventory[coin] = coin.transform
	_clearance(rig,"Roll",true)
	var cam: Camera3D = screen.table.cam
	var edge: Vector2 = cam.unproject_position(rig.global_position)
	var at_left: Vector3 = screen.table._project(Vector2(0,edge.y),rig.global_position.y)
	var left := rig.to_local(at_left).x
	dock_x = left + .32 - HALF_PEEK
	peek_x = left + HALF_PEEK + .65
	check(row.size()==4 and pull_right != null,"Four upright public offers and leading pull")
	print("Roll ",root.size," dock ",dock_x," peek ",peek_x," bell ",screen.table_bell.button.get_global_rect())
	var before := hash([state.market.row,state.market.unit_decks,state.market.stock,state.rng.state])
	_pose(1.)
	await _save("after")
	if "--still" not in args:
		for i in SERIES.size():
			_pose(SERIES[i])
			await _save("motion-%02d" % i)
	check(before==hash([state.market.row,state.market.unit_decks,state.market.stock,state.rng.state]),"Preview never changes offers or RNG")
	paused = false
	app.queue_free()
	for i in 5: await process_frame
	if not failures: print("PASS merchant roll ",prefix)
	quit(int(failures>0))

func _pose(progress: float) -> void:
	# The narrow roll carries four upright offers. The remaining stock enters
	# only after the winding surfaces clear its footprint, offset over the seam.
	var pull := smoothstep(0.,.50,progress)
	var expand := smoothstep(.5,.81,progress)
	var delivery := smoothstep(.81,1.,progress)
	var center_x := lerpf(lerpf(dock_x,peek_x,pull),0.,expand)
	var half := lerpf(HALF_PEEK,HALF_OPEN,expand)
	for i in 2:
		var side := -1. if i==0 else 1.
		var pivot: Node3D = pivots[i]
		pivot.position.x = center_x + side*half
		pivot.rotation.z = -side*(half-HALF_OPEN)/.143
	for strip in fabric:
		strip.position.x = center_x
		strip.scale.x = half/HALF_OPEN
	for card in row:
		var home: Transform3D = row[card]
		card.transform = home.translated(Vector3.RIGHT*center_x*rig.scale.x)
		check(card.basis.is_equal_approx(home.basis),"Public card remains upright")
		var x := rig.to_local(card.global_position).x
		var extent: float = card.basis.x.length()*CardShape.SIZE.x*.5/rig.scale.x
		check(absf(x-center_x)+extent+.143 < half,"Public card clear of rollers")
	var entry := (1.-delivery)*rig.scale.z*5.7
	var lift := minf(.044,entry*.18)
	for item in inventory:
		item.visible = delivery > 0.
		var home: Transform3D = inventory[item]
		item.transform = home.translated(Vector3(0,lift,entry if rival else -entry))
	check(delivery<=0. or is_equal_approx(half,HALF_OPEN),"Stock waits for clear roller")
	if pull_right:
		print("Pull ",progress," pixels ",screen.table.cam.unproject_position(pull_right.global_position))

func _save(tag: String) -> void:
	for i in 6: await RenderingServer.frame_post_draw
	check(screen.table.cam.global_transform.is_equal_approx(rest_camera),"Camera stays fixed")
	check(root.get_texture().get_image().save_png(prefix+tag+".png")==OK,"Saved "+tag)

