extends RefCounted

# Only an exposed, approved order reaches this presenter. Keep the print and
# its emitter outside the table root that is replaced on every UI redraw.
const Stock = preload("res://map/tile_stock.gd")
const Flight = preload("res://map/card_flight.gd")
const Prints = preload("res://map/order_prints.gd")
const FX = preload("res://map/selection_fx.gd")
const Motion = preload("res://game_motion.gd")
const Feel = preload("res://map/feel.gd")
const DISSOLVE_MS := 500

var card: MeshInstance3D
var site := -1
var _game
var _seat := -1
var _action := ""
var _layer := -1
var _departing := {}

# A cloud outlives the order and may survive the switch into combat. Project
# only visible meshes after flight tweens, without consulting private prints.
class OrderCover extends Node:
	var host
	var ink := ShaderMaterial.new()
	var edges := PackedVector4Array()

	func mount(screen, cloud: GPUParticles2D) -> void:
		host = screen
		edges.resize(64)
		ink.shader = preload("res://map/order_grain.gdshader")
		cloud.material = ink
		cloud.add_child(self)
		RenderingServer.frame_pre_draw.connect(_project)

	func _exit_tree() -> void:
		if RenderingServer.frame_pre_draw.is_connected(_project):
			RenderingServer.frame_pre_draw.disconnect(_project)

	func _project() -> void:
		if not is_instance_valid(host) or not is_instance_valid(host.table): return
		var cards := []
		var formation = host.confirmation.formation
		var battle = host.confirmation.playback
		if is_instance_valid(formation):
			for entry in formation.units.values()+formation.extras: cards.append(entry.card)
			cards.append_array(formation.rival.values())
		elif is_instance_valid(battle):
			cards.append_array(battle.meshes.values())
			cards.append_array(battle.attached.values())
		var count := 0
		for mesh in cards:
			if not is_instance_valid(mesh) or not mesh.is_visible_in_tree(): continue
			var quad: PackedVector2Array = host.table._face_quad(mesh.global_transform)
			edges[2*count] = Vector4(quad[0].x,quad[0].y,quad[1].x,quad[1].y)
			edges[2*count+1] = Vector4(quad[2].x,quad[2].y,quad[3].x,quad[3].y)
			count += 1
			if count == 32: break
		ink.set_shader_parameter("card_count",count)
		if count:
			ink.set_shader_parameter("viewport_size",host.get_viewport_rect().size)
			ink.set_shader_parameter("edges",edges)

func clear() -> void:
	if is_instance_valid(card):
		card.hide()
		card.queue_free()
	card = null
	_game = null
	site = -1

func sync(screen) -> void:
	var state = screen.rules.state
	for at in _departing.keys():
		var old: Dictionary = _departing[at]
		if not is_instance_valid(old.print):
			_departing.erase(at)
		elif old.match_id != state.get_instance_id():
			old.print.hide()
			old.print.queue_free()
			_departing.erase(at)
	if site < 0: return
	# A lost forward Shop and a Pack move can change the destination.
	# Preserve the stack where the physical order was actually revealed.
	if _game != state or state.phase not in ["shop","move","produce_move"] \
			or state.order.get("action") != _action or state.order.get("seat") != _seat:
		if _game == state and screen.on_map and is_instance_valid(card) and not Motion.skip_visuals():
			_dissolve(screen,card)
			card = null
		clear()

