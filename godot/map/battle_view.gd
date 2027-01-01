extends "res://battle_screen.gd"

# Keep the common replay transport, notes, event ink, sound and clock. Only
# the six slot surfaces and flights live on the physical Map table.
const L = preload("res://map_lab/layout.gd")
const Framing = preload("res://map/battle_transition.gd")
const Flight = preload("res://map/card_flight.gd")
const Equipment = preload("res://map/equipment.gd")
const WearFinish = preload("res://map/wear_finish.gd")
const History = preload("res://map/wear_history.gd")
var wear_ids := {}
const Attachments = preload("res://map/attachment_stack.gd")
const FALL_ANGLES := [-8.0, 6.0, 13.0, -12.0, 3.0]
const FALL_OFFSETS := [Vector2(-9,1), Vector2(10,-4), Vector2(-14,7), Vector2(12,3), Vector2(-4,-7)]

var host
var pieces := Node3D.new()
var showdown := preload("res://map/standard_handoff.gd").new()
var anchors := [[],[]]
var meshes := {}
var attached := {}
var poses := {}
var previous_poses := {}
var keys := {}
var zones := {}
var timing: Dictionary
var rival_layers := 0
var camera_tuning: Vector3
var camera_size: Vector2
var live_drops := {}
const Strike = preload("res://map/attack_motion.gd")
const Tokens = preload("res://map/battle_tokens.gd")
var tokens := Tokens.new()
var attack: Strike
var slams := []
var preview_origin := -1
var preview_time := 0.0
var preview_index := -1
var preview_wounds := []

# A pile can expose several rotated corners outside its top card. Keep the
# projected rectangle for event ink, but pick the physical faces for clicks.
class PileButton extends Button:
	var table
	var cards: Array[MeshInstance3D] = []

	func _has_point(point: Vector2) -> bool:
		for card in cards:
			if not is_instance_valid(card) or not card.is_visible_in_tree(): continue
			var pose := card.global_transform
			if pose.basis.y.y < 0:
				# Restore the upright face plane used by the picking helper.
				pose.origin.y -= L.TileStock.BACK_OFFSET
				pose.basis.x = -pose.basis.x
				pose.basis.y = -pose.basis.y
			if table._pose_hit_depth(pose,point+global_position) < INF: return true
		return false

func present_map(s, state: Dictionary, sources: Dictionary) -> void:
	host = s
	timing = s.hover_preview.tuning.battle
	s.hover_preview.tuning.battle_changed.connect(_stagger_changed)
	external_confirmation = true
	s.board.root.add_child(pieces)
	pieces.add_child(showdown)
	showdown.prepare(s,s.field_cards[s.rules.state.battle.at].mesh,s.rules.state.battle.attacker,self)
	_layout_table()
	for seat in 2:
		for unit in state.battle.frames[0].snap[seat].deck:
			var id: int = unit.map_id
			keys[unit.uid] = Vector2i(1,id) if seat == 1 and id < 0 else id
			if seat == 0: showdown.deck_depth = maxi(showdown.deck_depth,Attachments.sheets(unit).size())
			if seat == 1: rival_layers = maxi(rival_layers,Attachments.sheets(unit).size())
	present(state,state.labels,s.rules.state.combat,s.map_glossary)
	if not GameMotion.skip_visuals() and not sources.is_empty():
		_gather(sources)
	else:
		showdown.ready_pair()
	camera_tuning = _camera_tuning()
	camera_size = size
	host.battle_transition.focus(host,self)
	if not GameMotion.skip_visuals() and frames.size() > 1:
		auto_play = true
		_transport_state()
		_schedule_next()

func _exit_tree() -> void:
	_clear_attack()
	if is_instance_valid(pieces):
		pieces.hide()
		pieces.queue_free()

