extends Control

const WearFinish = preload("res://map/wear_finish.gd")

# Draft owns the exact order and transfers. Reorder previews change only
# the gaps on the table until a release over a real slot commits the edit.
signal locked
const Draft = preload("res://mobilize_draft.gd")
const Attachments = preload("res://map/attachment_stack.gd")
const Layout = preload("res://map_lab/layout.gd")
const Backs = preload("res://map/card_backs.gd")
const Motion = preload("res://game_motion.gd")
const Flight = preload("res://map/card_flight.gd")
const Finish = preload("res://map/held_finish.gd")
const HandMotion = preload("res://map/hand_motion.gd")
const Fan = preload("res://shop_fan.gd")
const FX = preload("res://map/selection_fx.gd")

# Both players get to arrange their own lineup, even on a rival's turn.
class FormationGlow extends FX:
	func _action_visible() -> bool:
		return _hit.is_visible_in_tree() and _hit.get_meta("actionable",false)

var host
var model: Draft
var rival := {}
var units := {}
var extras: Array = []
var actors := Node3D.new()
var held := {}
var target := -1
var returning: MeshInstance3D
var inserting := false
var press_x := 0.0
var exit_side := -1.0
var side_locked := false
var pending_release := Callable()
var arriving := true
var layout_pending := false
var committed := false
var slots: Array[Rect2] = []
var poses: Array[Transform3D] = []
var labels := []
var height := 0.0
var scale_unit := 1.0
const ROW_Y := 0.78
const BENCH_OFFSET := 280.0

func present_map(s, draft: Draft, sources: Dictionary) -> void:
	host = s
	model = draft
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(actors)
	var view := get_viewport_rect().size
	scale_unit = minf(view.x / Layout.SIZE.x, view.y / Layout.SIZE.y)
	var count := model.deck.size()
	height = minf(236.0, 1230.0 / maxi(count,1) / Layout.CARD_RATIO / 1.07) * scale_unit
	_set_slots()
	host.hover_preview.tuning.battle_changed.connect(_refresh_layout)
	host.hover_preview.tuning.hand_changed.connect(_refresh_layout)
	var flight: Tween
	if not Motion.skip_visuals(): flight = Motion.tween(self).set_parallel()
	for i in count:
		var entry: Dictionary = model.deck[i]
		var record := _piece(entry.name,slots[i],poses[i])
		Layout.TileStock.expose(record.card,model.cards[entry.name].map_art,entry.map_id)
		if host.wear_history(): WearFinish.apply(record.card,host.match_wear.profile(entry.map_id))
		record.id = entry.map_id
		units[entry.map_id] = record
		_fly(flight,record.card,sources.get(entry.map_id,Rect2()),i,true)
		if i == 0 or i == count-1:
			var caption := _caption("FIRST" if i == 0 else "LAST",19)
			labels.append(caption)
	_bind_units()
	_place_captions()
	var enemy: Array = s.rules.state.battle.armies[1]
	for i in enemy.size():
		var entry: Dictionary = enemy[i]
		var key = Vector2i(1,entry.id) if entry.id < 0 else entry.id
		var delta := float(i) - (enemy.size()-1) * 0.5
		var art := Backs.DRIFTER if entry.name == "Drifter" else Backs.UNIT
		var mesh: MeshInstance3D = s.board.place_card(_rival_rect(delta),art,0.43 + 0.042*i,Color.WHITE,Vector2.ZERO,actors)
		mesh.rotation.y = deg_to_rad(-1.8*delta)
		rival[key] = mesh
		_fly(flight,mesh,sources.get(key,Rect2()),i,false)
	_layout_extras(flight)
	if flight:
		for label in labels: label.modulate.a = 0.0
		await flight.finished
		for label in labels: Motion.tween(label).tween_property(label,"modulate:a",1.0,0.18)
	arriving = false
	if layout_pending: _refresh_layout()
	_sync_hits()
	_update_actions()

