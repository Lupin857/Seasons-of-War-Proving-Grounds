extends Node3D

# Both the private sampler and the real battle use this presentation clock.
# Only the caller commits the already resolved battle, after the camera release.
const Standard = preload("res://map/army_standard.gd")
const Sand = preload("res://map/standard_sand.gd")
const Motion = preload("res://game_motion.gd")
const L = preload("res://map_lab/layout.gd")
var markers := []
var dust := [null,null]
var origin: Vector3
var cfg: Dictionary
var screen
var view
var attacker: int
var winner := -1
var phase := 0 # gathering, waiting, showdown, release
var speed := 1.
var elapsed := 0.
var top := 0.
var demo := false
var deck_depth := 0
var lens: Tween
var spots: Array[Vector3] = []

func prepare(s, field: MeshInstance3D, side: int, combat = null, cam: Camera3D = null) -> void:
	screen = s
	view = combat
	demo = combat == null
	origin = field.global_position + Vector3.UP * L.TileStock.FACE_Y
	attacker = side
	cfg = s.hover_preview.tuning.standards
	for seat in 2:
		var marker: Standard
		if not demo and seat != attacker:
			marker = s.board.root.get_node_or_null("Standard%d" % s.rules.state.battle.at)
		if not marker:
			marker = Standard.new()
			add_child(marker)
			marker.place(field,{"seat":seat,"elapsed":-1.},s.hover_preview.tuning,s.hover_preview.view.wind,cam if cam else s.table.cam)
			if not demo: s.board.card_airflow.connect(marker.card_pass)
		marker.in_handoff = true
		marker.battle_wind = true
		marker.holder.transform = Transform3D.IDENTITY
		markers.append(marker)
	s.hover_preview.tuning.standards_changed.connect(_refresh)
	set_process_input(false)
	set_process(false)
	if not demo: gather(0.)

func _refresh(_replay: bool) -> void:
	spots.clear()
	if phase==1: ready_pair()
	elif phase==2:
		for seat in 2: _reset_sand(seat)
		sample(elapsed)

func _home(seat: int) -> Vector3:
	return origin + Standard.map_offset(cfg,seat)

func _size(seat: int) -> float:
	return cfg.standard_size * (cfg.standard_blue_size if seat==0 else cfg.standard_red_size)

func _spot(seat: int) -> Vector3:
	if not spots.is_empty(): return spots[seat]
	# Keep the foot in the corridor between the two rows, clear of bell,
	# charge lane and the upper-left overhang of the near deck.
	var sign_x := -1. if seat==0 else 1.
	var x := float(cfg.standard_blue_x if seat==0 else cfg.standard_red_x)
	var z := float(cfg.standard_blue_z if seat==0 else cfg.standard_red_z)
	var radius := Standard.RADIUS*_size(seat)
	# Allow for the finial (.37), cloth and lens enlargement at the top
	# of the pole, not only the footprint on the table.
	var edge := maxf(.76,1.41-.43*_size(seat))
	var side := clampf(.96+sign_x*x,minf(edge,.61+radius),edge)
	var limit := maxf(.16,.81-radius)
	var depth := clampf(.42-sign_x*z,.08,limit)
	if seat==0:
		var sheets := deck_depth
		if is_instance_valid(view):
			for card in view.attached.values():
				if card.visible and card.get_parent().visible and card.get_parent().global_position.z>origin.z:
					sheets = maxi(sheets,card.get_meta("depth",0))
		var offset: float = screen.hover_preview.tuning.battle.attachment_up*.01*sheets*L.WORLD_CARD.y
		depth = minf(depth,maxf(.02,limit-offset))
	var point := origin + Vector3(sign_x*side,0,-sign_x*depth)
	if side-radius>L.WORLD_CARD.x: point.y = L.PAPER_Y
	return point

func _pose(seat: int, point: Vector3, axis: Vector3, tilt: float, mix_home: float, height: float) -> void:
	var marker: Standard = markers[seat]
	var size := lerpf(_size(seat),cfg.standard_size,mix_home)
	var yaw: float = cfg.standard_yaw + (cfg.standard_blue_yaw if seat==0 else cfg.standard_red_yaw)*(1.-mix_home)
	marker.global_transform = Transform3D(Basis(Vector3.UP,deg_to_rad(yaw)).scaled(Vector3.ONE*size),point)
	var basis := marker.global_basis
	marker.holder.basis = basis.inverse()*Basis(axis,tilt)*basis
	marker.holder.position = Vector3.UP*(height/size+Standard.RADIUS*absf(sin(tilt)))
	marker.shade.transparency = clampf(maxf(height*3.5,absf(tilt)),0.,1.)
	marker.visible = true

func gather(t: float) -> void:
	var u := clampf((t-1.)*100./cfg.standard_entry+1.,0.,1.)
	for seat in 2:
		var dest := _spot(seat)
		var start := _home(seat)
		if attacker==seat:
			start = dest+Vector3(0,0,.48 if seat==0 else -.48)
		var h := (1.-u*u) if attacker==seat else sin(PI*u)
		_pose(seat,start.lerp(dest,smoothstep(0.,1.,u)),Vector3.RIGHT,0.,1.-u,h*cfg.standard_entry_lift)
		if attacker==seat and u<=0.: markers[seat].hide()

func ready_pair() -> void:
	phase = 1
	spots.clear()
	spots.assign([_spot(0),_spot(1)])
	for seat in 2:
		_pose(seat,_spot(seat),Vector3.RIGHT,0.,0.,0.)