# Anchor in world space once before the camera eases in. Reading the screen
# again every frame would counteract the zoom and resize the cards.
func _layout_table() -> void:
	var center: Vector3 = host.field_cards[host.rules.state.battle.at].mesh.global_position
	center.y = L.CONTACT_Y
	var span := L.WORLD_CARD / L.Stock.FACE_SIZE
	var basis := Basis.from_scale(Vector3(span.x,1,span.y))
	for seat in 2:
		var side := 1 if seat == 0 else -1
		for zone in 3:
			var offset := Vector3((zone-1)*Framing.COLUMN_GAP*L.WORLD_CARD.x,0,Framing.ROW_GAP*L.WORLD_CARD.y)
			anchors[seat].append(Transform3D(basis,center+offset*side))

func _target(seat: int, zone: int, layer: int) -> Transform3D:
	var base: Transform3D = anchors[seat][zone]
	base.origin.y = L.layer(layer)
	if zone == 1: return base
	var delta := Vector2((layer*2)%5-2,layer%3-1)
	var angle := float((layer*3)%5-2)*0.64
	if zone == 2:
		delta = FALL_OFFSETS[layer%FALL_OFFSETS.size()]
		angle = FALL_ANGLES[layer%FALL_ANGLES.size()]
	var side := 1.0 if seat == 0 else -1.0
	base.origin += base.basis * Vector3(delta.x,0,delta.y) * (side*L.Stock.FACE_SIZE.y/180.0)
	base.basis = Basis(Vector3.UP,deg_to_rad(angle*side)) * base.basis
	return base

# Projection and the back-print return trip use the upright pose. Offset
# only the physical flip, both on the replay timeline and on a direct seek.
func _flipped_pose(pose: Transform3D) -> Transform3D:
	pose.origin.y += L.TileStock.BACK_OFFSET
	return pose

func _projected(pose: Transform3D) -> Rect2:
	var cam: Camera3D = host.table.cam
	var at := pose.origin + Vector3.UP*L.TileStock.FACE_Y
	var dx := pose.basis.x*L.Stock.FACE_SIZE.x*0.5
	var dz := pose.basis.z*L.Stock.FACE_SIZE.y*0.5
	var width := cam.unproject_position(at-dx).distance_to(cam.unproject_position(at+dx))
	var height := cam.unproject_position(at-dz).distance_to(cam.unproject_position(at+dz))
	return L.rect(cam.unproject_position(at),Vector2(width,height))

func exit_poses() -> Dictionary:
	var result := {}
	for uid in poses: result[keys[uid]] = poses[uid]
	return result

func exit_sources() -> Dictionary:
	var result := {}
	for uid in poses: result[keys[uid]] = _projected(poses[uid])
	return result

func defeated_ids() -> Array:
	var result := []
	for uid in zones:
		if zones[uid].y == 2: result.append(keys[uid])
	return result

func can_return_to_map() -> bool:
	return preview_origin < 0 and super.can_return_to_map() and not _motion_running()

func _new_wounds() -> Wounds:
	var layer := super._new_wounds()
	layer.map_screen = host
	layer.battle_meshes = meshes
	return layer

func _reading_hold() -> float:
	var hold: float = (timing.pre_charge_ms if step == 0 else timing.step_pause_ms) * 0.001
	# Timer.start(0) repeats its old wait. At zero advance next frame.
	return maxf(0.001,hold if speed == 1 else hold * (0.15/0.70))

func _seek(index: int, animate := true) -> void:
	if preview_origin >= 0 or host.resolving_motion: return
	if animate and index > step and _motion_running(): return
	# Board controls are rebuilt every step. Leave live physics on the card
	# and hand it to the new visible face (or the departing fighter).
	if animate and index == step + 1 and not GameMotion.skip_visuals():
		for row in slot_faces:
			for face in row:
				var layer := face.get_node_or_null("Wounds") as Wounds
				if layer and layer.drop_world:
					live_drops[layer.unit_id] = layer.drop_world
					layer.drop_world = null
	else:
		_clear_loose_sand()
	super._seek(index,animate)
	for unused in live_drops.values(): unused.queue_free()
	live_drops.clear()
	_sync_next()