func _rival_rect(delta: float) -> Rect2:
	var down := Layout.hand_offset(host.hover_preview.tuning.camera,"hand_lineup_rival",Layout.UNIT.y)
	var center := get_viewport_rect().size * .5 + Vector2(32. * delta, -311. - 2. * delta + down) * scale_unit
	return Layout.rect(center, Layout.UNIT * scale_unit)

func _row_anchor(bench: bool) -> Vector2:
	var settings: Dictionary = host.hover_preview.tuning.camera
	var center := get_viewport_rect().size * .5
	# Keep the bottom corners on screen and leave a channel for FIRST/LAST.
	var limit := center.y - .6 * height
	var spacing := minf(BENCH_OFFSET * scale_unit, 1.12 * height)
	var fighters := minf(-Layout.hand_offset(settings,"hand_formation",height),limit - spacing)
	var lower := clampf(BENCH_OFFSET * scale_unit - Layout.hand_offset(settings,"hand_bench",height),fighters + spacing,limit)
	center.y += lower if bench else fighters
	return center

# Screen anchors belong to the row. Each physical card is placed on the
# same inclined plane as the planning hand, one stock thickness per layer.
func _row(count: int, bench: bool) -> Array:
	var settings: Dictionary = host.hover_preview.tuning.battle
	var extent := Vector2(Layout.CARD_RATIO,1) * height
	var pitch := minf(settings.formation_spacing * 0.01,(1280.0 * scale_unit / extent.x - 1.0) / maxi(count-1,1))
	# A crowded bench must expose the outer cards without pushing them off screen.
	var radius := maxf(1.0,(count-1)*0.5)
	var turn := minf(settings.formation_fan,12.0/radius)
	var curve := minf(settings.formation_curve * 0.01,0.065/(radius*radius))
	var fan := Fan.fan_row(count,extent.x,pitch,turn,curve,Layout.CARD_RATIO)
	var anchor := _row_anchor(bench)
	var row := []
	for i in count:
		var area := Layout.rect(anchor+fan.centers[i],extent)
		var y := (0.56 if bench else ROW_Y) + i * (Attachments.PITCH if bench else Layout.TileStock.FAN_STEP)
		var span: Vector2 = host.board.enlarged_span(area) / Layout.Stock.FACE_SIZE
		var flat := Transform3D(Basis.from_scale(Vector3(span.x,1,span.y)),host.table._project(area.get_center(),y))
		var goal: Transform3D = host.board.hand_pose(flat,-fan.angles[i],anchor.y,i*(Attachments.PITCH if bench else Layout.TileStock.FAN_STEP))
		row.append({"rect":area, "pose":goal})
	return row

func _fighter_row(deck: Array) -> Array:
	var row := _row(deck.size(),false)
	# Measure each packet through the actual lens. The first and last
	# sheets bound every intermediate step, including on a tilted fan.
	var settings: Dictionary = host.hover_preview.tuning.battle
	var offsets := PackedFloat32Array()
	var shift := 0.0
	var previous_right := 0.0
	var previous_overhang := false
	var first_left := 0.0
	for i in row.size():
		var depth := Attachments.sheets(deck[deck.size()-1-i]).size()
		var pose: Transform3D = row[i].pose
		var left := INF
		var right := -INF
		for p in host.table._face_quad(pose):
			left = minf(left,p.x)
			right = maxf(right,p.x)
		var face_left := left
		var face_right := right
		if depth:
			for p in host.table._face_quad(Attachments.tucked(pose,depth,settings)):
				left = minf(left,p.x)
				right = maxf(right,p.x)
		if i == 0: first_left = left
		# A sheet extending away from this gap should never change it.
		elif left < face_left or previous_overhang:
			shift += maxf(0.,previous_right + 3.0*scale_unit - left)
		offsets.append(shift)
		previous_right = right
		previous_overhang = right > face_right
	if shift > 0.0:
		# Only widen gaps with a collision. In a crowded fan prioritize
		# keeping the outer faces reachable over adding the full gap.
		var camera: Camera3D = host.table.cam
		var width := get_viewport_rect().size.x
		var room := maxf(0.,width - 24.*scale_unit - (previous_right-first_left))
		var expansion := minf(shift,room)
		var center := (first_left + previous_right + expansion) * .5
		for i in row.size():
			var area: Rect2 = row[i].rect
			area.position.x += offsets[i]*(expansion/shift) + width*.5 - center
			var pose: Transform3D = row[i].pose
			var point := area.get_center()
			var plane := Plane(pose.basis.y.normalized(),pose.origin)
			pose.origin = plane.intersects_ray(camera.project_ray_origin(point),camera.project_ray_normal(point))
			row[i] = {"rect":area,"pose":pose}
	row.reverse() # The first fighter is the rightmost print.
	return row

