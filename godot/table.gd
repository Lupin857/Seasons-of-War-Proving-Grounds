extends "res://table_pieces.gd"

const GameMotion = preload("res://game_motion.gd")
const Feel = preload("res://map/feel.gd")

signal fan_visibility_changed(open: bool)
signal order_changed
signal inspect_offer(id: String)
signal buy_offer(id: String)
signal sell_card(card_name: String)
signal inspect_owned(card_name: String)
signal transfer_card(card_name: String, role: String)
signal inspect_pile(seat: int, pile: String)

const RUG_SIZE: = Vector2(16.45, 5.27)
const RAIL_SIZE: = Vector2(12.12, 2.02)
const CARAVAN_PITCH: = 1.38
const TABLE_TOP: = 0.073
const RUG_HOME_X: = -2.82
const SAND_TOP: = -0.015
const REST: = 0.109
const GOLD: = Color("#d2b071")

@onready var cam: Camera3D = $Camera
var _projected_faces := {}
var _projection_view := Transform3D.IDENTITY
var _projection_lens := Projection()
var _projection_size := Vector2.ZERO
var overview_position: = Vector3.ZERO
var overview_fov: = 40.0
var zoom_level: = 1.0
var fingers: Dictionary = {}
var pinching: = false
var rug: = MeshInstance3D.new()
var rug_binding: MeshInstance3D
var slot_meshes: Dictionary = {}
var market: = Node3D.new()
var stock: = Node3D.new()
var furniture: = Node3D.new()
var state: = {}
var faces: = {}
var picks: = []
var card_targets: Array[Dictionary] = []
var modal_blocks_table: = false
var coin_heaps: = {}
var stock_nodes: = {}
var phase_seats: Array[Dictionary] = []
var seat_fold_materials: = {}
var seat_fold: = 0.0
var shoes: = []
var supply_bases: = []
var discard_group: Node3D
var surface_mat: ShaderMaterial
var held: Node3D
var held_id: = ""
var start_mouse: = Vector2.ZERO
var mouse: = Vector2.ZERO
var anchor: = Vector3.ZERO
var home: = Vector3.ZERO
const PRESS_LIFT: = 0.24
const DRAG_THRESHOLD: = 9.0
var lift: = 0.0
var dragged: = false
var hover_point: = Vector2.INF
var hovered_card: Node3D
var pickup_orientation: = Quaternion.IDENTITY
var pickup_scale: = Vector3.ONE
var pickup_blend: = 0.0
var tray_lift_seconds := -1.0
var tray_lift_elapsed := 0.0
var lean: = Vector2.ZERO
var last_pointer: = Vector2.ZERO
var interaction_enabled: = true
var busy: = false
var epoch: = 0
var pending_id: = ""
var opening_tween: Tween
var contact_sound: = AudioStreamPlayer.new()
var drop_outline: = Node3D.new()
var contacts: = preload("res://table_contacts.gd").new()
@onready var sun: DirectionalLight3D = $Sun

var map_view: = false
var sand_surface: MeshInstance3D
var map_drag_card: MeshInstance3D
var map_drag_clearance := 0.0
var map_drag_target := Vector2.INF
var _map_hand_height := 0.0
var _map_drag_rest := Transform3D.IDENTITY
var _drag_offset := Vector2.ZERO
var web_document
var web_window
var web_move_callback
var web_cancel_callback
var web_release_callback

func _ready() -> void :
	add_child(contact_sound)

	var elevation: = deg_to_rad(90.0 - 22.45)
	overview_position = Vector3(0, REST + 39.47 * sin(elevation), 39.47 * cos(elevation))
	cam.rotation.x = - elevation
	rug.position = Vector3(RUG_HOME_X, TABLE_TOP, - 0.21)
	_fit_camera()
	get_viewport().size_changed.connect(_fit_camera)
	get_window().mouse_exited.connect(_pointer_left_table)
	_connect_web_pointer()
	add_child(drop_outline)
	add_child(contacts)
	add_child(furniture)
	add_child(rug)
	add_child(market)
	add_child(stock)
	var sand: = _material("#bec0cf", "bazaar-sand")
	sand_surface = _plane(furniture, Vector3(0, SAND_TOP, 0), Vector2(24, 15), sand)
	surface_mat = _rug_material()
	var binding: = _material("#583428")
	rug_binding = _box(rug, Vector3(0, - 0.046, 0), Vector3(RUG_SIZE.x - 0.008, 0.085, RUG_SIZE.y - 0.008), binding)
	_rug_at(1.0)
	apply_visual_tuning(tuning)

func _connect_web_pointer() -> void :
	if not OS.has_feature("web"): return
	web_document = JavaScriptBridge.get_interface("document")
	web_window = JavaScriptBridge.get_interface("window")
	if web_document == null or web_window == null: return


	web_move_callback = JavaScriptBridge.create_callback( func(args):
		if not map_view and is_instance_valid(held) and touch_index < 0 and not args.is_empty():
			if not (int(args[0].buttons) & 1): _cancel())
	web_cancel_callback = JavaScriptBridge.create_callback( func(_args):
		_leave_table()
		if is_instance_valid(held): _cancel())
	web_release_callback = JavaScriptBridge.create_callback( func(args):
		if not map_view and is_instance_valid(held) and touch_index < 0 and not args.is_empty() and int(args[0].button) == 0:
			var target = args[0].target
			if target == null or str(target.tagName) != "CANVAS": _cancel())
	web_document.addEventListener("mousemove", web_move_callback, true)
	web_document.addEventListener("mouseup", web_release_callback, true)
	web_document.addEventListener("pointercancel", web_cancel_callback, true)
	web_window.addEventListener("blur", web_cancel_callback, true)

func apply_visual_tuning(values: Dictionary) -> void:
	tuning = Tuning.clean(values)
	sun.light_energy = tuning.sun_energy
	sun.rotation_degrees = Vector3(-tuning.sun_angle,tuning.sun_direction,0.0)
	sun.light_color = Color.WHITE.lerp(Color("#ffd4a4"),tuning.sun_warmth)
	sun.shadow_opacity = tuning.shadow_opacity
	sun.shadow_normal_bias = tuning.shadow_bias
	$WorldEnvironment.environment.ambient_light_energy = tuning.ambient
	contacts.set_style(tuning.contact,tuning.contact_softness)
	if is_instance_valid(hovered_card):
		_raise_hover(hovered_card,.12)

func _rug_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://rug_cloth.gdshader")
	mat.set_shader_parameter("cloth_art",preload("res://art/bazaar-rug-source.png"))
	mat.set_shader_parameter("cloth_normal",preload("res://art/bazaar-rug-normal.png"))
	return mat

func _fit_camera() -> void:
	var sz := get_viewport().get_visible_rect().size
	# Fit the entire cloth on narrower windows, while reserving space above both seats.
	overview_fov = rad_to_deg(2.0 * atan(maxf(9.525,15.24 / maxf(0.1,sz.aspect())) / (2.0*39.47)))
	_reset_zoom()

func _reset_zoom() -> void:
	zoom_level = 1.0
	cam.position = overview_position
	cam.rotation.x = -atan2(overview_position.y - REST, overview_position.z)
	cam.fov = overview_fov

func set_map_camera(angle: float, height: float, board_scale := 1.0) -> void:
	# Orbit around the table centre. Compensate distance with the lens so
	# changing height changes perspective without cropping either seat.
	var tilt := deg_to_rad(angle)
	var rise := (overview_position.y - REST) * height
	var distance := rise / cos(tilt)
	cam.position = Vector3(0, REST + rise, rise * tan(tilt))
	cam.rotation.x = tilt - PI * 0.5
	var baseline := overview_position.distance_to(Vector3.UP * REST)
	# At overhead angles the three rows and both mats lose foreshortening.
	# Widen the view to keep them clear without squeezing the card meshes.
	var half_span := maxf(tan(deg_to_rad(overview_fov) * 0.5) * baseline, 5.12 * cos(tilt))
	cam.fov = rad_to_deg(2.0 * atan(half_span / (distance * board_scale)))

func _zoom_at(from_pixel: Vector2, to_pixel: Vector2, factor: float) -> void:
	var world_anchor := _project(from_pixel,REST)
	zoom_level = clampf(zoom_level*factor,1.0,5.0)
	if zoom_level<=1.001:
		_reset_zoom()
		return
	cam.fov = rad_to_deg(2.0*atan(tan(deg_to_rad(overview_fov)*.5)/zoom_level))
	cam.position += world_anchor-_project(to_pixel,REST)
	if is_instance_valid(held): _update_hold()

