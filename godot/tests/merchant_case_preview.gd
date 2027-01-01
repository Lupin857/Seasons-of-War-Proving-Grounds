extends "res://tests/map_formation_battle_test.gd"

# Standalone review only. No imports in the shipped scene. Preserve the live
# tabletop, physical stock, price sockets and shadow under the original tray.
const DEPTH_FACTOR := 1.10975 # Baked into the fitted Blender studies.
const CASE_SIZE := Vector2(8.54,4.42*DEPTH_FACTOR)
const FACE_LEVEL := preload("res://map/tile_stock.gd").FACE_Y
const CardShape = preload("res://card_shape.gd")

func run() -> void:
	if not check(DisplayServer.get_name() != "headless","Use -Rendered"):
		quit(1)
		return
	seed(472391)
	Motion.preview.animations = true
	root.size = Vector2i(1920,1080)
	root.content_scale_size = root.size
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
	state.active = 0
	state.phase = "resolve"
	for stack in state.board.stacks: stack.clear()
	for seat in 2:
		state.board.stacks[3+seat].append({"action":"Shop","seat":seat,"at":3+seat})
	screen.render()
	await process_frame
	check(screen.rules.reveal(3),"Reveal Shop")
	screen.render()
	await create_timer(2.).timeout
	var shop = screen.merchant
	check(shop.can_finish(screen),"Shop settled")
	var tray: MeshInstance3D = shop.group.get_node("MerchantTray")
	var span := tray.mesh.get_aabb().size
	var scale := Vector3(span.x / CASE_SIZE.x,span.x / CASE_SIZE.x,span.z / CASE_SIZE.y)
	var center := Vector3(tray.position.x,shop.well_height,tray.position.z)
	print("Merchant case transform ",center," scale ",scale)
	var camera: Transform3D = screen.table.cam.global_transform
	paused = true
	# Removing only the surface leaves its contact-shadow child visible.
	tray.mesh = null
	var variants := ["F","G"] if OS.get_environment("OASIS_CASE_PAIR") == "1" else ["D","E","F","G"]
	var inspect := "--inspect" in OS.get_cmdline_user_args()
	if inspect: variants = ["G"]
	for variant in variants:
		var stem := ProjectSettings.globalize_path("res://../.playtest/case-"+str(variant))
		var document := GLTFDocument.new()
		var data := GLTFState.new()
		if not check(document.append_from_file(stem+".glb",data)==OK,"Load "+stem): continue
		var scene := document.generate_scene(data) as Node3D
		if not check(is_instance_valid(scene),"Instantiate "+stem): continue
		var holder := Node3D.new()
		shop.group.add_child(holder)
		holder.position = center
		holder.scale = scale
		holder.add_child(scene)
		_clearance(holder,variant,variant==variants[0])
		for i in 7: await RenderingServer.frame_post_draw
		check(screen.table.cam.global_transform == camera,"Camera fixed")
		var image := root.get_texture().get_image()
		if not inspect: check(image.save_png(stem+"-game.png")==OK,"Saved "+stem)
		if variant=="G":
			preload("res://tests/merchant_case_materials.gd").apply(holder)
			for i in 12: await RenderingServer.frame_post_draw
			check(screen.table.cam.global_transform == camera,"Material camera fixed")
			if inspect:
				root.title = "Merchant case G   |   F6 Lighting   |   Merchant case preview"
				tuning.process_mode = Node.PROCESS_MODE_ALWAYS
				for i in tuning.pages.get_tab_count():
					if tuning.pages.get_tab_title(i)=="Lighting": tuning.pages.current_tab=i
				var key := InputEventKey.new()
				key.keycode = KEY_F6
				key.pressed = true
				root.push_input(key)
				await process_frame
				check(tuning.is_open(),"Preview F6 available")
				if "--smoke" in OS.get_cmdline_user_args():
					var value: float = tuning.lighting.light_case_value
					tuning._sliders.light_case_value.value = .35 if value > .5 else 1.5
					for i in 6: await RenderingServer.frame_post_draw
					var after := root.get_texture().get_image()
					var at := Vector2i(1300,181)
					check(after.get_pixelv(at)!=image.get_pixelv(at),"Live velvet response")
					tuning._sliders.light_case_value.value = value
				if "--smoke" not in OS.get_cmdline_user_args(): return
				break
			image = root.get_texture().get_image()
			check(image.save_png(stem+"-textured.png")==OK,"Saved textured G")
		holder.free()
	paused = false
	app.queue_free()
	for i in 5: await process_frame
	if not failures: print("PASS: merchant case previews")
	quit(failures)