func _wounds(card: Control, uid: int, amount: int) -> Wounds:
	var layer := super._wounds(card,uid,amount)
	if live_drops.has(uid):
		layer.resume_drop(live_drops[uid])
		live_drops.erase(uid)
	return layer

func _sync_next() -> void:
	next_button.disabled = preview_origin >= 0 or entrance_active or step >= frames.size()-1 or _motion_running()

func _camera_tuning() -> Vector3:
	return Vector3(timing.battle_angle,timing.zoom_percent,timing.attachment_up)

func _process(delta: float) -> void:
	super._process(delta)
	var reframe := camera_tuning != _camera_tuning() or camera_size != size
	if reframe and not host.resolving_motion and not entrance_active and not _motion_running():
		camera_tuning = _camera_tuning()
		camera_size = size
		host.battle_transition.reframe(host,self)
		_on_resize()
	_sync_next()
	# Once Return is committed, the table eases back to the original field.
	# Don't leave screen-space stats or inspection buttons behind.
	if host.resolving_motion and not entrance_active and step == frames.size()-1:
		hide()

func _fit() -> void:
	if frames.is_empty() or size.x < 10.0 or size.y < 10.0: return
	previous_poses = poses
	poses = {}
	zones = {}
	for mesh in meshes.values(): mesh.hide()
	for card in attached.values(): card.hide()
	super._fit()
	_show_wear(step)
	printed_size = slot_rects[0][1].size

func _show_wear(index: int) -> void:
	if not host.wear_history(): return
	var at: int = host.rules.state.battle.at
	WearFinish.apply(host.field_cards[at].mesh,host.match_wear.profile(-100-at,index))
	for uid in zones:
		if zones[uid].y == 2: continue
		WearFinish.apply(meshes[uid],host.match_wear.profile(wear_ids[uid],index))
	for card in attached.values():
		if card.visible and card.has_meta("wear_sheet"):
			var slot: Array = card.get_meta("wear_sheet")
			WearFinish.apply(card,host.match_wear.gear_profile(slot[0],slot[1],slot[2],index))

# Mount visible prints on the fighter itself. The gather, charge, strike
# and retreat can move the entire packet without a second set of tweens.
func _equip(mesh: MeshInstance3D, uid: int, rect: Rect2, group: Array) -> Dictionary:
	var prints := {}
	var copies := {}
	var depth := group.size()
	for title in group:
		var key := "%s/%s" % [uid,title]
		var copy := int(copies.get(title,0))
		if copy: key += "/%d" % copy
		copies[title] = copy+1
		if not attached.has(key):
			var art: String = host.rules.state.combat[title].map_art
			var card: MeshInstance3D = host.board.place_card(rect,art,L.CONTACT_Y,Color.WHITE,Vector2.ZERO,mesh)
			host.board.cast_on_stack(card)
			attached[key] = card
		attached[key].set_meta("depth",depth)
		if host.wear_history() and wear_ids.has(uid):
			var id: int = wear_ids[uid]
			attached[key].set_meta("wear_sheet",[id,title,copy])
			var profile: Dictionary = host.match_wear.gear_profile(id,title,copy,step)
			if title not in Attachments.Draft.TOKENS or not profile.is_empty():
				L.TileStock.expose(attached[key],host.rules.state.combat[title].map_art,host.match_wear.gear_slot(id,title,copy),false)
			if title in Attachments.Draft.TOKENS: WearFinish.apply(attached[key],profile)
		_position_attachment(attached[key])
		attached[key].show()
		prints[key] = attached[key]
		depth -= 1
	return prints

func _position_attachment(card: MeshInstance3D) -> void:
	var depth: int = card.get_meta("depth")
	var unit: MeshInstance3D = card.get_parent()
	card.global_transform = Attachments.tucked(unit.global_transform,depth,timing)

func _stagger_changed() -> void:
	if entrance_active: return # _finish_entrance applies the current layout.
	if showdown.phase==1: showdown.ready_pair()
	if preview_origin >= 0:
		preview_refresh()
		return
	for card in attached.values():
		if card.visible and not card.top_level: _position_attachment(card)

