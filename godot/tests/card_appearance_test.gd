extends SceneTree

# Run through Godot with --headless --path . -s res://tests/card_appearance_test.gd.
const Shape = preload("res://card_shape.gd")
const Table = preload("res://table.tscn")
const Rules = preload("res://shop_rules.gd")

var failures := 0
var checked := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func check_all_cards(root_node: Node, shared_mesh: ArrayMesh) -> void:
	for node in root_node.find_children("*","MeshInstance3D",true,false):
		if node.mesh != shared_mesh: continue
		checked += 1
		check(node.global_basis.get_scale().is_equal_approx(Vector3.ONE),"Mismatched physical card size")
		check(node.get_child_count()==0,"UI or extra geometry attached to a printed card")

func run() -> void:
	var table = Table.instantiate()
	root.add_child(table)
	var rules := Rules.new()
	rules.setup(false,false,42)
	var snapshot := rules.snapshot()
	snapshot.legal_buys = {snapshot.offers[0].id: true}
	snapshot.offers[0].side = true
	snapshot.players[0].bought = ["Slinger","Slinger","Fencer"]
	snapshot.players[0].deck = ["Scholar"]
	snapshot.players[0].caravan = {"Moisture Harvester":5}
	snapshot.discard = ["Ambusher","Slinger"]
	table.show_state(snapshot)
	var sun: DirectionalLight3D = table.get_node("Sun")
	check(sun.shadow_enabled,"Table sunlight must cast shadows")
	for seat in 2:
		var bank_position: Vector3 = table._owner_pos(seat,"water")
		var depth: float = -table.cam.to_local(bank_position).z
		check(depth < sun.directional_shadow_max_distance,"Seat outside the camera's shadow range")
	var mesh: ArrayMesh = table.card_mesh
	var half := Shape.SIZE*.5
	var radius := Shape.SIZE.x*Shape.CORNER_FRACTION
	var bounds := mesh.get_aabb()
	check(is_equal_approx(bounds.size.x,Shape.SIZE.x) and is_equal_approx(bounds.size.z,Shape.SIZE.y),"Incorrect card footprint")
	check(mesh.get_surface_count()==3,"Expected separate front, reverse and cut-edge surfaces")
	for surface in mesh.get_surface_count():
		var arcs := 0
		var vertices: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for point in vertices:
			var inset := Vector2(absf(point.x),absf(point.z)) - (half-Vector2.ONE*radius)
			check(inset.max(Vector2.ZERO).length() <= radius+.0001,"Square corner escaped the silhouette")
			if inset.x > .001 and inset.y > .001: arcs += 1
		check(arcs>=16,"Missing curved contour on card surface")
	var offer = snapshot.offers[0]
	var card: MeshInstance3D = table.faces[offer.id]
	check(card.mesh==mesh,"Market card bypassed the shared geometry")
	var fallback: MeshInstance3D = table._card(table.market,"unpainted-test-entry",Vector3.ZERO)
	check(fallback.get_surface_override_material(0).get_shader_parameter("print_art")==fallback.get_surface_override_material(1).get_shader_parameter("print_art"),"Missing art created a replacement UI face")
	var print_shader: String = card.get_surface_override_material(0).shader.code
	check(not "unshaded" in print_shader and not "shadows_disabled" in print_shader,"Print must use the table lighting and shadows")
	check(mesh.surface_get_arrays(0)[Mesh.ARRAY_TANGENT].size()>0,"Paper grain needs a face tangent")
	check(bounds.size.y>=.025 and bounds.size.y<=.027,"Stock should have a thin, physical cut edge")
	var pixel: Vector2 = table.cam.unproject_position(card.position)
	var world_anchor: Vector3 = table._project(pixel,table.REST)
	table._zoom_at(pixel,pixel,2.4)
	check(table.cam.unproject_position(world_anchor).distance_to(pixel)<.01,"Zoom shifted the point being read")
	check(table.cam.fov<table.overview_fov,"Camera lens failed to zoom")
	table._reset_zoom()
	check(table.cam.position==table.overview_position and table.zoom_level==1,"Overview reset failed")
	check_all_cards(table,mesh)
	var mouse_pos: Vector2 = table.cam.unproject_position(card.global_position)
	table._start_hold(card,mouse_pos,offer.id)
	table.mouse = mouse_pos+Vector2(81,26)
	table._process(.12)
	check(card.global_basis.get_scale().is_equal_approx(Vector3.ONE),"Pickup changed physical size")
	table._cancel()
	var flight := table.create_tween()
	table._fly(flight,card,Vector3(0,1,0),.18,.27)
	await create_timer(.09).timeout
	check(card.global_basis.get_scale().is_equal_approx(Vector3.ONE),"Flight changed physical size")
	await flight.finished
	table._fan_open(0,"bought")
	check_all_cards(table,mesh)
	table._close_fan(true)
	await create_timer(.24).timeout
	rules.setup(true,false,42)
	snapshot = rules.snapshot()
	snapshot.players[0].roster = {"Offense":{"Slinger":1},"Defense":{"Fencer":1}}
	table.show_state(snapshot)
	check_all_cards(table,mesh)
	check(checked>100,"Not enough stock and market sheets exercised")
	print("Checked %d physical card instances across Standard and Raid; %d failures." % [checked,failures])
	table.queue_free()
	await process_frame
	quit(1 if failures else 0)