func _camera_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var step: float = event.factor if event.factor>0 else 1.0
			var factor := pow(1.22,step*(1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1))
			_zoom_at(event.position,event.position,factor)
			return true
		if event.button_index==MOUSE_BUTTON_MIDDLE:
			_reset_zoom()
			return true
	if event is InputEventMagnifyGesture and not pinching:
		_zoom_at(event.position,event.position,event.factor)
		return true
	if event is InputEventKey and event.pressed and event.keycode in [KEY_0,KEY_HOME]:
		_reset_zoom()
		return true
	return false

# The browser export supplies individual fingers even where the OS doesn't
# provide a magnify gesture. The midpoint can move as the fingers spread.
func _pinch_input(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		if event.pressed and not fingers.is_empty():
			fingers[event.index] = event.position
			if fingers.size()==2:
				if is_instance_valid(held): _cancel()
				pinching = true
				return true
		elif not event.pressed:
			fingers.erase(event.index)
			var consumed := pinching
			if fingers.is_empty(): pinching = false
			return consumed
	if event is InputEventScreenDrag and fingers.has(event.index):
		if pinching and fingers.size()==2:
			var old: Array = fingers.values()
			fingers[event.index] = event.position
			var next: Array = fingers.values()
			var previous_distance: float = old[0].distance_to(old[1])
			var distance: float = next[0].distance_to(next[1])
			if previous_distance>1:
				_zoom_at((old[0]+old[1])*.5,(next[0]+next[1])*.5,distance/previous_distance)
			return true
		fingers[event.index] = event.position
		return pinching
	return false

# Map the woven face continuously from the flat part around the advancing roll.
func _rug_at(progress: float) -> void:
	rug_binding.visible = progress >= 0.999
	if progress >= 0.999:
		var flat := PlaneMesh.new()
		flat.size = RUG_SIZE
		rug.mesh = flat
		rug.position.y = TABLE_TOP
		rug.material_override = surface_mat
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var released := RUG_SIZE.x * progress
	var radius := 0.03 + 0.32 * sqrt(1.0-progress)
	var sections: Array[float] = [0.0, released]
	for i in range(1, 45):
		sections.append(lerpf(released, RUG_SIZE.x, i / 44.0))
	for i in range(sections.size()-1):
		# Match PlaneMesh's clockwise front faces so the printed side takes the same light.
		for v in [[i,0],[i+1,0],[i,1],[i+1,0],[i+1,1],[i,1]]:
			var s: float = sections[v[0]]
			var roll_angle := maxf(0.0,s-released) / radius
			var r := radius * maxf(0.42, 1.0 - roll_angle * 0.009)
			var x := minf(s,released) + r*sin(roll_angle)
			var y := radius*(1-cos(roll_angle)) if s > released else 0.0
			st.set_uv(Vector2(s/RUG_SIZE.x, float(v[1])))
			st.set_normal(Vector3(-sin(roll_angle),cos(roll_angle),0))
			st.set_tangent(Plane(cos(roll_angle),sin(roll_angle),0,-1.0))
			st.add_vertex(Vector3(x-RUG_SIZE.x/2,y,(v[1]-0.5)*RUG_SIZE.y))
	rug.mesh = st.commit()
	rug.position.y = TABLE_TOP
	rug.material_override = surface_mat

func _clear_children(node: Node3D) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func _anchor_for(offer: Dictionary) -> Vector3:
	var supplied: bool = offer.get("source","") == "supply"
	var x := -6.575 if supplied else -3.47+int(offer.get("slot",0))*1.942
	var y := REST+4*CARD_THICKNESS if supplied else REST
	return Vector3(x, y, -1.372 if int(offer.get("row",0))==0 else .843)

func _offer_pose(offer: Dictionary) -> Transform3D:
	var yaw := PI/2 if offer.get("side",false) else 0.0
	return Transform3D(Basis(Vector3.UP,yaw),_anchor_for(offer))

func _shoe_pos(row: int) -> Vector3:
	return Vector3(-5.14,REST+.18,-1.372 if row==0 else .843)

func _side(seat: int) -> float:
	return 1.0 if seat == int(state.get("view_seat",0)) else -1.0

func _owner_pos(seat: int, role: String) -> Vector3:
	var wide_row: bool = state.get("raid",false) or state.get("miracles",false)
	var x: float = {"caravan":-4.90,"attack":2.21,"defense":3.70,"deck":2.21,"bought":3.70,"miracles":5.19,"water":5.25}.get(role,3.7)
	if wide_row:
		x -= .745
		if role == "water" or (role == "deck" and state.get("raid",false)):
			x += 1.49 if role=="water" else 2.98
	var height := SAND_TOP+CARD_THICKNESS*.5+.006 if role=="caravan" else .05
	return Vector3(x,height,3.82 if _side(seat)>0 else -4.265)

func _discard_pos() -> Vector3:
	return Vector3(6.49,REST,-.48)

func _discard_size() -> Vector2:
	return Vector2(FACE_SIZE.y,FACE_SIZE.x)

func hud_anchor() -> Vector2:
	return cam.unproject_position(Vector3(6.49,REST,.74))

func score_anchor() -> Vector2:
	return cam.unproject_position(Vector3(6.49,REST,-1.75))

func _tag(parent: Node3D, words: String, pos: Vector3, size: float, tint: Color) -> void:
	var label := _print(parent,words,pos+Vector3.UP*.008,size,tint)
	label.font_size = 64
	label.pixel_size = size / 64.0
	var font := label.font
	var lines := words.split("\n")
	var width := 0.0
	for line in lines:
		width = maxf(width,font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,64).x*label.pixel_size)
	var height := size*1.38*lines.size()
	_box(parent,pos,Vector3(width+.11,.008,height+.02),_material("#30241d"))

func _purse_badge(parent: Node3D, pos: Vector3, amount: int, income: int) -> void:
	var center := pos+Vector3(0,.02,.29)
	var width := .73+maxi(0,str(amount).length()-1)*.085
	_box(parent,center,Vector3(width,.015,.30),_material("#2a2924"))
	_box(parent,center+Vector3.UP*.012,Vector3(width-.037,.012,.262),_material("#e8dfc6"))
	_disc(parent,center+Vector3(-width*.5+.12,.024,0),.095)
	_print(parent,str(amount),center+Vector3(-.023,.036,0),.205,Color("#211f1a"))
	_print(parent,"+%d" % income,center+Vector3(.181,.036,0),.143,Color("#544e42"))

func _make_market() -> void:
	shoes.clear()
	supply_bases.clear()
	for row in 2:
		var origin := _shoe_pos(row)
		var count := int(state.get("deck_counts",[0,0])[row])
		if count>0:
			var deck := _slab(market,Vector3(origin.x,REST,origin.z),mini(6,count-1),"oasis-back")
			shoes.append(deck)
		var label := "Units" if row==0 else "Support & gear"
		_tag(market,"%s    %d" % [label,count],Vector3(origin.x,TABLE_TOP+.018,origin.z+1.026),.142,GOLD)
		_tag(market,"Always",Vector3(-6.575,TABLE_TOP+.018,origin.z+1.026),.142,GOLD)
	for offer in state.get("offers",[]):
		var id := str(offer.id)
		var pose := _offer_pose(offer)
		var target := pose.origin
		if offer.get("source","")=="supply":
			supply_bases.append(_slab(market,Vector3(target.x,REST,target.z),3,str(offer.name)))
		var card := _card(market,str(offer.name),target)
		card.transform = pose
		faces[id] = card
		card_targets.append({"node":card,"id":id,"name":"","seat":-1})
		card.set_meta("offer_rest",card.global_transform)
		card.set_meta("table_surface",true)
	discard_group = Node3D.new()
	market.add_child(discard_group)
	var discard: Array = state.get("discard",[])
	var dest := _discard_pos()
	if not discard.is_empty():
		var group := _slab(discard_group,dest,mini(discard.size()-1,5),str(discard.back()),discard.slice(maxi(0,discard.size()-4),discard.size()-1))
		group.rotation.y = PI/2
	else:
		_outline(discard_group,dest,_discard_size(),true,"#75634a")
	_print(discard_group,"Discard",dest+Vector3(0,.005,-.79),.175,Color("#36281c"))
	picks.append({"pos":dest,"size":_discard_size(),"seat":-1,"pile":"discard"})

# Rounded dashes use one shared mesh per outline, including empty Caravan slots.
func _outline(parent: Node3D, pos: Vector3, size: Vector2, dashed: bool, tint: String) -> void:
	var cache_key := str(size)+str(dashed)
	if not slot_meshes.has(cache_key):
		var curve := Curve2D.new()
		var half := size*.5
		var radius := .075
		var center := half-Vector2.ONE*radius
		var corners := [Vector2(center.x,-center.y),center,Vector2(-center.x,center.y),-center]
		for i in 4:
			for j in 7:
				curve.add_point(corners[i]+Vector2.from_angle((i-1+j/6.0)*PI*.5)*radius)
		curve.add_point(curve.get_point_position(0))
		curve.bake_interval = .016
		var length := curve.get_baked_length()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var steps := ceili(length/.085) if dashed else ceili(length/.035)
		var thickness := .012 if dashed else .007
		for k in steps:
			var a := curve.sample_baked(k*length/steps)
			var b := curve.sample_baked((k+(.56 if dashed else 1.0))*length/steps)
			var offset := (b-a).orthogonal().normalized()*thickness
			for v in [a-offset,a+offset,b-offset,b-offset,a+offset,b+offset]:
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(v.x,0,v.y))
		slot_meshes[cache_key] = st.commit()
	var node := MeshInstance3D.new()
	node.mesh = slot_meshes[cache_key]
	var mat := _material(tint)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	node.position = pos