# _fit in BattleScreen creates these in seat and zone order. Replace each
# placeholder with a projected slot, retaining anchors for ink and notes.
func _slot(seat: int, zone: int, _rect: Rect2, side: Dictionary) -> void:
	var units: Array
	match zone:
		0: units = side.deck
		1: units = [side.charge] if side.charge else []
		2: units = side.grave
	var rect := _projected(anchors[seat][zone])
	for i in units.size():
		var unit: Dictionary = units[i]
		var uid: int = unit.uid
		wear_ids[uid] = History.card_id(unit)
		var layer := units.size()-i-1 if zone == 0 else i
		var target := _target(seat,zone,layer)
		var group := Attachments.sheets(unit) if i == 0 and zone != 2 else []
		if seat==0 and group.size()>showdown.deck_depth and showdown.phase==1:
			showdown.deck_depth = group.size()
			showdown.ready_pair()
		# Reserve two thin sheets in advance so gaining a token does not
		# bounce the owner. Only deeper stacks need additional clearance.
		if zone != 2 and i == 0:
			target.origin.y += maxi(2,group.size()) * Attachments.PITCH + L.TileStock.FIELD_THICKNESS
		if not keys.has(uid):
			# Tokens summoned mid-fight share the rules' -1 sentinel.
			keys[uid] = Vector2i(seat,-1000-uid)
		if not meshes.has(uid):
			var art: String = host.rules.state.cards[unit.name].art
			var mesh: MeshInstance3D = host.board.place_card(rect,art,L.CONTACT_Y,Color.WHITE,Vector2.ZERO,pieces)
			host.board.cast_on_stack(mesh)
			meshes[uid] = mesh
		if zone == 2:
			WearFinish.clear(meshes[uid])
			L.TileStock.flatten(meshes[uid])
			meshes[uid].set_instance_shader_parameter("wear_seed",-1.)
		else:
			var id: int = unit.get("map_id",uid)
			L.TileStock.expose(meshes[uid],host.rules.state.cards[unit.name].art,id,i == 0)
		poses[uid] = target
		zones[uid] = Vector2i(seat,zone)
		meshes[uid].set_meta("layer",layer)
		meshes[uid].transform = Flight.turned(_flipped_pose(target),1.0,L.CONTACT_Y) if zone == 2 else target
		meshes[uid].show()
		if not group.is_empty(): _equip(meshes[uid],uid,rect,group)
		if layer == units.size()-1: rect = _projected(target)
	slot_rects[seat][zone] = rect
	var face := PileButton.new()
	face.table = host.table
	for unit in units: face.cards.append(meshes[unit.uid])
	board.add_child(face)
	slot_faces[seat].append(face)
	face.position = rect.position
	face.size = rect.size
	face.flat = true
	face.focus_mode = Control.FOCUS_NONE
	for mode in ["normal","hover","pressed","disabled","hover_pressed"]:
		face.add_theme_stylebox_override(mode,StyleBoxEmpty.new())
	if units.is_empty():
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return
	var top: Dictionary = units.back() if zone == 2 else units.front()
	face.set_meta("visible_uid",top.uid)
	face.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if zone == 1:
		face.pressed.connect(_inspect.bind(top,seat))
	else:
		face.pressed.connect(_pile.bind(zone,seat))
	face.accessibility_name = "%s %s" % [player_names[seat],ZONES[zone]]
	if zone == 2:
		face.tooltip_text = "%d defeated" % units.size()
		return
	var gear := Equipment.items(top)
	var health := "%d/%d" % [maxi(0,top.pow-top.dmg),top.pow]
	var details := [top.name,health + " HP"]
	details.append_array(gear)
	if top.sh: details.append("%d Shield" % top.sh)
	if top.arm: details.append("%d Might" % top.arm)
	face.tooltip_text = " · ".join(details)
	if top.dmg: _wounds(face,top.uid,top.dmg)