func _set_slots() -> void:
	slots.clear()
	poses.clear()
	for entry in _fighter_row(model.deck):
		slots.append(entry.rect)
		poses.append(entry.pose)

func _place_captions() -> void:
	for j in labels.size():
		var i := 0 if j == 0 else slots.size()-1
		var corners: PackedVector2Array = host.table._face_quad(poses[i])
		var bottom := maxf(corners[2].y,corners[3].y)
		_place_label(labels[j],Vector2(slots[i].get_center().x,bottom+21*scale_unit))

func _bind_units() -> void:
	var row := []
	for j in slots.size():
		var i := slots.size()-1-j
		_bind_row(units[model.deck[i].map_id],slots[i],row)

func _bind_row(record: Dictionary, area: Rect2, row: Array) -> void:
	var card: MeshInstance3D = record.card
	if record.hit.has_meta("mirage"): record.hit.remove_meta("mirage")
	if card.has_meta("tucked"): card.remove_meta("tucked")
	HandMotion.bind_card(record.hit,card,row.size(),false,row)
	row.append({"rect":area,"mesh":card})

func _refresh_layout() -> void:
	if committed: return
	layout_pending = arriving or not held.is_empty() or inserting
	if layout_pending: return
	HandMotion.release_focus(host)
	# Preserve the original mesh, viewer-safe back, layer and ordering.
	var backs := rival.values()
	for i in backs.size():
		var rect := _rival_rect(float(i) - (backs.size()-1) * .5)
		var card: MeshInstance3D = backs[i]
		card.position = host.board._card_pose(rect,card.position.y).origin
	_set_slots()
	for i in slots.size(): _move(units[model.deck[i].map_id],poses[i])
	_bind_units()
	_place_captions()
	_layout_extras()
	_sync_hits()