func _empty_slot(parent: Node3D, pos: Vector3, shrink: float) -> void:
	_outline(parent,pos,FACE_SIZE*shrink,true,"#80694e")

func _pile_cards(player: Dictionary, role: String) -> Array:
	if role == "miracles": return player.get("miracles",[]).duplicate()
	if role in ["bought","deck"]:
		var contents: Array = player.get(role,[]).duplicate()
		if state.get("raid",false):
			for role_name in ["Offense","Defense"]:
				for member in player.roster[role_name]:
					while contents.has(member): contents.erase(member)
			if role=="deck":
				for recent in player.get("bought",[]):
					if not player.roster.Offense.has(recent) and not player.roster.Defense.has(recent): contents.append(recent)
		return contents
	var pile: Dictionary = player.caravan if role=="caravan" else player.roster["Offense" if role=="attack" else "Defense"]
	var ordered := []
	for card_name in pile:
		for i in maxi(0,int(pile[card_name])):
			ordered.append(str(card_name))
	for recent in player.get("bought",[]):
		if ordered.has(recent):
			ordered.erase(recent)
			ordered.append(recent)
	return ordered

func _caravan_slots(p: Dictionary) -> Array:
	var slots := []
	for n in p.caravan:
		if n!="Moisture Harvester": slots.append(n)
	for k in int(p.caravan.get("Moisture Harvester",0)): slots.append("Moisture Harvester")
	return slots

func _seat_card_pos(seat: int, role: String, p: Dictionary, card_name: String) -> Vector3:
	var pos := _owner_pos(seat,role)
	if role != "caravan": return pos+Vector3.UP*.105
	pos.x += maxi(0,_caravan_slots(p).rfind(card_name))*CARAVAN_PITCH
	var copies := 1 if card_name=="Moisture Harvester" else maxi(1,int(p.caravan.get(card_name,1)))
	pos.y += (copies-1)*CARD_THICKNESS
	return pos

func _make_caravan(seat: int, p: Dictionary) -> void:
	var slots := _caravan_slots(p)
	var first := _owner_pos(seat,"caravan")
	for k in maxi(5,slots.size()):
		var pos := first+Vector3(k*CARAVAN_PITCH,0,0)
		var hit := {"pos":pos,"size":FACE_SIZE,"seat":seat,"pile":"caravan"}
		if k<slots.size():
			var title: String = slots[k]
			var copies := 1 if title=="Moisture Harvester" else int(p.caravan[title])
			if copies>1: _track_phase_seat(_slab(stock,pos,copies-2,title),seat)
			var top := _card(stock,title,pos+Vector3.UP*(copies-1)*CARD_THICKNESS)
			_track_phase_seat(top,seat)
			top.set_meta("home",top.position)
			top.set_meta("rest_rot",top.global_rotation)
			top.set_meta("table_surface",true)
			hit.merge({"node":top,"name":title})
			card_targets.append({"node":top,"id":"","name":title,"seat":seat})
		else: _empty_slot(stock,Vector3(pos.x,SAND_TOP+.003,pos.z),1)
		picks.append(hit)

func _track_phase_seat(node: Node3D, seat: int) -> void:
	if state.get("phase","shop")=="shop": return
	phase_seats.append({"node":node,"home":node.position,"near":_side(seat)>0})
	node.set_meta("phase_seat",true)
	var cards := [node] if node is MeshInstance3D else node.get_children()
	for card in cards:
		if not card is MeshInstance3D: continue
		for surface in card.mesh.get_surface_count():
			var original: Material=card.get_surface_override_material(surface)
			if not seat_fold_materials.has(original):
				if original is ShaderMaterial:
					seat_fold_materials[original]=CardStock.phase_material(original).duplicate()
				else:
					var rim:=ShaderMaterial.new()
					rim.shader=preload("res://caravan_rim.gdshader")
					seat_fold_materials[original]=rim
			card.set_surface_override_material(surface,seat_fold_materials[original])

func set_caravan_fold(amount: float) -> void:
	seat_fold=clampf(amount,0,1)
	var cut_depth := FACE_SIZE.y-FACE_SIZE.x*preload("res://table_card_metrics.gd").CROP_RATIO
	for seat in phase_seats:
		# Far cards keep their upper edge. Near cards carry the window down
		# so its printed tab finishes at the original lower edge.
		seat.node.position=seat.home+Vector3.BACK*(cut_depth*seat_fold if seat.near else 0.0)
	for material in seat_fold_materials.values(): material.set_shader_parameter("caravan_fold",seat_fold)
	for entry in contacts.entries:
		if entry.caster.has_meta("phase_seat"):
			entry.shadow.material_override.set_shader_parameter("caravan_fold",seat_fold)
	contacts.update_contacts(rug,RUG_SIZE,sun)

func _make_owners() -> void:
	for i in state.get("players",[]).size():
		var p: Dictionary = state.players[i]
		var first := _owner_pos(i,"caravan")
		var label := "YOU" if _side(i)>0 else "ENEMY"
		var side := _print(stock,label,first+Vector3(-.837,0,0),.181,Color("#214780") if _side(i)>0 else Color("#843623"))
		side.rotation.y = PI/2
		_make_caravan(i,p)
		var roles := ["attack","defense","deck"] if state.get("raid",false) else ["deck","bought"]
		if state.get("miracles",false): roles.append("miracles")
		var phase := str(state.get("phase","shop"))
		if phase!="shop":
			roles=[]
			if state.get("raid",false):
				var active := "attack" if i==int(state.active_attacker) else "defense"
				roles=["defense" if active=="attack" else "attack"]
			if phase=="mobilize" and i!=int(state.view_seat): roles.append("secret")
		var divider_x := first.x+CARAVAN_PITCH*4+.85
		_box(stock,Vector3(divider_x,.028,first.z),Vector3(.018,.004,1.23),_material("#a78c64"))
		for role in roles:
			var pile := ["oasis-back"] if role=="secret" else _pile_cards(p,role)
			var pos := _owner_pos(i,"deck" if role=="secret" else role)
			if pile.is_empty(): _empty_slot(stock,pos,1)
			else:
				var title := "oasis-back" if role=="miracles" else str(pile.back())
				var cards_under := [] if role=="miracles" else pile.slice(maxi(0,pile.size()-4),pile.size()-1)
				var group := _slab(stock,pos,mini(4,pile.size()-1),title,cards_under)
				stock_nodes[str(i)+role] = group
				if role in ["attack","defense"]: _track_phase_seat(group,i)
			picks.append({"pos":pos,"size":FACE_SIZE,"seat":i,"pile":role})
			var caption: String = "Offense" if role=="attack" else str(role).capitalize()
			if role=="secret": caption="Secret deck"
			elif role=="bought": caption = "Bought this shop\n%d/4 buys left" % maxi(0,4-int(p.get("base_used",0)))
			elif role=="attack" or role=="defense": caption += "  %d/5" % p.roster["Offense" if role=="attack" else "Defense"].size()
			elif role=="miracles" or not pile.is_empty(): caption += " · %d" % pile.size()
			var distance := 1.15 if role=="bought" else 1.08
			_tag(stock,caption,pos+Vector3(0,.01,-_side(i)*distance),.132,GOLD if role=="bought" else Color("#f5e8d3"))
		var purse_pos := _owner_pos(i,"water")
		var amount := int(p.get("water",0))
		var coins := []
		for j in mini(6,amount):
			var offsets := [Vector2(-.21,-.1),Vector2(-.06,-.16),Vector2(.13,-.08),Vector2(-.14,.025),Vector2(0,.055),Vector2(.21,-.17)]
			var shift: Vector2 = offsets[j]
			coins.append(_disc(stock,purse_pos+Vector3(shift.x,j*.03,shift.y-.13),.17))
		coin_heaps[i] = coins
		_purse_badge(stock,purse_pos,amount,int(p.get("income",0)))

