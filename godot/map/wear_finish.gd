extends RefCounted
## Front-only cosmetic snapshot. Reuse the existing stock and ink. Even the
## inspector (four extra fan uniforms) stays within 16 instance uniforms.
const Tile := preload("res://map/tile_stock.gd")
const MARKS := [&"battle_finish",&"scratch_a",&"scratch_b",&"scratch_c",&"chips_a",&"chips_b"]
const OIL := &"pickup_oil"
const STAMP := &"finish_pickup"
const FADE := &"finish_pickup_fade"
const ACTIVE := &"worn_face"
static var oil_seconds := 12.

static func configure(cfg: Dictionary) -> void:
	oil_seconds = maxf(.01,cfg.get("wear_oil_seconds",12.))
	RenderingServer.global_shader_parameter_set("oasis_battle_finish",Vector4(
		cfg.get("wear_strength",1.),cfg.get("wear_cloud",1.),cfg.get("wear_polish",1.),cfg.get("wear_length",1.)))
	RenderingServer.global_shader_parameter_set("oasis_battle_detail",Vector4(
		cfg.get("wear_chip_size",1.),cfg.get("wear_corner",1.),cfg.get("wear_oil",1.),oil_seconds))
	Tile.set_battle_lift(cfg.get("wear_corner",1.) * cfg.get("wear_strength",1.))

static func _visible(card: MeshInstance3D) -> bool:
	var seed_value = card.get_instance_shader_parameter("wear_seed")
	return seed_value != null and float(seed_value) >= 0.

static func clear(card: MeshInstance3D) -> void:
	if card.has_meta(ACTIVE):
		card.remove_meta(ACTIVE)
		for key in MARKS: card.set_instance_shader_parameter(key,Vector4.ZERO)
		Tile.set_battle_corners(card,Vector4.ZERO)
	if card.has_meta(STAMP):
		_stop_oil(card)
		card.remove_meta(STAMP)
		card.set_instance_shader_parameter(OIL,Vector4.ZERO)

static func _stop_oil(card: MeshInstance3D) -> void:
	if not card.has_meta(FADE): return
	var previous: Tween = card.get_meta(FADE)
	if previous.is_valid(): previous.kill()
	card.remove_meta(FADE)

# A stamp expires once, including on a preview copied halfway through its life.
static func oil(card: MeshInstance3D, uv := Vector2(.65,.72)) -> void:
	if _visible(card) and card.is_inside_tree():
		_start_oil(card,Vector4(uv.x,uv.y,Time.get_ticks_msec()*.001,oil_seconds))

static func _start_oil(card: MeshInstance3D, stamp: Vector4, copied := false) -> void:
	var left := stamp.w - (Time.get_ticks_msec()*.001 - stamp.z)
	if left <= 0.: return
	_stop_oil(card)
	card.set_meta(STAMP,stamp)
	card.set_instance_shader_parameter(OIL,Vector4(stamp.x,stamp.y,left/stamp.w,0.))
	var fade := card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	card.set_meta(FADE,fade)
	# A stationary Mirage sleeps. Give the copied residue only 64 redraws
	# over its entire fade and never wake the main table or an idle stage.
	var viewport := card.get_viewport() as SubViewport if copied else null
	var last := [ceili(left/stamp.w*64.)]
	fade.tween_method(func(amount: float):
		card.set_instance_shader_parameter(OIL,Vector4(stamp.x,stamp.y,amount,0.))
		if viewport and ceili(amount*64.) < last[0]:
			last[0] = ceili(amount*64.)
			if viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED:
				viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	, left/stamp.w,0.,left)
	fade.tween_callback(card.remove_meta.bind(STAMP))
	fade.tween_callback(card.remove_meta.bind(FADE))

