extends RefCounted

# Compare public snapshots only. Match repeated titles by ordinal, exactly as
# BattleView._equip does. A spent shield stays on its fighter through recoil.
const Stack = preload("res://map/attachment_stack.gd")
const L = preload("res://map_lab/layout.gd")
const Print = preload("res://map/order_erosion.gdshader")
const Grains = preload("res://map/token_grains.gdshader")
const Cloud = preload("res://map/battle_sand_cloud.gd")
const Loose = preload("res://map/token_particles.gdshader")
const AXIS := Vector2(0.33,1.0)
var changes := []
var effects := []
var cfg: Dictionary
var length := 0.0
var delay := 0.0
var discarded := []

static func _visible(frame: Dictionary) -> Dictionary:
	var units := {}
	for side in frame.snap:
		if side.charge: units[side.charge.uid] = side.charge
		if side.deck: units[side.deck.front().uid] = side.deck.front()
	return units

static func diff(before: Dictionary,after: Dictionary) -> Array:
	var old := _visible(before)
	var current := _visible(after)
	var result := []
	for uid in current:
		if not old.has(uid): continue
		var a := Stack.sheets(old[uid])
		var b := Stack.sheets(current[uid])
		if a != b: result.append([uid,a,b])
	return result

# Use only public casualties. Going underneath a returning fighter is not a death.
static func fallen(before: Dictionary, after: Dictionary) -> Dictionary:
	var visible := _visible(before)
	var result := {}
	for move in after.moves:
		if move.kind != "defeat" or not visible.has(move.uid): continue
		var titles := Stack.sheets(visible[move.uid])
		var tokens := titles.filter(func(title): return title in Stack.Draft.TOKENS)
		if tokens: result[move.uid] = tokens
	return result

static func _timeline(settings: Dictionary,lost: int,kept: int,added: int) -> Dictionary:
	var loss: float = settings.token_loss_ms+(lost-1)*settings.token_stagger_ms if lost else 0.
	var start: float = loss - settings.token_loss_ms*(1.-settings.token_close_start*.01) if lost else 0.
	var close: float = settings.token_close_ms if kept and lost else 0.
	var slide: float = settings.token_form_ms*(1.-settings.token_overlap*.01)
	var form: float = maxf(settings.token_form_ms,slide+settings.token_slide_ms)+(added-1)*settings.token_stagger_ms if added else 0.
	var settled := maxf(loss,start+close)
	return {"start":start,"close":close,"slide":slide,"settled":settled,"form":form,"total":settled+form}

static func duration(delta: Array,settings: Dictionary) -> float:
	var remaining: Array = delta[1].duplicate()
	var gained := 0
	for title in delta[2]:
		if title in remaining: remaining.erase(title)
		else: gained += 1
	return _timeline(settings,remaining.size(),delta[2].size()-gained,gained).total*.001

static func cascade_duration(n: int, settings: Dictionary) -> float:
	return (settings.token_loss_ms+(n-1)*settings.token_cascade_ms)*.001