func show_state(next: Dictionary, opening: bool = false, on_opened := Callable()) -> void:
	epoch += 1
	if opening_tween and opening_tween.is_valid(): opening_tween.kill()
	busy = false
	held = null
	held_id = ""
	pending_id = ""
	_show_hover(null)
	state = next.duplicate(true)
	faces.clear()
	picks.clear()
	card_targets.clear()
	coin_heaps.clear()
	stock_nodes.clear()
	phase_seats.clear()
	seat_fold_materials.clear()
	seat_fold=0
	drop_outline.hide()
	_clear_children(market)
	_clear_children(stock)
	market.visible = true
	rug.visible = true
	rug.position.x = RUG_HOME_X
	_make_market()
	_make_owners()
	var casters: Array = shoes+supply_bases+stock_nodes.values()
	for offer in state.offers:
		if offer.get("source","")!="supply": casters.append(faces[offer.id])
	for pick in picks:
		if pick.has("node"): casters.append(pick.node)
	if not state.discard.is_empty() and discard_group.get_child_count()>0:
		casters.append(discard_group.get_child(0))
	contacts.set_casters(casters)
	_close_fan()
	if state.get("done",false) or state.get("phase","shop")!="shop":
		market.hide()
		rug.hide()
		contacts.update_contacts(rug,RUG_SIZE,sun)
	elif opening and not GameMotion.skip_visuals():
		_open_market(on_opened)
		return
	else: _rug_at(1.0)
	if on_opened.is_valid(): on_opened.call()

const ShopFan = preload("res://shop_fan.gd")
var fan_orders: Dictionary = {}
var fan_retracting := false
var fan: ShopFan
var fan_cards: Array = []
var fan_slots: Array[Vector3] = []
var fan_seat := -1
var fan_role := ""
var held_name := ""
var held_owner := -1
var base_rotation := Vector3.ZERO
var touch_index := -1
var inspector_open := false
var last_owned_source: Node3D
var last_owned_name := ""
var handoff_pose := Transform3D.IDENTITY
var handoff_pending := false

func _close_fan(animate: bool = false) -> void:
	if is_instance_valid(fan):
		fan_retracting = animate
		fan.closed.connect(func():
			fan_retracting=false
			fan_visibility_changed.emit(false),CONNECT_ONE_SHOT)
		fan.close(animate)
	fan = null
	fan_cards = []
	fan_slots = []
	fan_role = ""
	fan_seat = -1

func _fan_open(seat: int, role: String) -> void:
	if is_instance_valid(fan) or fan_retracting: return
	if zoom_level>1.0: _reset_zoom()
	var cards: Array = state.discard.duplicate() if role=="discard" else _pile_cards(state.players[seat],role)
	if state.get("raid",false) and role in ["attack","defense","deck"]:
		var titles := []
		for n in cards:
			if not titles.has(n): titles.append(n)
		cards = titles
	fan = ShopFan.new()
	add_child(fan)
	fan_seat = seat
	fan_role = role
	var key := "%d/%s" % [seat,role]
	var group: Node3D = discard_group if role=="discard" else stock_nodes.get(str(seat)+role)
	var origin := _discard_pos() if role=="discard" else _owner_pos(seat,role)
	var heading: String = {"bought":"Bought this shop","discard":"Discard pile","attack":"Offense pile","defense":"Defense pile","deck":"Deck","caravan":"Caravan"}.get(role,role)
	if seat>=0 and role!="bought":
		heading = ("Your " if seat==int(state.get("view_seat",0)) else "Rival’s ")+heading.to_lower()
	var empty_text := "No cards bought this shop yet." if role=="bought" else ("No cards in the discard pile." if role=="discard" else "This pile is empty.")
	fan.build(self,cards,fan_orders.get(key,[]),group,origin,heading,empty_text)
	fan_visibility_changed.emit(true)
	fan_cards = fan.cards
	fan_slots = fan.slots

func _fan_index(screen: Vector2) -> int:
	return fan.slot_at(screen) if is_instance_valid(fan) else -1

func _preview_fan(screen: Vector2) -> void:
	if is_instance_valid(fan) and fan_role in ["deck","bought"]: fan.rearrange(held,screen)

func _finish_fan_reorder(commit: bool) -> void:
	if not is_instance_valid(fan) or held_name=="": return
	fan.finish_reorder(held,commit)
	home = held.get_meta("home")
	base_rotation = held.get_meta("rest_rot")
	if commit and fan_role in ["deck","bought"]:
		fan_orders["%d/%s" % [fan_seat,fan_role]] = fan_cards.map(func(entry): return entry.name)
		order_changed.emit()

func inspection_source(offer_id: String, card_name: String) -> Dictionary:
	var node: Node3D = faces.get(offer_id)
	if node==null and card_name==last_owned_name and is_instance_valid(last_owned_source):
		node = last_owned_source
	if not is_instance_valid(node): return {}
	return {"node":node,"quad":_face_quad(node.global_transform),"rest_pose":_rest_pose(node)}

func _rest_pose(node: Node3D) -> Transform3D:
	if node.has_meta("offer_rest"): return node.get_meta("offer_rest")
	if node.has_meta("slot_pose"): return node.get_meta("slot_pose")
	var pose: = node.global_transform
	pose.origin = node.get_meta("home", pose.origin)
	if node.has_meta("rest_rot"):
		pose.basis = Basis.from_euler(node.get_meta("rest_rot"))
	return pose

func park_inspection_source(node: Node3D, pose: Transform3D) -> void:
	_show_hover(null)
	_stop_card_motion(node)
	node.hide()
	node.global_transform = pose

func restore_inspection_source(node: Node3D, pose: Transform3D) -> void:
	_show_hover(null)
	_stop_card_motion(node)
	node.global_transform = pose
	node.show()

func _face_quad(pose: Transform3D) -> PackedVector2Array:
	var quad := PackedVector2Array()
	for uv in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]:
		var xy: Vector2 = (uv-Vector2.ONE*.5)*FACE_SIZE
		quad.append(cam.unproject_position(pose*Vector3(xy.x,CARD_THICKNESS*.5,xy.y)))
	return quad

# Several wakes can need the same occluder. Cache geometry only, never a
# visibility decision. Check the actual pose and lens even within one frame.
func _cached_face_quad(card: MeshInstance3D, pose: Transform3D) -> PackedVector2Array:
	var view := cam.get_camera_transform()
	var lens := cam.get_camera_projection()
	var size := cam.get_viewport().get_visible_rect().size
	if view != _projection_view or lens != _projection_lens or size != _projection_size:
		_projected_faces.clear()
		_projection_view = view
		_projection_lens = lens
		_projection_size = size
	var id := card.get_instance_id()
	var entry: Dictionary = _projected_faces.get(id, {})
	if not entry.is_empty() and entry.pose == pose: return entry.quad
	# Short-lived inspector and animation nodes may disappear between redraws.
	if _projected_faces.size() >= 256: _projected_faces.clear()
	var quad := _face_quad(pose)
	_projected_faces[id] = {"pose":pose,"quad":quad}
	return quad

func _handoff_transform(screen: Vector2) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(-.13,0,.065)),_project(screen,REST+tuning.lift))

func inspection_handoff_quad(screen: Vector2) -> PackedVector2Array:
	return _face_quad(_handoff_transform(screen))

func inspector_drop_at(screen: Vector2) -> String:
	var pos := _project(screen,REST)
	for pick in picks:
		var offset := pos - Vector3(pick.pos)
		if absf(offset.x)>pick.size.x*.52 or absf(offset.z)>pick.size.y*.52: continue
		if pick.pile=="discard": return "discard"
		if pick.seat==int(state.turn) and pick.pile in ["attack","defense"]:
			return "Offense" if pick.pile=="attack" else "Defense"
	return "own" if _own_row_contains(pos) else ""

func inspection_targets(show_guides: bool, can_buy: bool, can_sell: bool) -> void :
	if map_view: return
	drop_outline.hide()
	if is_instance_valid(fan): fan.hide_targets()
	if not show_guides: return
	if can_sell:
		if is_instance_valid(fan): fan.show_targets(picks, held_owner, fan_role)
		_show_target(_discard_pos() + Vector3.UP * 0.32, _discard_size())
	elif can_buy:
		_show_target(Vector3(0.08, 0.09, _owner_pos(int(state.turn), "water").z), RAIL_SIZE)

func inspection_handoff(node: Node3D, screen: Vector2) -> void:
	if not is_instance_valid(node): return
	_stop_card_motion(node)
	handoff_pose = _handoff_transform(screen)
	handoff_pending = true
	if node in faces.values():
		node.global_transform = handoff_pose
		for id in faces:
			if faces[id]==node: pending_id=id
	node.show()

func _project(pos: Vector2, height: float) -> Vector3:
	var eye := cam.project_ray_origin(pos)
	var ray := cam.project_ray_normal(pos)
	return eye+ray*((height-eye.y)/ray.y)

func _card_under(node: Node3D, pos: Vector2, at_rest: bool = false) -> bool:
	return _card_hit_depth(node,pos,at_rest) < INF

func _card_hit_depth(node: Node3D, pos: Vector2, at_rest: bool = false) -> float:
	return _pose_hit_depth(_rest_pose(node) if at_rest else node.global_transform, pos)