func _gather(sources: Dictionary) -> void:
	entrance_active = true
	entrance_started = true
	_set_entrance_controls(true)
	board.hide()
	var compress: float = timing.deck_compress_ms * 0.001
	var gather: float = timing.gather_ms * 0.001
	var drop: float = timing.deck_drop_ms * 0.001
	var landing := compress + gather + drop
	_motion_for(self).tween_method(showdown.gather,0.,1.,gather+drop).set_delay(compress)
	_deck_impact(showdown._spot(showdown.attacker),landing)
	for seat in 2:
		var deck: Array = frames[0].snap[seat].deck
		if deck.is_empty(): continue
		# Share the whole stagger window across the pile. Even unequal
		# armies finish assembling at exactly the same time.
		var window: float = gather * timing.gather_stagger * 0.01 if deck.size() > 1 else 0.
		for i in deck.size():
			var uid: int = deck[i].uid
			var unit: MeshInstance3D = meshes[uid]
			var goal: Transform3D = poses[uid]
			var raised := goal
			raised.origin.y += 0.36
			var start: Transform3D = sources.get(keys[uid],raised)
			if seat == 1: start = _flipped_pose(start)
			var layer := deck.size()-1-i
			var offset := window * layer / maxi(1,deck.size()-1)
			var track := _motion_for(self)
			var flight := _gather_pose.bind(unit,start,raised,0.34+0.05*layer,seat==1)
			flight.call(0.)
			track.tween_method(flight,0.,1.,gather-window).set_delay(compress+offset)
			track.tween_property(unit,"global_transform",goal,drop).set_delay(window-offset).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			# Restore the local lineup's exposed sheets for compression.
			# The rival enters with a single back per unit, never its gear.
			if seat == 0:
				var sheets := _equip(unit,uid,_projected(start),Attachments.sheets(deck[i]))
				for card in sheets.values():
					var collapse := _motion_for(self)
					collapse.tween_property(card,"position",Vector3(0,card.position.y,0),compress).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
					collapse.tween_callback(card.hide)
			if i == 0: _reveal_attachments(unit,landing,seat == 0)
		_deck_impact(anchors[seat][0].origin,landing)

func _gather_pose(t: float, unit: MeshInstance3D, start: Transform3D, raised: Transform3D, arc: float, rival: bool) -> void:
	var pose := Flight.pose_at(start,raised,t,arc,rival,rival)
	# Bring the rival back inward during its turn. The lifted corner
	# otherwise leaves the top of the viewport as the lens closes in.
	if rival: pose.origin.z += 0.24 * L.WORLD_CARD.y * pow(sin(PI*t),2)
	unit.global_transform = pose

func _deck_impact(point: Vector3, delay: float) -> void:
	var life: float = timing.deck_puff_ms * 0.001
	var power: float = timing.deck_puff * 0.015
	if life <= 0 or power <= 0: return
	var cfg := attack_settings().duplicate()
	cfg.attack_dust_lifetime = life
	cfg.attack_grain_lifetime = life
	cfg.attack_shake_duration = 0.
	var fx := Strike.FX.new()
	fx.setup(pieces,null,cfg)
	slams.append(fx)
	var cloud := func(t: float): fx.impact(point,t,power,true)
	_motion_for(self).tween_method(cloud,0.,life,life).set_delay(delay)

func _reveal_attachments(unit: MeshInstance3D, delay: float, compressing := false) -> void:
	for card in attached.values():
		if card.get_parent() != unit or not card.visible: continue
		var end: Vector3 = card.position
		if not compressing: card.hide()
		var reveal := func(t: float):
			card.show()
			card.position = Vector3(end.x*t,end.y,end.z*t)
		_motion_for(self).tween_method(reveal,0.0,1.0,timing.extend_ms*0.001).set_delay(delay).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func _finish_entrance() -> void:
	super._finish_entrance()
	if is_instance_valid(showdown): showdown.ready_pair()
	_clear_attack()
	host.battle_transition.reframe(host,self)
	board.show()
	_fit()