func _caption(words: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = words
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size",maxi(12,roundi(font_size * scale_unit)))
	label.add_theme_color_override("font_color",Color("#fff4cb"))
	label.add_theme_color_override("font_outline_color",Color("#42210b"))
	label.add_theme_constant_override("outline_size",maxi(3,roundi(4 * scale_unit)))
	label.add_theme_color_override("font_shadow_color",Color("#f8b339c0"))
	label.add_theme_constant_override("shadow_outline_size",roundi(8 * scale_unit))
	label.add_theme_constant_override("shadow_offset_x",0)
	label.add_theme_constant_override("shadow_offset_y",0)
	add_child(label)
	return label

func _place_label(label: Label, at: Vector2) -> void:
	label.reset_size()
	label.position = (at - label.size*0.5).round()

func _fly(tween: Tween, mesh: MeshInstance3D, source: Rect2, i: int, flip: bool) -> void:
	if not tween: return
	var to := mesh.global_transform
	var from := to
	if source.has_area():
		from = Transform3D(Basis.from_scale(host.board.stock_scale()),host.table._project(source.get_center(),Layout.layer(i+1)))
	else:
		from.origin.y += 0.6
		from.origin.z += 1.7 if flip else -1.7
	var seconds: float = host.hover_preview.tuning.battle.formation_ms * 0.001
	Flight.play(tween,mesh,from,to,seconds,0.67,flip and source.has_area(),true,seconds*0.055*i)

func _piece(title: String, area: Rect2, goal: Transform3D) -> Dictionary:
	var art: String = model.cards[title].map_art
	var card: MeshInstance3D = host.board.place_card(area,art,goal.origin.y,Color.WHITE,Vector2.ZERO,actors,false,true)
	card.global_transform = goal
	card.set_meta("slot_pose",card.global_transform)
	var hit: Button = host._physical_hit(self,area,card,func(): pass)
	hit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var record := {"title":title,"card":card,"hit":hit}
	hit.gui_input.connect(_press.bind(record))
	FormationGlow.new().attach(host,card,hit)
	return record

func _move(record: Dictionary, goal: Transform3D, detached := false) -> void:
	var card: MeshInstance3D = record.card
	card.set_meta("slot_pose",goal)
	if Motion.skip_visuals(): card.global_transform = goal
	else:
		var ms: float = host.hover_preview.tuning.battle.slide_ms
		if card == returning:
			ms = host.hover_preview.tuning.battle.attachment_bench_ms if detached else FX.Feel.values.return_ms
		host.table._move_card_to(card,goal,ms*0.001,card == returning)

# A returning fighter can still be airborne when a shorter sheet tween
# ends. Keep the tuck in its parent's frame even as the fighter moves.
func _tuck(card: MeshInstance3D, depth: int, fresh: bool) -> void:
	var cfg: Dictionary = host.hover_preview.tuning.battle
	var local := Attachments.tucked(Transform3D.IDENTITY,depth,cfg)
	host.table._stop_card_motion(card)
	if card.transform.is_equal_approx(local): return
	if fresh or Motion.skip_visuals():
		card.transform = local
		return
	var motion := Motion.tween(card)
	card.set_meta("table_motion",motion)
	motion.tween_property(card,"transform",local,cfg.slide_ms*.001).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.finished.connect(func(): card.remove_meta("table_motion"))

# Each token and gear copy remains draggable. Stable owner matching lets
# a duplicate move without stealing the mesh of an existing attachment.
func _layout_extras(flight: Tween = null, insert_at := -1, previous_unit := -1) -> void:
	var pool := extras.duplicate()
	extras.clear()
	var bench := []
	for title in model.bench():
		for copy in model.available(title): bench.append(title)
	var bench_slots := _row(bench.size(),true)
	var row := []
	for index in range(-1,model.deck.size()):
		var owner_id = model.deck[index].map_id if index >= 0 else null
		var sheets := bench if index < 0 else Attachments.sheets(model.deck[index])
		for j in sheets.size():
			var title: String = sheets[j]
			var depth := sheets.size()-j
			var area: Rect2 = bench_slots[j].rect if index < 0 else slots[index]
			var goal: Transform3D = bench_slots[j].pose if index < 0 else Attachments.tucked(poses[index],depth,host.hover_preview.tuning.battle)
			var record := {}
			for old in pool:
				if old.title == title and old.owner_id == owner_id:
					record = old
					if old.card != returning: break
			var fresh := record.is_empty()
			if fresh: record = _piece(title,area,goal)
			else: pool.erase(record)
			record.depth = depth
			record.source = index
			record.owner_id = owner_id
			var card: MeshInstance3D = record.card
			if host.wear_history() and title not in Draft.TOKENS:
				var copy := sheets.slice(0,j).count(title)
				host.match_wear.bind_gear(record,owner_id if index >= 0 else 0,copy)
				Layout.TileStock.expose(card,model.cards[title].map_art,record.wear_slot,false)
				WearFinish.apply(card,record.wear_marks)
			var parent: Node3D = actors if index < 0 else units[owner_id].card
			if card.get_parent() != parent: card.reparent(parent)
			if index < 0:
				_bind_row(record,area,row)
				if fresh: _fly(flight,card,Rect2(),j,true)
				else: _move(record,goal,previous_unit >= 0)
			else:
				# The physical title is the only preview affordance in formation.
				Layout.TileStock.flatten(card)
				if record.hit.has_meta("fan_card"): record.hit.remove_meta("fan_card")
				for meta in ["hand_slot","formation_row"]:
					if card.has_meta(meta): card.remove_meta(meta)
				card.set_meta("tucked",true)
				host.hover_preview.register(record.hit,card,Layout.CARD_RATIO,model.cards[title].map_art)
				card.set_meta("slot_pose",goal)
				if index != insert_at: _tuck(card,depth,fresh)
			extras.append(record)
	for old in pool:
		host.card_hits.erase(old.hit)
		old.card.queue_free()
		old.hit.queue_free()
	for record in extras: move_child(record.hit,-1)
	for record in units.values(): move_child(record.hit,-1)
	if insert_at >= 0: _slide_under(insert_at,returning,false,insert_at == previous_unit)

# Sample the same path in either direction. At u=0 the sheet is tucked,
# at u=1 it is in the hand. Only change depth after clearing the side.
func _slide_under(index: int, incoming: MeshInstance3D, pulling := false, canceled := false) -> void:
	inserting = true
	var cfg: Dictionary = host.hover_preview.tuning.battle
	var owner: MeshInstance3D = units[model.deck[index].map_id].card
	var start := incoming.global_transform
	var rest := owner.global_transform if pulling else poses[index]
	var goal: Transform3D = incoming.get_meta("slot_pose")
	if pulling: goal = Attachments.tucked(rest,held.depth,cfg)
	var normal := rest.basis.y.normalized()
	var right := rest.basis.x.normalized()
	var width := rest.basis.x.length()*Layout.Stock.FACE_SIZE.x
	var camera_axis: Vector3 = host.table.cam.global_basis.z
	var caption: Label = labels[0] if index == 0 else labels.back() if index == poses.size()-1 else null
	var packet := [owner]
	for record in extras:
		if record.source == index and record.card != incoming: packet.append(record.card)
	var floor_height := 0.0
	for record in units.values() + extras:
		if record.card == incoming or record.card in packet: continue
		for pose in [record.card.global_transform,record.card.get_meta("slot_pose")]:
			floor_height = maxf(floor_height,normal.dot(pose.origin-rest.origin))
	var initial := {}
	var targets := {}
	var leftmost := 0.0
	var bottom := 0.0
	for card in packet:
		host.table._stop_card_motion(card)
		initial[card] = card.get_meta("slot_pose") if pulling else card.global_transform
		targets[card] = card.global_transform if pulling else card.get_meta("slot_pose")
		var offset: Vector3 = targets[card].origin-rest.origin
		bottom = minf(bottom,normal.dot(offset))
		if normal.dot(targets[card].origin-goal.origin) > 0:
			leftmost = minf(leftmost,right.dot(offset))
	var lift := camera_axis*(floor_height-minf(bottom,normal.dot(goal.origin-rest.origin))+0.08)/normal.dot(camera_axis)
	var tilt := deg_to_rad(cfg.attachment_tilt)
	var slide: float = width*cfg.attachment_slide*0.01
	var seconds: float = cfg.attachment_insert_ms*0.001
	if pulling: seconds = cfg.attachment_pull_ms*0.001
	elif canceled: seconds = cfg.attachment_cancel_ms*0.001
	if not pulling:
		var approach := right.dot(start.origin-rest.origin)
		if absf(approach) > width*0.08: exit_side = signf(approach)
	var update := func(u: float):
		if pulling and u >= 0.16: side_locked = true
		var side := exit_side
		var overlap: float = cfg.attachment_overlap*0.01
		var open := smoothstep(0.0,0.39+0.13*overlap,u)*(1.0-smoothstep(0.60-0.12*overlap,1.0,u))
		var raised := smoothstep(0.0,0.18+0.14*overlap,u)*(1.0-smoothstep(0.64-0.12*overlap,1.0,u))
		var shift := lift*raised
		var turn := Basis(rest.basis.z.normalized(),side*tilt*open)
		# Pivot about the far edge so even the lowest covering print clears.
		var pivot := rest.origin + right*(leftmost-width*0.5 if side > 0 else width*0.5)
		var away := -right*side*slide*open
		if caption: caption.modulate.a = 1.0-raised
		for card in packet:
			var target: Transform3D = targets[card]
			var pose: Transform3D = target.interpolate_with(initial[card],smoothstep(0.64,1.0,u))
			if normal.dot(target.origin-goal.origin) > 0:
				pose.origin = pivot + turn*(pose.origin-pivot) + away
				pose.basis = turn*pose.basis
			pose.origin += shift
			card.global_transform = pose
		var grip := start
		if pulling and host.table.map_drag_card == incoming:
			host.table._update_hold()
			grip = incoming.global_transform
		var sheet := goal
		# Preserve the exposed title's vertical offset through the side exit.
		var edge := side*(width*1.05-slide+absf(bottom)) + (leftmost if side < 0 else 0.0)
		sheet.origin += shift + right*(edge-right.dot(goal.origin-rest.origin))*smoothstep(0.08,0.40+0.09*overlap,u)
		var gap := normal.dot(rest.origin-goal.origin)+Attachments.PITCH+0.04+(width-leftmost)*sin(tilt)
		sheet.origin += normal*gap*smoothstep(0.48-0.06*overlap,0.60+0.12*overlap,u)
		var blend := smoothstep(0.60-0.08*overlap,1.0,u)
		sheet = sheet.interpolate_with(grip,blend)
		# Measure the low corner against the moving, tilted face. The rest
		# plane misses the raised edge, especially during a quick release.
		if u > 0.55 and u < 1.0:
			var plane := owner.global_basis.orthonormalized()
			var slope: float = host.table._low_edge_depth(plane.inverse()*sheet.basis)
			var clearance := Attachments.PITCH + Layout.TileStock.rim_lift(owner) + slope
			var delta := clearance - plane.y.dot(sheet.origin-owner.global_position)
			var weight := smoothstep(0.55,0.60,u)*(1.0-smoothstep(0.91,1.0,u))
			sheet.origin += plane.y*maxf(0,delta)*weight
		incoming.global_transform = sheet
	update.call(0.0 if pulling else 1.0)
	var motion := Motion.tween(self)
	motion.tween_method(update,0.0 if pulling else 1.0,1.0 if pulling else 0.0,seconds)
	motion.finished.connect(func():
		inserting = false
		_update_actions()
		if pending_release.is_valid():
			var release := pending_release
			pending_release = Callable()
			release.call())

func _sync_hits() -> void:
	for record in units.values() + extras:
		var area: Rect2 = host.hover_preview._footprint(record.card)
		record.hit.position = area.position
		record.hit.size = area.size

func _process(_delta: float) -> void:
	if layout_pending and held.is_empty() and not inserting and not arriving and not committed:
		_refresh_layout()
	if model and not arriving and not committed: _sync_hits()

func _allowed(record: Dictionary, index: int) -> bool:
	return index != record.source and model.attachment_error(record.title,index,record.source).is_empty()

func _update_actions() -> void:
	for record in units.values() + extras:
		var lit := false
		if held.is_empty() and not inserting:
			if record.has("id"): lit = model.deck.size() > 1
			else:
				lit = record.source >= 0
				for i in model.deck.size():
					if _allowed(record,i): lit = true
		elif held.has("id"): lit = record.has("id")
		elif not held.is_empty() and record.has("id"): lit = _allowed(held,_index(record.id))
		record.hit.set_meta("actionable",lit)
		record.hit.mouse_filter = Control.MOUSE_FILTER_STOP if held.is_empty() and not inserting else Control.MOUSE_FILTER_IGNORE
		record.hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if lit else Control.CURSOR_ARROW

func _index(id: int) -> int:
	for i in model.deck.size():
		if model.deck[i].map_id == id: return i
	return -1

func _press(event: InputEvent, record: Dictionary) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT: return
	if not can_lock_formation() or not record.hit.get_meta("actionable",false): return
	held = record
	press_x = event.global_position.x
	exit_side = -1.0
	side_locked = false
	HandMotion.release_focus(host)
	host.hover_preview.pickup()
	if held.card.get_parent() != actors: held.card.reparent(actors)
	var clearance := ROW_Y
	for pose in poses:
		clearance = maxf(clearance,pose.origin.y + host.table._low_edge_depth(pose.basis))
	host.table.begin_map_drag(held.card,event.global_position,clearance+0.06)
	Finish.set_held(held.card,true)
	if held.get("source",-1) >= 0 and not Motion.skip_visuals():
		_slide_under(held.source,held.card,true)
	_update_actions()

func _slot(at: Vector2) -> int:
	# Match the visible face at the overlap, giving the uppermost card
	# priority. During a reorder the empty gap still accepts its own unit.
	for i in poses.size():
		if host.table._pose_hit_depth(poses[i],at) < INF: return i
	return -1

func _slide(to: int) -> void:
	var preview := model.deck.duplicate()
	if to >= 0: preview.insert(to,preview.pop_at(_index(held.id)))
	var row := _fighter_row(preview)
	for i in preview.size():
		var record: Dictionary = units[preview[i].map_id]
		if record != held: _move(record,row[i].pose)

func _input(event: InputEvent) -> void:
	if held.is_empty(): return
	if event is InputEventMouseMotion and not held.has("id") and not side_locked:
		var dx: float = event.global_position.x-press_x
		if absf(dx) >= 4.0:
			exit_side = signf(dx)
			side_locked = true
	if event is InputEventMouseMotion and held.has("id"):
		var next := _slot(event.position)
		if next != target:
			target = next
			_slide(target)
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed):
		_release(Vector2.INF)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release(event.position)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not held.is_empty():
		_release(Vector2.INF)