func setup(view,before: Dictionary,after: Dictionary,settings: Dictionary,offset: float,departure := 0.) -> void:
	cfg = settings
	delay = offset
	var casualties := fallen(before,after)
	for uid in casualties:
		var mesh: MeshInstance3D = view.meshes[uid]
		var pose: Transform3D = view.previous_poses[uid]
		var prints: Dictionary = view._equip(mesh,uid,view._projected(pose),casualties[uid])
		var order := 0
		for card in prints.values():
			# The spent token stays on the table as the fighter turns over.
			card.top_level = true
			card.global_transform = Stack.tucked(pose,card.get_meta("depth"),view.timing)
			var e := _effect(card,view)
			discarded.append(e)
			var dissolve := func(t: float): _erode(e,t)
			view._motion_for(view).tween_method(dissolve,0.,1.,settings.token_loss_ms*.001).set_delay(departure+order*settings.token_cascade_ms*.001)
			order += 1
	for delta in diff(before,after):
		var uid: int = delta[0]
		var owner: MeshInstance3D = view.meshes[uid]
		var new_cards: Dictionary = view._equip(owner,uid,view._projected(owner.transform),delta[2])
		var goals := {}
		for key in new_cards: goals[key] = new_cards[key].position
		var depths := {}
		for key in new_cards: depths[key] = new_cards[key].get_meta("depth")
		var old_cards: Dictionary = view._equip(owner,uid,view._projected(owner.transform),delta[1])
		var lost := []
		var added := []
		var kept := []
		for key in old_cards:
			var card: MeshInstance3D = old_cards[key]
			if not new_cards.has(key): lost.append(_effect(card,view))
			else: kept.append([card,card.position,goals[key],depths[key]])
		for key in new_cards:
			if old_cards.has(key): continue
			var card: MeshInstance3D = new_cards[key]
			var beside: Vector3 = goals[key]
			beside.x = (1 if view.zones[uid].x == 0 else -1)*L.Stock.FACE_SIZE.x*cfg.token_offset*0.01
			beside.z = L.Stock.FACE_SIZE.y*cfg.token_vertical*0.01
			added.append([_effect(card),beside,goals[key]])
			card.hide()
		var times := _timeline(cfg,lost.size(),kept.size(),added.size())
		length = maxf(length,times.total*0.001)
		changes.append([lost,kept,added,times,owner,view.poses[uid].origin.y])
	if changes:
		sample(0.0)
		view._motion_for(view).tween_method(sample,0.0,length,length).set_delay(delay)

func _effect(card: MeshInstance3D, battle = null) -> Dictionary:
	var ink: ShaderMaterial = card.get_surface_override_material(0).duplicate()
	ink.shader = Print
	var grains := ShaderMaterial.new()
	grains.shader = Loose if battle else Grains
	for mat in [ink,grains]:
		mat.set_shader_parameter("span",L.Stock.FACE_SIZE*120.0)
		mat.set_shader_parameter("stock_size",L.Stock.FACE_SIZE)
		mat.set_shader_parameter("erosion_axis",AXIS)
		mat.set_shader_parameter("gust_seed",Vector2.ZERO)
	grains.set_shader_parameter("face_y",L.TileStock.FACE_Y)
	var batch: Node3D
	if battle:
		var cloud := Cloud.new()
		cloud.emitting = false
		var grid := Vector2i((Vector2(44,62)*sqrt(cfg.token_sand)).ceil())
		cloud.amount = maxi(1,grid.x*grid.y)
		grains.set_shader_parameter("grid",Vector2(grid).max(Vector2.ONE))
		cloud.lifetime = (cfg.token_loss_ms+cfg.token_linger_ms*cfg.token_life_scale)*0.001+0.12
		cloud.process_material = grains
		grains.set_shader_parameter("pitch",L.Stock.FACE_SIZE.y/float(maxi(grid.y,1))*cfg.attack_grain_size)
		grains.set_shader_parameter("under_card",true)
		grains.set_shader_parameter("source_print",ink.get_shader_parameter("print_art"))
		grains.set_shader_parameter("seconds",cfg.token_loss_ms*0.001/1.23)
		grains.set_shader_parameter("lifetime_max",cfg.token_linger_ms*cfg.token_life_scale*0.001)
		grains.set_shader_parameter("wind",cfg.token_flow)
		grains.set_shader_parameter("turbulence",cfg.token_swirl)
		grains.set_shader_parameter("opacity",cfg.token_opacity)
		grains.set_shader_parameter("color_time",cfg.token_gold_ms*0.001)
		grains.set_shader_parameter("fade_start",cfg.token_fade)
		grains.set_shader_parameter("spread",cfg.token_spread)
		battle.pieces.add_child(cloud)
		batch = cloud
	else:
		batch = _forming_batch(card,grains)
	batch.hide()
	var effect := {"card":card,"ink":ink,"batch":batch,"grains":grains,"shadow":L.TileStock.bind_erosion(card,ink),
		"battle":battle,"released":false,"complete":false}
	effects.append(effect)
	return effect