func _damage_time(frame: Dictionary) -> float:
	if frame.kind != "Fight": return _impact_time(frame)
	return _impact_time(frame) + Strike.pause_time(host.hover_preview.tuning.attack,Strike.force(frame))

# The Map animates physical sheets instead of the flat replay's fragments.
func _token_fragments(_kind: String,_seat: int,_zone: int,_index: int,_delay: float) -> void:
	pass

func _impact_time(frame: Dictionary) -> float:
	return Strike.impact_time(host.hover_preview.tuning.attack) if frame.get("kind") == "Fight" else ABILITY_CONTACT

# The resolver has already cleared the defeated unit's damage and replaced
# its slot. Finish dissolving the old markers on that exact projected face.
func _departure_delay(before: Dictionary, old: Dictionary, after: Dictionary, animate := false) -> float:
	var slam := _slam_time(after)
	var delay := slam
	for move in after.moves:
		if move.kind not in ["defeat","save"] or not old.has(move.uid): continue
		var slot: Vector2i = old[move.uid]
		var side: Dictionary = before.snap[slot.x]
		var unit = side.charge if slot.y == 1 else side.deck.front()
		if not unit or unit.uid != move.uid or not unit.dmg: continue
		delay = maxf(delay,slam+Wounds.removal_seconds(unit.dmg,timing.cube_sand_ms))
		if not animate: continue
		var origin := _projected(previous_poses[move.uid])
		var anchor := Control.new()
		anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		anchor.position = origin.position
		anchor.size = origin.size
		ghosts.add_child(anchor)
		var layer := _wounds(anchor,move.uid,unit.dmg)
		layer.set_counts(unit.dmg,0,slam,_motion_rate())
		wound_tracks.append(layer)
	return delay

func _animate_moves(before: Dictionary, after: Dictionary) -> void:
	var old := _places(before)
	for seat in 2:
		_physical_changes(before,after,seat,before.snap[seat],after.snap[seat])
	var delay := _departure_delay(before,old,after,true)
	# Changes on an already exposed fighter belong to BattleTokens.
	# A newly uncovered fighter extends its whole packet once.
	for uid in _promoted(before,after):
		var arrival: float = delay + timing.charge_ms*0.001
		if after.kind == "Casualties" and not old.has(uid): arrival += timing.defeat_ms*0.00065
		_reveal_attachments(meshes[uid],arrival)
	var grave_count := [0,0]
	var clash: bool = after.kind == "Fight"
	var bottomed := {}
	for move in after.moves:
		if move.to == "deck_bottom": bottomed[move.uid] = true
	for uid in poses:
		var slot: Vector2i = zones[uid]
		var start: Transform3D = previous_poses.get(uid,poses[uid])
		var end: Transform3D = poses[uid]
		var mesh: MeshInstance3D = meshes[uid]
		if slot.y == 2:
			if old.has(uid) and old[uid].y != 2:
				_slam(mesh,start,_slam_time(after))
				Flight.play(_motion_for(self),mesh,start,_flipped_pose(end),timing.defeat_ms*0.001,1.0,true,false,delay+grave_count[slot.x]*0.10)
				grave_count[slot.x] += 1
		elif not old.has(uid) or slot != old[uid] or (slot.y == 0 and not start.is_equal_approx(end)):
			var seconds: float = timing.charge_ms*0.001
			var wait := delay
			if not old.has(uid):
				start.origin.y += 0.88
				if after.kind == "Casualties":
					wait += timing.defeat_ms*0.00065
					mesh.hide()
					_motion_for(self).tween_callback(mesh.show).set_delay(wait)
			var arc := 0.7 if old.get(uid,slot) != slot else 0.0
			if uid in bottomed:
				_tuck(mesh,start,end,slot.x,seconds,wait)
			else:
				Flight.play(_motion_for(self),mesh,start,end,seconds,arc,false,false,wait)
			var face: Button = slot_faces[slot.x][slot.y]
			if face.get_meta("visible_uid",-1) == uid:
				face.modulate.a = 0
				_motion_for(face).tween_property(face,"modulate:a",1.0,seconds*0.24).set_delay(wait+seconds*0.76)
	var settings := attack_settings()
	var start_tokens := Strike.duration(settings,Strike.force(after)) if clash else _impact_time(after)
	if not clash and after.moves: start_tokens = delay+timing.charge_ms*0.001
	tokens.setup(self,before,after,settings,start_tokens,delay)
	if host.wear_history() and clash:
		_show_wear(step-1)
		_motion_for(self).tween_callback(_show_wear.bind(step)).set_delay(_impact_time(after))
	if clash: _strike(before,after)
	_draw_ink(after,_places(after,before),true)
	if clash: _sound_at("clash",_impact_time(after))
	elif grave_count[0]+grave_count[1]>0: _sound_at("ko",delay+timing.defeat_ms*0.00085)
	elif after.events.any(func(event): return event.kind == "hit"): _sound_at("hit",ABILITY_CONTACT)