static func copy_wear(source: MeshInstance3D, card: MeshInstance3D) -> void:
	clear(card)
	if not _visible(source): return
	if source.has_meta(ACTIVE):
		for key in MARKS: card.set_instance_shader_parameter(key,source.get_instance_shader_parameter(key))
		card.set_meta(ACTIVE,true)
		Tile.set_battle_corners(card,source.get_meta(Tile.BATTLE_CORNERS,Vector4.ZERO))
	if source.has_meta(STAMP): _start_oil(card,source.get_meta(STAMP),true)

# Each component stores an exact 24-bit integer. See battle_finish.gdshaderinc.
# U6 V6 angle5 length3 pressure2 visibility2. Zero represents an empty slot.
static func _scratch(line: Vector4, depth: float, visibility: float) -> int:
	var u := roundi(clampf(line.x,0.,1.)*63.)
	var v := roundi(clampf(line.y,0.,1.)*63.)
	var angle := roundi(fposmod(line.z,PI)*32./PI) & 31
	var span := clampi(roundi((line.w-.08)*20.),0,7)
	var pressure := roundi(clampf(depth,0.,1.)*3.)
	var shade := 3 if visibility > .5 else (2 if visibility > 0. else 1)
	return u | v << 6 | angle << 12 | span << 17 | pressure << 20 | shade << 22

# Edge2 along10 radius6 depth6. The card face is the reference on either seat.
static func _chip(hit: Vector4) -> int:
	var horizontal := minf(hit.y,1.-hit.y) < minf(hit.x,1.-hit.x)
	var edge := (0 if hit.y < .5 else 2) if horizontal else (3 if hit.x < .5 else 1)
	var along := clampi(roundi((hit.x if horizontal else hit.y)*1023.),0,1023)
	return edge | along << 2 | clampi(roundi(hit.z*1000.),1,63) << 12 | clampi(roundi(hit.w*63.),1,63) << 18

# Group contiguous flecks on the same edge for the draw budget. Preserve
# every original in history, so future impacts can still grow a tiny nick.
static func _clusters(chips: Array) -> Array:
	if chips.size() <= 8: return chips
	var result := []
	for hit: Vector4 in chips:
		var index := -1
		var nearest := INF
		for i in result.size():
			var old: Vector4 = result[i]
			if (_chip(old)&3) != (_chip(hit)&3): continue
			var d := absf(hit.x-old.x)+absf(hit.y-old.y)
			if d <= old.z+hit.z and d < nearest:
				index = i
				nearest = d
		if index == -1:
			result.append(hit)
		else:
			var center: Vector4 = result[index]
			center.z = maxf(center.z,nearest+hit.z)
			center.w = maxf(center.w,hit.w)
			result[index] = center
	if result.size() > 8:
		result.sort_custom(func(a,b): return a.w*a.z > b.w*b.z)
		result.resize(8)
	return result

static func apply(card: MeshInstance3D, profile: Dictionary) -> void:
	if profile.is_empty() or not _visible(card):
		clear(card)
		return
	var strokes: Array = profile.get("scratches",[])
	var chips := _clusters(profile.get("chips",[]))
	var order := range(strokes.size())
	if order.size() > 12:
		order.sort_custom(func(a,b): return profile.depths[a] > profile.depths[b])
		order.resize(12)
	var descriptors := [Vector4.ZERO,Vector4.ZERO,Vector4.ZERO,Vector4.ZERO,Vector4.ZERO]
	for i in order.size():
		var j: int = order[i]
		descriptors[i >> 2][i % 4] = _scratch(strokes[j],profile.depths[j],profile.visibility[j])
	for i in chips.size():
		descriptors[3+(i >> 2)][i % 4] = _chip(chips[i])
	for i in descriptors.size(): card.set_instance_shader_parameter(MARKS[i+1],descriptors[i])
	var cloud := minf(1.,profile.get("abrasion",0.)+.03*maxi(0,strokes.size()-12))
	card.set_instance_shader_parameter(MARKS[0],Vector4(cloud,profile.get("burnish",0.),order.size(),chips.size()))
	card.set_meta(ACTIVE,true)
	Tile.set_battle_corners(card,profile.get("corners",Vector4.ZERO))