func _pose_hit_depth(pose: Transform3D, pos: Vector2) -> float:
	return _ray_hit_depth(pose.affine_inverse(),cam.project_ray_origin(pos),cam.project_ray_normal(pos))

func _ray_hit_depth(inv: Transform3D, world_origin: Vector3, world_ray: Vector3) -> float:
	var origin := inv * world_origin
	var ray := inv.basis * world_ray
	if ray.y >= -.001: return INF
	var distance := (CARD_THICKNESS*.5-origin.y)/ray.y
	if distance < 0.0: return INF
	var hit := origin+ray*distance
	var corner := Vector2(absf(hit.x),absf(hit.z)) - (FACE_SIZE*.5 - Vector2.ONE*CARD_RADIUS)
	return distance if corner.max(Vector2.ZERO).length_squared() <= CARD_RADIUS*CARD_RADIUS else INF

func _pick_table_card(pos: Vector2, for_hover: bool = false) -> Dictionary:
	var closest := INF
	var picked := {}
	for target in card_targets:
		var card: Node3D = target.node
		if not is_instance_valid(card) or not card.is_visible_in_tree(): continue
		if for_hover and card.has_meta("returning_to_slot"): continue
		# Enter by the printed slot so the lift cannot move the entry target.
		# Once raised, the visible face is also part of the active card.
		var depth := _card_hit_depth(card,pos,for_hover and card!=hovered_card)
		if depth==INF and card==hovered_card:
			depth = _card_hit_depth(card,pos,true)
		if depth < closest:
			picked = target
			closest = depth
	return picked

func _show_target(center: Vector3, extent: Vector2) -> void:
	_clear_children(drop_outline)
	var gold := _material("#ffe19b")
	for signum in [-1,1]:
		_box(drop_outline,center+Vector3(signum*extent.x*.5,0,0),Vector3(.049,.016,extent.y),gold)
		_box(drop_outline,center+Vector3(0,0,signum*extent.y*.5),Vector3(extent.x,.016,.049),gold)
	drop_outline.show()

func _own_row_contains(pos: Vector3) -> bool:
	return absf(pos.x-.08)<=RAIL_SIZE.x*.5 and absf(pos.z-_owner_pos(int(state.turn),"water").z)<=RAIL_SIZE.y*.5

func _start_hold(node: Node3D, pos: Vector2, id: String, owned_name: String = "") -> void :
	var rest: = _rest_pose(node)
	base_rotation = rest.basis.orthonormalized().get_euler()
	if hovered_card == node:
		hovered_card = null
	else:
		_show_hover(null)
	_stop_card_motion(node)
	if is_instance_valid(fan): fan.stop_shift(node)
	handoff_pending = false

	held = node
	held_id = id
	held_name = owned_name
	home = rest.origin
	start_mouse = pos
	mouse = pos
	var plane: = Plane(node.global_basis.y.normalized(), node.to_global(Vector3.UP * CARD_THICKNESS * 0.5))
	var hit = plane.intersects_ray(cam.project_ray_origin(pos), cam.project_ray_normal(pos))
	anchor = node.to_local(hit) if hit != null else Vector3.ZERO
	last_pointer = pos
	lean = Vector2.ZERO
	lift = maxf(0.0, node.global_position.y - home.y)
	pickup_orientation = node.global_basis.orthonormalized().get_rotation_quaternion()
	pickup_scale = node.global_basis.get_scale()
	pickup_blend = 1.0
	dragged = false
	_update_hold()

func _press(pos: Vector2) -> bool:
	if fan_retracting: return true
	if busy or modal_blocks_table or not interaction_enabled or state.is_empty(): return false
	if is_instance_valid(fan):
		if not fan.ready_for_input: return true
		for i in range(fan_cards.size()-1,-1,-1):
			var entry: Dictionary = fan_cards[i]
			if entry.node.visible and _card_under(entry.node,pos):
				held_owner = fan_seat
				_start_hold(entry.node,pos,"",entry.name)
				return true
		_close_fan(true)
		return true
	var target := _pick_table_card(pos)
	if not target.is_empty():
		held_owner = target.seat
		_start_hold(target.node,pos,target.id,target.name)
		return true
	for pick in picks:
		# Occupied Caravan slots are picked from their actual face above.
		if pick.has("node"): continue
		var local := _project(pos,pick.pos.y)-Vector3(pick.pos)
		if absf(local.x)<=pick.size.x*.56 and absf(local.z)<=pick.size.y*.59:
			_fan_open(pick.seat,pick.pile)
			return true
	return false

func _input(event: InputEvent) -> void:
	if (event is InputEventMouseMotion or event is InputEventMouseButton) and event.device != InputEvent.DEVICE_ID_EMULATION:
		hover_point = event.position
	if event is InputEventScreenTouch:
		_leave_table()
	if inspector_open: return
	if is_instance_valid(fan) and not is_instance_valid(held):
		if event is InputEventMouseButton and event.pressed:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				fan.scroll(-72 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 72)
			elif event.button_index==MOUSE_BUTTON_LEFT: _press(event.position)
			get_viewport().set_input_as_handled()
			return
		if event is InputEventScreenTouch and event.pressed:
			if _press(event.position): touch_index=event.index
			get_viewport().set_input_as_handled()
			return
	if _pinch_input(event):
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(held) and _camera_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if is_instance_valid(held):
			_cancel()
			get_viewport().set_input_as_handled()
		elif is_instance_valid(fan):
			_close_fan(true)
			get_viewport().set_input_as_handled()
	if not is_instance_valid(held): return
	if event is InputEventScreenDrag and event.index == touch_index:
		_track_drag(event.position)
	elif event is InputEventScreenTouch and not event.pressed and event.index == touch_index:
		touch_index = -1
		_release(event.position)
	elif event is InputEventMouseMotion and touch_index<0:
		if not get_viewport().get_visible_rect().has_point(event.position):
			_pointer_left_table()
		elif not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			# A focus or capture change can drop the mouse-up event. A move
			# with the button already up should cancel, never commit a drop.
			_cancel()
		else:
			_track_drag(event.position)
	elif event is InputEventMouseButton and touch_index<0:
		if event.pressed and event.button_index==MOUSE_BUTTON_RIGHT: _cancel()
		elif not event.pressed and event.button_index==MOUSE_BUTTON_LEFT: _release(event.position)
	else: return
	get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if inspector_open or modal_blocks_table or held!=null: return
	if is_instance_valid(fan) and event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		fan.scroll(-72 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 72)
		get_viewport().set_input_as_handled()
		return
	if _camera_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch and event.pressed:
		fingers[event.index] = event.position
		if _press(event.position):
			touch_index = event.index
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		if _press(event.position): get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_leave_table()
		fingers.clear()
		pinching = false
		if is_instance_valid(held): _cancel()

func _stop_card_motion(card: Node3D) -> void :
	if card.has_meta("returning_to_slot"): card.remove_meta("returning_to_slot")
	if card.has_meta("rejection"): card.remove_meta("rejection")
	var motion: Tween = card.get_meta("table_motion", null) if card.has_meta("table_motion") else null
	if motion and motion.is_valid(): motion.kill()
	if card.has_meta("table_motion"): card.remove_meta("table_motion")

func _move_card_to(card: Node3D, destination: Transform3D, duration: float, float_home: bool = false) -> Tween:
	_stop_card_motion(card)
	var start: = card.global_position
	var from: = card.global_basis.orthonormalized().get_rotation_quaternion()
	var to: = destination.basis.orthonormalized().get_rotation_quaternion()
	var start_scale: = card.global_basis.get_scale()
	var end_scale: = destination.basis.get_scale()
	var slot_bottom: = _rest_pose(card).origin.y - CARD_THICKNESS * 0.5
	var returning := float_home and map_view
	var crest := map_drag_clearance if returning else 0.0
	var landing := preload("res://map/hand_motion.gd").SLOT_LANDING if returning and card.has_meta("hand_slot") else 1.0
	var motion: = GameMotion.tween(self).bind_node(card)
	card.set_meta("table_motion", motion)
	if float_home: card.set_meta("returning_to_slot", true)
	motion.tween_method( func(progress: float):
		var t := minf(progress / landing, 1.0)
		var eased: = smoothstep(0.0, 1.0, t)
		var position: = start.lerp(destination.origin, eased)
		var turn: = eased
		if float_home:
			var align := 0.80 if landing < 1.0 else 0.91
			var approach := smoothstep(0.0, align, t)
			position = start.lerp(destination.origin, approach)
			if landing < 1.0:
				# Finish the last part of the forward slide while the hand closes.
				var glide := clampf(start.z - destination.origin.z, -0.35, 0.35)
				position.z += glide * (approach - smoothstep(0.0, 1.0, progress))
			position.y = lerpf(start.y, destination.origin.y, smoothstep(0.25, 1.0, t))
			turn = smoothstep(0.04, align, t)
		var orientation: = Basis(from.slerp(to, turn)).scaled_local(start_scale.lerp(end_scale, turn))
		if returning:
			# Travel over the stack first, then lower into the open hand slot.
			var clearance := crest + _low_edge_depth(orientation) + 0.012
			if landing < 1.0:
				# A perspective-enlarged hand can sit above the board drag
				# plane. Cross the adjacent prints before descending into it.
				var over_hand := destination.origin.y + _low_edge_depth(orientation) + _low_edge_depth(destination.basis) + 0.10
				clearance = lerpf(start.y, maxf(clearance,over_hand),smoothstep(0.0,0.34,t))
			position.y = maxf(position.y, lerpf(clearance, destination.origin.y, smoothstep(0.70, 1.0, t)))
			position.y += 0.26 * pow(sin(PI * t), 2.0)
		if t < 1.0 and card.has_meta("table_surface"):
			position.y = maxf(position.y, _minimum_card_height(orientation, slot_bottom))
		card.global_transform = destination if progress >= 1.0 else Transform3D(orientation, position)
	, 0.0, 1.0, duration)
	# Keep the flight as the last tween step so the fan can animate in parallel.
	motion.finished.connect( func():
		card.remove_meta("table_motion")
		if float_home: card.remove_meta("returning_to_slot"), CONNECT_ONE_SHOT)
	return motion