func _strike(before: Dictionary, after: Dictionary) -> void:
	attack = Strike.new()
	attack.setup(self,before,after,attack_settings())
	attack.sample(0.0)
	_motion_for(self).tween_callback(showdown.gust).set_delay(_impact_time(after))
	var seconds := preview_duration(step)
	_motion_for(self).tween_method(attack.sample,0.0,seconds,seconds)

func _slam_time(frame: Dictionary) -> float:
	if frame.kind != "Casualties" or not frame.moves.any(func(move): return move.kind == "defeat"): return 0.0
	var cfg: Dictionary = host.hover_preview.tuning.attack
	return cfg.slam_on*cfg.slam_ms*0.001

func _slam(mesh: MeshInstance3D, start: Transform3D, seconds: float) -> void:
	if seconds <= 0: return
	var cfg := attack_settings().duplicate()
	var fx := Strike.FX.new()
	fx.setup(pieces,host.table.cam if slams.is_empty() else null,cfg)
	slams.append(fx)
	var lift: float = L.WORLD_CARD.y*cfg.slam_lift*0.01
	var drop := func(t: float):
		var rise := smoothstep(0,0.56,t)
		mesh.position = start.origin + Vector3.UP*lift*(rise-pow(smoothstep(0.56,1,t),2))
	var cloud := func(t: float): fx.impact(start.origin,t,cfg.slam_force*0.8,true)
	var track := _motion_for(self)
	track.tween_method(drop,0.0,1.0,seconds)
	track.tween_method(cloud,0.0,fx.lifetime(),fx.lifetime())

func _clear_attack() -> void:
	tokens.clear()
	if attack:
		attack.clear()
		attack = null
	for fx in slams: fx.dispose()
	slams.clear()

func _cancel_motion() -> void:
	_clear_attack()
	preview_index = -1
	preview_wounds.clear()
	super._cancel_motion()

var preview_effect := "All"

func attack_settings() -> Dictionary:
	var settings: Dictionary = host.hover_preview.tuning.attack
	if preview_origin < 0 or preview_effect == "All": return settings
	var copy := settings.duplicate()
	if preview_effect != "Camera":
		copy.attack_shake = 0
		copy.attack_zoom = 0
	if preview_effect != "Dust": copy.attack_dust = 0
	if preview_effect != "Sand": copy.attack_grains = 0
	if preview_effect != "Skid": copy.attack_skid = 0
	return copy

func _promoted(before: Dictionary, after: Dictionary) -> Array:
	var exposed := Tokens._visible(before)
	var promoted := []
	var current := Tokens._visible(after)
	for uid in current:
		if not exposed.has(uid) and not Attachments.sheets(current[uid]).is_empty():
			promoted.append(uid)
	return promoted