func _release(at: Vector2) -> void:
	# A quick flick can end before the card has cleared the side.
	if inserting:
		pending_release = _release.bind(at)
		return
	host.table.end_map_drag(false)
	host.hover_preview.suspend_until_motion()
	returning = held.card
	Finish.set_held(held.card,false)
	var index := _slot(at)
	if held.has("id"):
		if index >= 0: model.deck.insert(index,model.deck.pop_at(_index(held.id)))
	elif index >= 0 and _allowed(held,index):
		var donor = held.owner_id
		if model.attach(held.title,index,held.source):
			held.owner_id = model.deck[index].map_id
			# A gear swap can transfer the receiving unit's old item back.
			for extra in extras:
				if extra.source == index and extra.title not in Draft.TOKENS and extra.title not in Draft.Gear.items(model.deck[index]):
					extra.owner_id = donor
	elif held.source >= 0:
		var bench := Layout.rect(_row_anchor(true),Vector2(1280,230)*scale_unit)
		if bench.has_point(at) and model.detach(held.title,held.source): held.owner_id = null
	var insert_at := -1
	if not Motion.skip_visuals() and not held.has("id") and held.owner_id != null:
		insert_at = _index(held.owner_id)
	var previous_unit: int = held.get("source",-1)
	_set_slots()
	for i in model.deck.size():
		var fighter: Dictionary = units[model.deck[i].map_id]
		if i == insert_at:
			# The insertion track owns this packet until it lands.
			fighter.card.set_meta("slot_pose",poses[i])
		elif held.has("id") or not fighter.card.get_meta("slot_pose").is_equal_approx(poses[i]):
			_move(fighter,poses[i])
	_bind_units()
	_place_captions()
	held = {}
	target = -1
	_layout_extras(null,insert_at,previous_unit)
	returning = null
	_sync_hits()
	_update_actions()

func can_lock_formation() -> bool:
	return not committed and not arriving and not inserting and held.is_empty() and model.lock_error().is_empty()

func lock_formation() -> void:
	if not can_lock_formation(): return
	committed = true
	locked.emit()

func gather_sources() -> Dictionary:
	var result := {}
	for id in units: result[id] = units[id].card.global_transform
	for id in rival: result[id] = rival[id].global_transform
	return result

func _exit_tree() -> void:
	if not held.is_empty() and is_instance_valid(host.table) and host.table.map_drag_card == held.card:
		host.table.end_map_drag(false)