func _forming_batch(card: MeshInstance3D, grains: ShaderMaterial) -> MultiMeshInstance3D:
	# Formation runs backwards on the animation clock, with no loose tail.
	var batch := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = QuadMesh.new()
	mm.instance_count = roundi(650*cfg.token_sand)
	grains.set_shader_parameter("grain_size",cfg.attack_grain_size)
	grains.set_shader_parameter("drift",cfg.token_flow)
	batch.material_override = grains
	batch.multimesh = mm
	batch.extra_cull_margin = 4.0
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.add_child(batch)
	return batch

func _erode(e: Dictionary, amount: float) -> void:
	e.card.visible = amount < 1.0
	var partial := amount > 0 and amount < 1
	e.card.material_override = e.ink if partial else null
	L.TileStock.erode(e.ink,e.shadow,amount*1.23)
	e.grains.set_shader_parameter("progress",amount*1.23)
	if not e.battle:
		e.batch.visible = partial
		return
	if amount <= 0 or e.complete or not is_instance_valid(e.batch): return
	if cfg.token_sand <= 0 or cfg.token_linger_ms <= 0 or cfg.token_opacity <= 0: return
	var cloud: Cloud = e.batch
	var card: MeshInstance3D = e.card
	if not e.released:
		cloud.global_position = card.global_position
		cloud.show()
		cloud.configure(e.battle.host,L.Stock.FACE_SIZE.y*card.global_basis.z.length(),AXIS,Vector2.ZERO,cfg.token_cursor)
		cloud.under_prints(e.battle,card)
		e.released = true
	e.grains.set_shader_parameter("source_pose",cloud.global_transform.affine_inverse()*card.global_transform)
	e.complete = amount >= 1.0

func sample(seconds: float) -> void:
	var ms := (length+0.001 if is_equal_approx(seconds,length) else seconds)*1000
	for change in changes:
		var lost: Array = change[0]
		var kept: Array = change[1]
		var added: Array = change[2]
		var times: Dictionary = change[3]
		var owner: MeshInstance3D = change[4]
		for i in lost.size():
			_erode(lost[i],clampf((ms-i*cfg.token_stagger_ms)/cfg.token_loss_ms,0,1))
		var p := clampf((ms-times.start)/(times.close if lost and kept else cfg.token_form_ms),0,1)
		var blend := lerpf(p,smoothstep(0.,1.,p),cfg.token_close_ease)
		for item in kept:
			item[0].position = item[1].lerp(item[2],blend)
			if blend >= 1.0: item[0].set_meta("depth",item[3])
		var depth := kept.size()+lost.size()
		var settle: float = maxf(0.,depth-maxi(2,kept.size()+added.size()))*Stack.PITCH*(1.-blend)
		var lift := 0.
		for i in added.size():
			var t: float = ms-times.settled-i*cfg.token_stagger_ms
			var step := clampf(t/(times.form-(added.size()-1)*cfg.token_stagger_ms),0.,1.)
			lift = maxf(lift,sin(PI*step)*cfg.token_lift*.01*L.WORLD_CARD.y)
		for i in added.size():
			var t: float = ms-times.settled-i*cfg.token_stagger_ms
			var item: Array = added[i]
			_erode(item[0],1.0-clampf(t/cfg.token_form_ms,0,1))
			item[0].card.position = item[1].lerp(item[2],smoothstep(times.slide,times.slide+cfg.token_slide_ms,t))
			item[0].card.position.y -= lift/owner.global_basis.y.length()
		if ms > 0.: owner.position.y = change[5]+settle+lift

func clear() -> void:
	for e in discarded:
		if is_instance_valid(e.card):
			e.card.hide()
			e.card.top_level = false
	discarded.clear()
	for e in effects:
		if is_instance_valid(e.card):
			e.card.material_override = null
			L.TileStock.erode(e.ink,e.shadow,0.)
		if is_instance_valid(e.batch) and (not e.complete or e.battle.preview_origin >= 0):
			e.batch.hide()
			e.batch.queue_free()
	effects.clear()
	changes.clear()
	length = 0.0
	delay = 0.0