func preview_duration(index: int) -> float:
	var cfg := attack_settings()
	var duration := _base_duration(index,cfg)
	if index > 0:
		var wait := _departure_delay(frames[index-1],_places(frames[index-1]),frames[index])
		if not _promoted(frames[index-1],frames[index]).is_empty():
			if frames[index].kind == "Casualties":
				duration += timing.extend_ms * 0.001
			else:
				duration = maxf(duration,(timing.charge_ms + timing.extend_ms)*0.001)
		var changes := Tokens.diff(frames[index-1],frames[index])
		if changes:
			var begin := Strike.duration(cfg,Strike.force(frames[index])) if frames[index].kind == "Fight" else _impact_time(frames[index])
			if frames[index].kind != "Fight" and frames[index].moves: begin = wait+timing.charge_ms*0.001
			for change in changes:
				duration = maxf(duration,begin+Tokens.duration(change,cfg))
		for cards in Tokens.fallen(frames[index-1],frames[index]).values():
			duration = maxf(duration,wait+Tokens.cascade_duration(cards.size(),cfg))
	return duration

func _base_duration(index: int,cfg: Dictionary) -> float:
	if frames[index].kind == "Fight":
		var tail := maxf(cfg.attack_grain_lifetime,maxf(cfg.attack_dust_lifetime,cfg.attack_shake_duration))
		return maxf(Strike.duration(cfg,Strike.force(frames[index]))+maxf(0,cfg.attack_skid_lifetime-(cfg.settle_ms+(1.0-cfg.attack_skid_start*0.01)*cfg.return_ms)*0.001),Strike.impact_time(cfg)+tail)
	if frames[index].kind != "Casualties": return timing.charge_ms*0.001+0.1
	return _slam_time(frames[index])+(timing.cube_sand_ms+timing.defeat_ms+timing.charge_ms)*0.001+0.24

# Use the same tracks for the lab and real battles. A backwards scrub rebuilds
# from the prior public snapshot, without asking the resolver to act again.
const BattleSandCloud = preload("res://map/battle_sand_cloud.gd")

func _clear_loose_sand() -> void:
	for child in pieces.get_children():
		if child is BattleSandCloud:
			child.hide()
			child.queue_free()

func preview_seek(index: int, seconds: float) -> void:
	if preview_origin < 0:
		preview_origin = step
		_pause_playback()
	if preview_index != index or seconds < preview_time:
		_clear_loose_sand()
		super._seek(index-1,false)
		super._seek(index,false)
		_clear(ink_layer)
		var audible := play_sounds
		play_sounds = false
		_animate_moves(frames[index-1],frames[index])
		play_sounds = audible
		_set_entrance_controls(true)
		preview_index = index
		preview_time = 0.0
		preview_wounds = wound_tracks.duplicate()
		for track in motion_tracks:
			track.pause()
			track.set_speed_scale(1.0)
	for track in motion_tracks:
		if track.is_valid() and not track.custom_step(seconds-preview_time): track.kill()
	for layer in preview_wounds:
		if is_instance_valid(layer) and layer.animated:
			layer.draw_at(seconds)
			layer.set_process(false)
	preview_time = seconds

func preview_refresh() -> void:
	if preview_origin < 0: return
	preview_index = -1
	preview_seek(step,minf(preview_time,preview_duration(step)))

func preview_end() -> void:
	if preview_origin < 0: return
	var original := preview_origin
	_clear_loose_sand()
	preview_origin = -1
	super._seek(original,false)
	_set_entrance_controls(false)
	_sync_next()

# Tactician and Sand Sailor put a card underneath the deck, not through it.
func _tuck(mesh: MeshInstance3D, start: Transform3D, end: Transform3D, seat: int, seconds: float, delay: float) -> void:
	var clear := end
	clear.origin.x += end.basis.x.length()*L.Stock.FACE_SIZE.x*(1.10 if seat == 0 else -1.10)
	var motion := _motion_for(self)
	Flight.play(motion,mesh,start,clear,seconds*0.55,0.34,false,false,delay)
	motion.tween_property(mesh,"transform",end,seconds*0.60).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