func _measure_face(card: MeshInstance3D, slot: int) -> void:
	var cam: Camera3D = screen.table.cam
	var xf := card.global_transform
	var center := xf * Vector3(0,FACE_LEVEL,0)
	var half_x := xf.basis.x * CardShape.SIZE.x * .5
	var half_z := xf.basis.z * CardShape.SIZE.y * .5
	var w := cam.unproject_position(center-half_x).distance_to(cam.unproject_position(center+half_x))
	var h := cam.unproject_position(center-half_z).distance_to(cam.unproject_position(center+half_z))
	print("Face ",slot," pixels ",Vector2(w,h)," projected H/W ",h/w," physical H/W ",half_z.length()/half_x.length())

func _clearance(holder: Node3D, variant: String, log_layout: bool) -> void:
	var footprints: Array[Rect2] = []
	var shop = screen.merchant
	for stack in shop.stacks:
		var bottom: MeshInstance3D = stack[0]
		var transform := holder.global_transform.affine_inverse()*bottom.global_transform
		var p := Vector2(transform.origin.x,transform.origin.z)*100.
		var size := Vector2(transform.basis.x.length(),transform.basis.z.length())*CardShape.SIZE*100.
		var print_rect := Rect2(p-size*.5,size)
		footprints.append(print_rect)
		if log_layout:
			print("Slot ",footprints.size()," center ",p," dimensions ",size)
			_measure_face(stack[-1],footprints.size())
		check(Rect2(-404,-198*DEPTH_FACTOR,808,396*DEPTH_FACTOR).encloses(print_rect),"Print inside case")
	check(footprints.size()==9,"All nine stacks present")
	# Flag candidate rail intrusions, ignoring bevels within the clipped
	# card corners. These vertex samples are a screening test, not a physics test.
	var touched := {}
	var to_local := holder.global_transform.affine_inverse()
	var sockets: Array[Transform3D] = []
	for socket: Node3D in shop.group.find_children("Inlay*","Node3D",false,false):
		sockets.append(socket.global_transform.affine_inverse())
		if log_layout: print("Inlay ",socket.name," anchor ",holder.to_local(socket.global_position)*100.)
	check(sockets.size()==6,"Every cost bezel present")
	var obstructed := {}
	var bounds := AABB()
	for item: MeshInstance3D in holder.find_children("*","MeshInstance3D",true,false):
		var xf := to_local*item.global_transform
		var box := xf*item.mesh.get_aabb()
		bounds = bounds.merge(box)
		if box.end.y>.0002:
			for inverse in sockets:
				if _socket_hits(item,inverse*item.global_transform):
					obstructed[item.name]=true
					break
		for surface in item.mesh.get_surface_count():
			var points: PackedVector3Array = item.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for p in points:
				var q: Vector3 = (xf*p)*100.
				if q.y<=.2: continue
				for rect in footprints:
					var dist := (Vector2(q.x,q.z)-rect.get_center()).abs() - rect.size*.5 + Vector2.ONE*5.5
					if dist.max(Vector2.ZERO).length()<5.25:
						touched[item.name]=true
	print(variant," price bezel overlap candidates ",obstructed.keys().slice(0,16))
	print(variant," dimensions ",bounds.size," projected rail overlap candidates ",touched.keys().slice(0,16))
	check(touched.is_empty() and obstructed.is_empty(),"Unobstructed stock and prices "+variant)
	check(absf(bounds.size.x-CASE_SIZE.x)<.12 and absf(bounds.size.z-CASE_SIZE.y)<.12,"Case unit scale and orientation")

# In each price setting’s coordinate frame, test projected triangles against
# the outer bronze rim. A long rail can span the disc with no vertices inside.
func _socket_hits(item: MeshInstance3D, relative: Transform3D) -> bool:
	var box := relative*item.mesh.get_aabb()
	var radius := 1.18
	if box.position.x>radius or box.end.x < -radius or box.position.z>radius or box.end.z < -radius: return false
	var triangles := item.mesh.get_faces()
	for i in range(0,triangles.size(),3):
		var a := relative*triangles[i]
		var b := relative*triangles[i+1]
		var c := relative*triangles[i+2]
		if maxf(a.y,maxf(b.y,c.y))<.01: continue
		var v := PackedVector2Array([Vector2(a.x,a.z), Vector2(b.x,b.z), Vector2(c.x,c.z)])
		if absf((v[1]-v[0]).cross(v[2]-v[0]))>.00001 and Geometry2D.is_point_in_polygon(Vector2.ZERO,v): return true
		for j in 3:
			var end := v[(j+1)%3]
			if v[j].length()<radius or (v[j]!=end and Geometry2D.get_closest_point_to_segment(Vector2.ZERO,v[j],end).length()<radius):
				return true
	return false