func _update_hover() -> void :
	var target: Node3D
	var pop: = 0.0
	if hover_point != Vector2.INF and interaction_enabled and not (busy or inspector_open or modal_blocks_table or fan_retracting):
		var viewport: = get_viewport()
		if viewport.get_visible_rect().has_point(hover_point) and viewport.gui_get_hovered_control() == null:
			if is_instance_valid(fan) and fan.ready_for_input:
				var index: int = fan.slot_at(hover_point)
				if index >= 0: target = fan.cards[index].node
				elif is_instance_valid(hovered_card) and _card_under(hovered_card, hover_point): target = hovered_card
				pop = 18.0
			elif not is_instance_valid(fan):
				target = _pick_table_card(hover_point, true).get("node")
	_show_hover(target, pop)

func set_modal_blocked(blocked: bool) -> void:
	modal_blocks_table = blocked
	if blocked: _show_hover(null)

func _leave_table() -> void:
	hover_point = Vector2.INF
	_show_hover(null)

func _pointer_left_table() -> void:
	_leave_table()
	if is_instance_valid(held) and touch_index<0: _cancel()

func _camera_face() -> Quaternion:
	var view := cam.global_basis
	return Basis(view.x,view.z,-view.y).orthonormalized().get_rotation_quaternion()

func _low_edge_depth(pose: Basis) -> float:
	return (absf(pose.x.y)*FACE_SIZE.x + absf(pose.z.y)*FACE_SIZE.y)*.5

func _raise_hover(card: Node3D, duration: float, pop: = 0.0) -> void :
	var rest: = _rest_pose(card)
	if pop > 0.0:
		var toward_camera: = (cam.global_position - rest.origin).normalized() * 0.16
		var up: = cam.global_basis.y * (pop * 2.0 * cam.global_position.distance_to(rest.origin) * tan(deg_to_rad(cam.fov) * 0.5) / get_viewport().get_visible_rect().size.y)
		_move_card_to(card, rest.translated(up + toward_camera), duration)
		return
	var pose: = Basis(rest.basis.get_rotation_quaternion().slerp(_camera_face(), float(tuning.hover_facing)))

	var edge_depth: = _low_edge_depth(pose)
	var destination: = rest.origin
	destination.y += edge_depth + float(tuning.hover)
	_move_card_to(card, Transform3D(pose, destination), duration)

func _show_hover(card: Node3D, pop: = 0.0) -> void :
	if is_instance_valid(card) and (card.has_meta("returning_to_slot") or card.has_meta("rejection")): card = null
	if hovered_card == card: return
	if is_instance_valid(hovered_card):
		_move_card_to(hovered_card, _rest_pose(hovered_card), 0.2)
	hovered_card = card
	if not is_instance_valid(card): return
	_raise_hover(card, 0.2, pop)

func reject_card_drag(card: Node3D) -> void :
	if not is_instance_valid(card) or card.has_meta("rejection"): return
	if hovered_card == card: hovered_card = null
	var rest: = _rest_pose(card)
	_stop_card_motion(card)
	var right: = cam.global_basis.x * 0.13
	var start: = card.global_transform
	var shake: = GameMotion.tween(self).bind_node(card)
	card.set_meta("table_motion", shake)
	card.set_meta("rejection", true)
	shake.tween_method( func(t: float):
		card.global_transform = start.interpolate_with(rest, t).translated(right * GameMotion.rejection_offset(t)),
		0.0, 1.0, 0.3)
	shake.tween_callback( func():
		card.remove_meta("rejection")
		card.remove_meta("table_motion"))

func _track_drag(point: Vector2) -> void :
	mouse = point
	if dragged or point.distance_to(start_mouse) < DRAG_THRESHOLD: return
	var can_sell: = held_name != "" and fan_role != "discard" and held_owner == int(state.turn)
	var can_buy: bool = held_id != "" and ( not state.has("legal_buys") or state.legal_buys.has(held_id))
	if not can_buy and not can_sell:
		var card: = held
		_cancel()
		reject_card_drag(card)
		return
	dragged = true
	inspection_targets(true, can_buy, can_sell)

func _process(delta: float) -> void :
	if map_view:
		if is_instance_valid(map_drag_card):
			_follow_held(delta)
		return
	_restore_idle_market_poses()
	contacts.update_contacts(rug, RUG_SIZE, sun)
	if not is_instance_valid(held):
		_update_hover()
		return
	_track_drag(mouse)
	_follow_held(delta)

func _follow_held(delta: float) -> void :
	var speed: = (mouse - last_pointer) / maxf(0.001, delta) / maxf(1.0, get_viewport().get_visible_rect().size.y)
	var target: = speed.limit_length(1.0) if dragged else Vector2.ZERO
	if map_view:
		_follow_map_pointer(target, delta)
	else:
		lean = lean.lerp(target, 1.0 - exp( - delta * tuning.response))
	last_pointer = mouse
	if not map_view and dragged and held_name != "" and fan_seat == int(state.turn):
		_preview_fan(mouse)
	if held == map_drag_card and tray_lift_seconds >= 0.0:
		tray_lift_elapsed += delta
		pickup_blend = 1.0 - minf(1.0, tray_lift_elapsed / maxf(0.001, tray_lift_seconds))
	else:
		pickup_blend *= exp( - delta * 17.0)
	var orientation: = _held_orientation()
	var requested: float = tuning.lift if dragged else PRESS_LIFT
	var target_lift: = maxf(requested, _low_edge_depth(orientation) + 0.045)
	lift = lerpf(lift, target_lift, 1.0 - exp( - delta * tuning.pickup))
	_update_hold()

func _follow_map_pointer(velocity: Vector2, delta: float) -> void:
	# Filter the card's visual offset only. Rules and drop hits use the raw pointer.
	var weight: float = Feel.values.inertia
	var screen_height := get_viewport().get_visible_rect().size.y
	var response := 1.0 - exp(-delta * 24.0 / maxf(0.25, weight))
	lean = lean.lerp(velocity, response)
	# Tilt carries the card's inertia. Keep grip lag independent of resolution.
	var offset := -lean * float(Feel.values.grip_trail)
	if map_drag_target.is_finite():
		var pull := (map_drag_target - mouse).limit_length(screen_height * 0.095)
		# Ease into a target when slowing down, without tugging on a pass.
		var settle := 1.0 - smoothstep(.04,.48,lean.length())
		offset += pull * float(Feel.values.magnet) * settle
	_drag_offset = _drag_offset.lerp(offset, 1.0 - exp(-delta * 36.0))

func _settle_landing(node: Node3D, progress: float) -> void:
	if not map_view: return
	# A tiny twist around the table normal dies out before the final pose.
	var kick := sin(PI * progress) * float(Feel.values.impact)
	node.basis = Basis(Vector3.UP, deg_to_rad(1.25) * kick) * node.basis

func _restore_idle_market_poses() -> void:
	if busy: return
	for card: Node3D in faces.values():
		if card==held or card==hovered_card or not card.visible or card.has_meta("table_motion"):
			continue
		var rest := _rest_pose(card)
		if not card.global_transform.is_equal_approx(rest):
			card.global_transform = rest