func gust() -> void:
	for seat in 2:
		var flag: Standard = markers[seat]
		flag.card_gust += Vector2(-2.,4.)*(1. if seat==0 else -1.)*cfg.standard_impact_wind
		flag.set_process(true)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		if screen.hover_preview.tuning.contains_point(event.position): return
		speed = cfg.standard_fast
		if lens and lens.is_valid(): lens.set_speed_scale(speed)
		get_viewport().set_input_as_handled()

func finish(result: Dictionary) -> void:
	winner = result.winner
	# A capped stalemate is not mutual elimination.
	if winner<0 and result.left[0] and result.left[1]: return
	if Motion.skip_visuals(): return
	for card in view.meshes.values()+view.attached.values():
		if card.is_visible_in_tree(): top = maxf(top,(card.global_transform*card.get_aabb()).end.y)
	view._set_entrance_controls(true)
	# The confirmation bell is an overlay in the far standard's fall lane.
	# It returns with the next board render.
	if is_instance_valid(screen.table_bell.button): screen.table_bell.button.hide()
	phase = 2
	set_process_input(true)
	while elapsed<duration() and not Motion.skip_visuals():
		await get_tree().process_frame
		if not is_inside_tree() or not is_instance_valid(view): return
		sample(elapsed+get_process_delta_time()*speed)
	phase = 3

func strike() -> float:
	return (cfg.standard_windup_ms+cfg.standard_strike_ms)*.001 if winner>=0 else 0.

func duration() -> float:
	var end := maxf(cfg.standard_fall_ms+cfg.standard_sand_ms,cfg.standard_hop_ms+cfg.standard_victory_ms if winner>=0 else 0.)
	return strike()+((cfg.standard_pause_ms if winner>=0 else 0.)+end)*.001

func _reset_sand(seat: int) -> void:
	var sand: Sand = dust[seat]
	if not sand: return
	if is_instance_valid(markers[seat]) and markers[seat].tree_exiting.is_connected(sand.cancel):
		markers[seat].tree_exiting.disconnect(sand.cancel)
	sand.complete = false
	sand.cancel()
	dust[seat] = null

func _fall(seat: int, t: float) -> void:
	var u := clampf(t*1000./cfg.standard_fall_ms,0.,1.)
	var rebound := clampf((t*1000.-cfg.standard_fall_ms)/cfg.standard_rebound_ms,0.,1.)
	var angle := deg_to_rad(77.)*u*(.55+.45*u)-deg_to_rad(cfg.standard_bounce)*sin(PI*rebound)*(1.-rebound)
	var sign_x := -1. if seat==0 else 1.
	# Fan the far pole toward the open midline before its bar crosses
	# the far fighter. The near pole falls away from extended titles.
	var depth := .88 if seat==1 else -clampf(.25+deck_depth*.12,.25,1.25)
	var direction := Vector3(sign_x,0,depth).normalized()
	var axis := Vector3.UP.cross(direction)
	var pos := _spot(seat)+direction*Standard.RADIUS*_size(seat)*(1.-cos(angle))
	_pose(seat,pos,axis,angle,0.,0.)
	var loss := clampf((t*1000.-cfg.standard_fall_ms)/cfg.standard_sand_ms,0.,1.)
	if loss<=0.:
		_reset_sand(seat)
		return
	if not dust[seat]:
		dust[seat] = Sand.new()
		dust[seat].begin(screen,markers[seat],self,cfg.standard_sand_ms*.001)
	dust[seat].sample(loss)
	markers[seat].visible = loss<1.

func sample(seconds: float) -> void:
	if seconds<elapsed:
		for seat in 2: _reset_sand(seat)
	var hit := strike()
	var t: float = seconds-hit-(cfg.standard_pause_ms*.001 if winner>=0 else 0.)
	if seconds>=hit and elapsed<hit: gust()
	elapsed = seconds
	if winner<0:
		for seat in 2: _fall(seat,t)
		return
	var start := _spot(winner)
	var target := _spot(1-winner)
	var direction := (target-start).slide(Vector3.UP).normalized()
	var axis := Vector3.UP.cross(direction).normalized()
	var contact := target-direction*Standard.RADIUS*(_size(winner)+_size(1-winner))
	var home := _home(winner)
	var wind := smoothstep(0.,maxf(.00001,cfg.standard_windup_ms*.001),seconds)
	var sweep := clampf(1.+(seconds-hit)*1000./cfg.standard_strike_ms,0.,1.)
	var back := start-direction*wind*float(cfg.standard_pull)
	var p := back.lerp(contact,sweep*sweep)
	var floor_y: float = maxf(top,origin.y)+cfg.standard_clearance
	var height: float = (floor_y-p.y)*smoothstep(0.,.18,sweep)*(1.-smoothstep(.93,1.,sweep))+sin(PI*sweep)*cfg.standard_sweep_height
	var lean := deg_to_rad(cfg.standard_lean)*wind*(sin(PI*sweep)-pow(1.-sweep,2))
	var hop := clampf(t*1000./cfg.standard_hop_ms,0.,1.)
	if t>0.:
		p = contact.lerp(home,smoothstep(0.,1.,hop))
		height = (floor_y-p.y)*smoothstep(0.,.18,hop)*(1.-smoothstep(.8,1.,hop))+sin(PI*hop)*cfg.standard_hop_height
		var rock := clampf((t*1000.-cfg.standard_hop_ms)/cfg.standard_victory_ms,0.,1.)
		lean = deg_to_rad(cfg.standard_rock)*hop*hop*cos(rock*TAU*1.12)*pow(1.-rock,2)
	_pose(winner,p,axis,lean,smoothstep(0.,1.,hop),height)
	_fall(1-winner,t)