# The game has already consumed this order. Detach it from input immediately
# and erode the existing public print, even when the next turn redraws the HUD.
func _dissolve(screen, spent: MeshInstance3D) -> void:
	var rim := spent.get_node_or_null("SelectionFX")
	if rim: rim.fade_out()
	var quad: PackedVector2Array = screen.table._face_quad(spent.global_transform)
	var span := Vector2(quad[0].distance_to(quad[1]),quad[0].distance_to(quad[3]))
	var ink: ShaderMaterial = spent.get_surface_override_material(0).duplicate()
	var art: Texture2D = ink.get_shader_parameter("print_art")
	ink.shader = preload("res://map/order_erosion.gdshader")
	ink.set_shader_parameter("span",span)
	ink.set_shader_parameter("stock_size",Stock.Stock.FACE_SIZE)
	spent.material_override = ink
	var preview = screen.hover_preview
	var settings: Dictionary = preview.tuning.timings.duplicate()
	settings.dismiss = DISSOLVE_MS
	var cloud = preview.view.wind.release_surface(art,Rect2(Vector2.ZERO,span),ink,
		settings,Vector2.ZERO,1.0,1.0,quad)
	if cloud:
		cloud.set_meta("order_match",_game.get_instance_id())
		OrderCover.new().mount(screen,cloud)
	_departing[site] = {"print":spent,"cloud":cloud,"match_id":_game.get_instance_id()}
	var motion := spent.create_tween()
	var shadow := Stock.bind_erosion(spent,ink)
	motion.tween_method(func(t: float): Stock.erode(ink,shadow,t),0.0,1.0,DISSOLVE_MS * 0.001)
	motion.tween_callback(spent.queue_free)

func bind_hit(screen) -> void:
	if not is_instance_valid(card): return
	var rect: Rect2 = screen._order_slot(site,_layer)
	var height: float = screen._order_height(site,_layer)
	var pose: Dictionary = screen.board._card_pose(rect,height)
	var span: Vector2 = pose.span / Stock.Stock.FACE_SIZE
	card.transform = Transform3D(Basis(Vector3.UP,screen._order_angle(site,_layer)).scaled_local(Vector3(span.x,1,span.y)),pose.origin)
	# Occlude the covered card's input as well as its ink. The phase's
	# normal confirmation controls remain the only way to finish the action.
	var hit: Button = screen._physical_hit(screen.content,rect,card,func(): pass)
	hit.mouse_default_cursor_shape = Control.CURSOR_ARROW
	hit.accessibility_name = _action
	screen._location_receiver(hit,site)

func reveal(screen, location: int, token: Dictionary) -> void:
	clear()
	# A quick second reveal on this exact pile would lift the next card
	# through the remaining print. Release its last grains before lifting.
	if location in _departing:
		var old: Dictionary = _departing[location]
		if is_instance_valid(old.print):
			old.print.hide()
			old.print.queue_free()
			if is_instance_valid(old.cloud):
				old.cloud.set_meta("age",DISSOLVE_MS * 0.001)
		_departing.erase(location)
	_game = screen.rules.state
	site = location
	_action = token.action
	_seat = token.seat
	_layer = _game.board.stacks[site].size() - 1
	var rest: Dictionary = screen.order_tops.get(site,{})
	var rect: Rect2 = screen._order_slot(site,_layer)
	var height: float = screen._order_height(site,_layer)
	card = screen.board.place_card(rect,Prints.face(_seat,_action),height,Color.WHITE,Vector2.ZERO,screen.board)
	card.rotation.y = screen._order_angle(site,_layer)
	screen.hover_preview.reveal_order(rest.get("mesh") if _seat == 0 else null,card)
	if not rest.is_empty():
		card.global_transform = rest.mesh.global_transform
		rest.mesh.hide()
	var rim: FX
	if screen.on_map:
		screen.board.cast_on_stack(card)
		rim = FX.new()
		rim.attach(screen,card,null)
	if rest.is_empty() or screen.focused_field >= 0 or Motion.skip_visuals(): return
	var home := card.global_transform
	var arc := home.basis.x.length() * Stock.Stock.FACE_SIZE.x * 0.58
	var inset := Stock.CARD_THICKNESS - Stock.Stock.CARD_THICKNESS if screen.on_map else 0.0
	var turn := Motion.tween(screen)
	var update := func(t: float):
		var pose := home
		var reverse := 1.0 - smoothstep(0.12,0.88,t)
		pose.origin.y += sin(PI*t) * arc - reverse * inset
		card.global_transform = Flight.turned(pose,reverse,home.origin.y - reverse * inset)
		if rim: rim.position.y = -FX.RIM_Y - inset if reverse > 0.5 else FX.RIM_Y
	update.call(0.0)
	var seconds: float = Feel.values.order_reveal_ms * 0.001 if screen.on_map else 0.45
	turn.tween_method(update,0.0,1.0,seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await turn.finished