func _held_orientation() -> Basis:
	var held_scale := pickup_scale
	var drift: = Quaternion.from_euler(Vector3(
		deg_to_rad( - lean.y * float(tuning.travel_pitch)),
		deg_to_rad( - lean.x * float(tuning.side_tip)),
		deg_to_rad( - lean.x * float(tuning.edge_tip))))
	if map_view:
		var grip := (Vector2(anchor.x, anchor.z) * 2.0 / FACE_SIZE).limit_length()
		var twist := grip.cross(lean) * float(Feel.values.grip) - lean.x * 0.32
		var travel := Vector3(-lean.y, twist, lean.x)
		var limit := deg_to_rad(float(Feel.values.drag_tilt))
		# Raise the gripped edge slightly even after the hand stops moving.
		var bias := Vector3(-grip.y, 0.0, grip.x) * minf(limit * float(Feel.values.grip), deg_to_rad(3.0))
		drift = Quaternion.from_euler((travel * limit + bias).limit_length(limit))
	var rest: = Quaternion.from_euler(base_rotation)
	var facing: = rest.slerp(_camera_face(), float(tuning.drag_facing))
	return Basis((facing * drift).slerp(pickup_orientation, pickup_blend)).scaled_local(held_scale)

func _minimum_card_height(orientation: Basis, slot_bottom: float) -> float:
	# Clear the whole rug while airborne, including when the face straddles
	# its edge or the pointer projection shifts the card sideways.
	var surface := TABLE_TOP if rug.visible else SAND_TOP
	return maxf(surface+.002,slot_bottom)+_low_edge_depth(orientation)+absf(orientation.y.y)*CARD_THICKNESS*.5

func _update_hold() -> void:
	var orientation := _held_orientation()
	var local_offset := orientation * anchor
	var tip := mouse + _drag_offset if map_view else mouse
	var position := _project(tip,home.y+lift+local_offset.y)-local_offset
	if held == map_drag_card and _map_hand_height > 0. and dragged:
		# Solve for the depth that projects a rigid sheet to the hand height.
		# Both endpoints put the same local grip on the cursor ray.
		var projected := cam.project_position(tip,1.).distance_to(cam.project_position(tip+Vector2.DOWN*_map_hand_height,1.))
		var depth := FACE_SIZE.y*pickup_scale.z/maxf(.0001,projected)
		var grip_depth := depth - local_offset.dot(cam.global_basis.z)
		var target := cam.project_position(tip,grip_depth)-local_offset
		position = position.lerp(target,smoothstep(0.,1.,1.-pickup_blend))
	if held == map_drag_card and map_drag_clearance > 0 and dragged:
		var floor_y := map_drag_clearance + _low_edge_depth(orientation) + 0.012
		if floor_y > position.y:
			position = _project(tip, floor_y + local_offset.y) - local_offset
	elif held.has_meta("table_surface"):
		var safe_height := _minimum_card_height(orientation,home.y-CARD_THICKNESS*.5)
		if safe_height > position.y:
			position = _project(tip,safe_height+local_offset.y)-local_offset
	held.global_transform = Transform3D(orientation,position)

func _settle() -> Tween:
	if not is_instance_valid(held): return null
	var destination: = _rest_pose(held)
	if map_view and dragged:
		if held == map_drag_card: destination = _map_drag_rest
		return _move_card_to(held, destination, Feel.return_seconds(held), true)
	var travel: = held.global_position.distance_to(destination.origin)
	var duration: = clampf(0.21 + travel * 0.024, 0.21, 0.4)
	if dragged:
		duration = clampf(0.34 + travel * 0.045, 0.36, 0.7)
	return _move_card_to(held, destination, duration * float(tuning.settle), dragged)

func _cancel(commit_reorder: bool = false) -> void :
	if is_instance_valid(map_drag_card):
		if get_viewport().gui_is_dragging(): get_viewport().gui_cancel_drag()
		else: end_map_drag()
		return
	if is_instance_valid(fan): fan.hide_targets()
	drop_outline.hide()
	_finish_fan_reorder(commit_reorder)
	_settle()
	held = null
	held_id = ""
	held_name = ""
	touch_index = -1

func _release(pos: Vector2) -> void :
	var id: = held_id
	var n: = held_name
	_track_drag(pos)
	if not is_instance_valid(held): return
	_update_hold()
	var clicked: = not dragged
	var where: = _project(pos, REST)
	if n != "":
		var source: = held
		var drop_pose: = held.global_transform
		var can_sell: = held_owner == int(state.turn) and held_owner == int(state.get("view_seat", 0)) and fan_role != "discard"
		var target: = inspector_drop_at(pos)
		var transfer: = (fan_role == "attack" and target == "Defense") or (fan_role == "defense" and target == "Offense")
		_cancel( not clicked and can_sell and target != "discard" and _fan_index(pos) >= 0)
		last_owned_source = source
		last_owned_name = n
		if clicked:
			inspect_owned.emit(n)
		elif can_sell and (target == "discard" or transfer):


			handoff_pose = drop_pose
			handoff_pending = true
			if target == "discard": sell_card.emit(n)
			else: transfer_card.emit(n, target)
			handoff_pending = false
		return
	if not clicked and _own_row_contains(where):
		drop_outline.hide()
		pending_id = id
		held = null
		held_id = ""
		buy_offer.emit(id)

		if not busy and pending_id == id:
			held = faces.get(id)
			_cancel()
			pending_id = ""
		return
	_cancel()
	if clicked: inspect_offer.emit(id)

func _open_market(on_opened: Callable) -> void:
	busy = true
	_rug_at(0.001)
	market.visible = false
	opening_tween = create_tween()
	opening_tween.tween_method(_rug_at,.001,1.0,GameMotion.duration("shop_rug",.69)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	opening_tween.tween_callback(_deal_market.bind(on_opened))

func _deal_market(on_opened: Callable) -> void :
	market.visible = true
	opening_tween = create_tween().set_parallel(true)
	discard_group.position.x = 4.8
	opening_tween.tween_property(discard_group, "position:x", 0.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for shoe in shoes + supply_bases:
		var destination: Vector3 = shoe.position
		shoe.position.x -= 4.9
		opening_tween.tween_property(shoe, "position", destination, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var j: = 0
	var deal_order: Array = state.offers.duplicate()
	deal_order.sort_custom( func(a, b):
		if a.side != b.side: return not a.side
		if a.slot != b.slot: return a.slot < b.slot
		return a.row < b.row)
	var deal_count := deal_order.filter(func(offer): return offer.source != "supply").size()
	var spread := maxi(0, deal_count - 1) * 0.076
	for o in deal_order:
		var c: Node3D = faces[o.id]
		var rest: = _offer_pose(o)
		if o.source == "supply":
			c.position.x -= 4.9
			_fly(opening_tween, c, rest.origin, 0.4, 0.05, rest.basis.get_euler())
		else:
			c.position = _shoe_pos(o.row) + Vector3.UP * (0.01 * j + 0.06)
			c.rotation.z = 0 if o.side else PI
			var delay := 0.23 + GameMotion.deal_delay(j, deal_count, spread)
			_fly(opening_tween, c, rest.origin, GameMotion.duration("shop_deal", 0.61), 0.62, rest.basis.get_euler(), delay, true, Vector3.ZERO, true)
			j += 1
	opening_tween.chain().tween_callback(_finish_market_opening.bind(on_opened))

func _finish_market_opening(on_opened: Callable) -> void:
	busy = false
	if on_opened.is_valid(): on_opened.call()

func _pack_market(before: Dictionary, after: Dictionary) -> void :
	var kept: = {}
	for o in after.offers: kept[o.id] = true
	var sweep: = create_tween().set_parallel(true)
	sweep.tween_interval(0.08)
	var n: = 0
	var departing: = shoes + supply_bases
	for o in before.offers:
		var card: Node3D = faces.get(o.id)
		if card == null: continue
		_stop_card_motion(card)
		if o.source == "supply":
			departing.append(card)
		elif kept.has(o.id):
			var target: = _shoe_pos(o.row) + Vector3(0, 0.12 + n * 0.013, 0)
			_fly(sweep, card, target, 0.48, 0.38, Vector3(0, PI / 2, 0), n * 0.036, true, Vector3.ZERO, true)
			departing.append(card)
			n += 1
		else:
			var target: = _discard_pos() + Vector3(0, 0.16 + n * 0.013, 0)
			_fly(sweep, card, target, 0.48, 0.45, card.rotation, n * 0.036, true, Vector3.ZERO, true)
			n += 1
	await sweep.finished
	var rug_scale: = GameMotion.duration("shop_rug", 0.69) / 0.69
	var exit: = create_tween().set_parallel(true)
	for item in departing:
		exit.tween_property(item, "position:x", _market_exit_x(item, -1), 0.58).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	exit.tween_property(discard_group, "position:x", _market_exit_x(discard_group, 1), 0.58).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for o in before.offers:
		if o.source != "supply" and not kept.has(o.id) and faces.has(o.id):
			var card: Node3D = faces[o.id]
			exit.tween_property(card, "position:x", _market_exit_x(card, 1), 0.58).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	exit.tween_method(_rug_at, 1.0, 0.001, 0.66 * rug_scale).set_delay(0.06 * rug_scale)
	exit.tween_property(rug, "position:x", _market_exit_x(rug, -1), 0.36 * rug_scale).set_delay(0.37 * rug_scale).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await exit.finished
	market.hide()
	rug.hide()

func _market_exit_x(item: Node3D, direction: int) -> float:
	var viewport_width := get_viewport().get_visible_rect().size.x
	var edge := -120.0 if direction<0 else viewport_width+120.0
	var position_on_screen := cam.unproject_position(item.global_position)
	var outside := _project(Vector2(edge,position_on_screen.y),item.global_position.y)
	return item.position.x+outside.x-item.global_position.x

func _role_after(p: Dictionary, card_name: String, role: String) -> String:
	if p.caravan.has(card_name): return "caravan"
	if role == "Offense": return "attack"
	if role == "Defense": return "defense"
	return "deck" if state.get("raid",false) or not p.get("bought",[]).has(card_name) else "bought"

func _pay(who: int, cost: int, dest: Vector3, refund: bool = false) -> void:
	if cost <= 0: return
	var origin := _owner_pos(who,"water")+Vector3.UP*.16
	var count := mini(cost,7)
	var coins: Array = coin_heaps.get(who,[])
	var sound_path := "res://sounds/sell.mp3" if refund else "res://sounds/buy.mp3"
	if ResourceLoader.exists(sound_path):
		contact_sound.stream = load(sound_path)
	var seq := create_tween().set_parallel(true)
	for i in count:
		var start := dest if refund else origin
		var end := origin if refund else dest
		start += Vector3(sin(i*2.6)*.16,.07*i,cos(i*2.1)*.12)
		end += Vector3(sin(i*2.7)*.12,.035*i,cos(i*2.5)*.10)
		var coin := _disc(market,start,.23)
		if not refund and i < coins.size():
			coins[coins.size()-1-i].hide()
		_fly(seq,coin,end,.32,.65,Vector3.ZERO,i*.058,false)
		seq.tween_callback(coin.hide).set_delay(.34+i*.058)
		if i==0 and contact_sound.stream!=null: seq.tween_callback(contact_sound.play).set_delay(.31)
	await seq.finished

func _refill(before: Dictionary, after: Dictionary) -> void :
	var old: = {}
	for offer in before.offers: old[offer.id] = true
	var idx: = 0
	var tween: Tween
	for offer in after.offers:
		if old.has(offer.id): continue
		if tween == null: tween = create_tween().set_parallel(true)
		var c: = _card(market, offer.name, _shoe_pos(offer.row))
		c.rotation.z = PI
		var rest: = _offer_pose(offer)
		_fly(tween, c, rest.origin, 0.5, 0.64, rest.basis.get_euler(), idx * 0.075, true, Vector3.ZERO, true)
		idx += 1
	if tween != null: await tween.finished

func play_action(before: Dictionary, after: Dictionary, action: Dictionary) -> void :
	if GameMotion.skip_visuals() or not action.get("ok", false):
		handoff_pending = false
		show_state(after)
		return
	busy = true
	var use_handoff: = handoff_pending
	handoff_pending = false
	_close_fan()
	_show_hover(null)
	var who: = int(action.get("who", 0))
	var id: = str(action.get("offer_id", ""))
	var card_name: = str(action.get("name", ""))
	var role: = str(action.get("role", ""))
	var dest: Vector3
	var c: Node3D
	var seq: Tween
	if after.get("done", false) and not before.get("done", false):
		await _pack_market(before, after)
		show_state(after)
		return
	match action.get("kind", ""):
		"buy":
			c = faces.get(id)
			if c == null: c = _card(market, card_name, _discard_pos())
			_stop_card_motion(c)
			if use_handoff: c.global_transform = handoff_pose
			if pending_id != id and not use_handoff:
				var read: = create_tween()
				_fly(read, c, c.position + Vector3(0, tuning.lift, - 0.24 * _side(who)), 0.26, 0.08, Vector3( - 0.19, c.rotation.y, 0.105))
				read.tween_interval(0.18)
				await read.finished
			var sale_pos: = c.to_global(Vector3(0, 0.06, 0))
			await _pay(who, int(action.get("price", 0)), sale_pos)
			var role_key: = _role_after(after.players[who], card_name, role)
			dest = _seat_card_pos(who, role_key, after.players[who], card_name)
			seq = create_tween()
			_fly(seq, c, dest, 0.49, 0.76, Vector3.ZERO, 0.0, true, Vector3.ZERO, true)
			await seq.finished
		"sell", "transfer":
			var role_key: = _role_after(before.players[who], card_name, role)
			var start: = _seat_card_pos(who, role_key, before.players[who], card_name)
			var source: Node3D = stock_nodes.get(str(who) + role_key)
			if source != null and _pile_cards(before.players[who], role_key).back() == card_name:
				source.hide()
			c = _card(market, card_name, start)
			if use_handoff: c.global_transform = handoff_pose
			if action.kind == "sell":
				dest = faces["harvester"].position + Vector3.UP * 0.035 if card_name == "Moisture Harvester" and faces.has("harvester") else _discard_pos() + Vector3.UP * 0.18
			else:
				dest = _owner_pos(who, "attack" if action.dest == "Offense" else "defense") + Vector3(0, 0.14, - 0.095)
			seq = create_tween()
			_fly(seq, c, dest, 0.45, 0.66, Vector3.ZERO, 0.0, true, Vector3.ZERO, true)
			await seq.finished
			if action.kind == "sell": await _pay(who, int(action.get("price", 0)), dest, true)
		"pass", "ability":
			var latest: = {}
			for o in after.offers: latest[o.id] = o
			seq = create_tween().set_parallel(true)
			seq.tween_interval(0.15)
			for o in before.offers:
				if not faces.has(o.id): continue
				c = faces[o.id]
				if not latest.has(o.id) or o.side != latest[o.id].side: _stop_card_motion(c)
				if not latest.has(o.id):
					_fly(seq, c, _discard_pos() + Vector3.UP * 0.15, 0.4, 0.45, Vector3.ZERO, 0.0, true, Vector3.ZERO, true)
				elif o.side != latest[o.id].side:
					var rest: = _offer_pose(latest[o.id])
					_fly(seq, c, rest.origin, 0.36, 0.21, rest.basis.get_euler(), 0.0, true, Vector3.ZERO, true)
			await seq.finished
	await _refill(before, after)
	show_state(after)

func _exit_tree() -> void:
	if web_move_callback!=null:
		web_document.removeEventListener("mousemove",web_move_callback,true)
		web_document.removeEventListener("mouseup",web_release_callback,true)
		web_document.removeEventListener("pointercancel",web_cancel_callback,true)
		web_window.removeEventListener("blur",web_cancel_callback,true)
	if is_instance_valid(contact_sound):
		contact_sound.stop()
		contact_sound.stream = null
func set_map_view(enabled: bool) -> void :
	end_map_drag()
	map_view = enabled
	set_process_input( not enabled)
	set_process_unhandled_input( not enabled)
	rug.visible = not enabled
	market.visible = not enabled
	stock.visible = not enabled
	sand_surface.material_override = _material("#a6a3aa" if enabled else "#bec0cf", "bazaar-sand")
	if enabled:
		show()
		cam.make_current()
		_reset_zoom()

func begin_map_drag(card: MeshInstance3D, at: Vector2, clearance := 0.0, hand_height := 0.0, tray_lift_ms := -1.0) -> void :
	end_map_drag()
	tray_lift_elapsed = 0.0
	tray_lift_seconds = tray_lift_ms * 0.001
	map_drag_target = Vector2.INF
	_drag_offset = Vector2.ZERO
	map_drag_card = card
	map_drag_clearance = clearance
	_map_hand_height = hand_height
	# Unslotted offers detach from their tray as it slides out of the way.
	_map_drag_rest = _rest_pose(card)
	_start_hold(map_drag_card, at, "")
	# A fast first mouse event can cross the far edge before Godot starts drag.
	anchor.x = clampf(anchor.x, -FACE_SIZE.x * 0.5, FACE_SIZE.x * 0.5)
	anchor.z = clampf(anchor.z, -FACE_SIZE.y * 0.5, FACE_SIZE.y * 0.5)
	dragged = true
	_update_hold()

func end_map_drag(return_home: = true) -> Tween:
	map_drag_target = Vector2.INF
	_drag_offset = Vector2.ZERO
	if not is_instance_valid(map_drag_card): return null
	var motion: Tween
	if held == map_drag_card:
		if return_home: motion = _settle()
		held = null
		held_id = ""
		held_name = ""
	map_drag_card = null
	map_drag_clearance = 0.0
	_map_hand_height = 0.0
	return motion
