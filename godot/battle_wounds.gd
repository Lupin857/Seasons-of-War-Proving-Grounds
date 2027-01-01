extends TextureRect

# The shared wound clock drives both physical Map stock and legacy flat cards.
static var block_mesh: ArrayMesh
static var block_material: ShaderMaterial
static var shadow_mesh: QuadMesh
static var shadow_material: ShaderMaterial

var surface: SubViewport
var camera: Camera3D
var battle_meshes: Dictionary
var markers: Node3D
var wood: ShaderMaterial
const TileStock = preload("res://map/tile_stock.gd")
var scatter: Array[int] = []
var cubes: Array[Dictionary] = []
var unit_id := 0
var face_size := Vector2.ZERO
var side := 1.0
var count := 0
var clock := 0.0
var rate := 1.0
var target_global := Vector2.INF
var animated := false
var map_screen: Control
const WoundSand = preload("res://map/wound_sand.gd")
var erosion: WoundSand
const Drop = preload("res://map/wound_drop.gd")
var drop_world: Drop
var settled: Array[Transform3D] = []
var landings: Dictionary
var hit_seed: int

func removal_duration(amount: int) -> float:
	return removal_seconds(amount,map_screen.hover_preview.tuning.battle.cube_sand_ms)

static func removal_seconds(amount: int, sand_ms: float) -> float:
	if amount <= 0: return 0.0
	return sand_ms * 0.001 + minf(0.12, 0.028 * (amount - 1))

func _assets() -> void:
	if block_mesh: return
	block_mesh=_beveled_cube()
	block_material=preload("res://map/wound_finish.gd").material()
	shadow_mesh=QuadMesh.new()
	shadow_mesh.size=Vector2.ONE
	shadow_material=ShaderMaterial.new()
	shadow_material.shader=Shader.new()
	shadow_material.shader.code="""
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float strength=.55;
void fragment() {
	float blur=1.0-smoothstep(.14,.50,length(UV-vec2(.5)));
	ALBEDO=vec3(.07,.035,.014);
	ALPHA=strength*blur;
}
"""

static func _polygon(surface:SurfaceTool, vertices:Array, normal:Vector3) -> void:
	for i in range(1,vertices.size()-1):
		var a:Vector3=vertices[0]
		var b:Vector3=vertices[i]
		var c:Vector3=vertices[i+1]
		var tri:=[a,c,b] if (b-a).cross(c-a).dot(normal)>0 else [a,b,c]
		for point in tri:
			surface.set_normal(normal)
			surface.add_vertex(point)

static func _beveled_cube() -> ArrayMesh:
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner:=.45
	var axes:=[Vector3.RIGHT,Vector3.UP,Vector3.BACK]
	for axis in 3:
		var a:Vector3=axes[axis]
		var b:Vector3=axes[(axis+1)%3]
		var c:Vector3=axes[(axis+2)%3]
		for sign_a:float in [-1,1]:
			var center:=a*.5*sign_a
			_polygon(surface,[center-b*inner-c*inner,center+b*inner-c*inner,center+b*inner+c*inner,center-b*inner+c*inner],a*sign_a)
			for sign_b:float in [-1,1]:
				var edge_a:=center+b*inner*sign_b
				var edge_b:=a*inner*sign_a+b*.5*sign_b
				_polygon(surface,[edge_a-c*inner,edge_a+c*inner,edge_b+c*inner,edge_b-c*inner],(a*sign_a+b*sign_b).normalized())
	for x:float in [-1,1]:
		for y:float in [-1,1]:
			for z:float in [-1,1]:
				var corner:=Vector3(x,y,z)
				_polygon(surface,[corner*Vector3(.5,inner,inner),corner*Vector3(inner,.5,inner),corner*Vector3(inner,inner,.5)],corner.normalized())
	surface.index()
	return surface.commit()

func setup(uid: int, footprint: Vector2, wounds: int) -> void:
	_assets()
	unit_id=uid
	face_size=footprint
	side=clampf(footprint.x*.12,5.0,18.0)
	var overhead:=ceilf(side*6)
	position=Vector2(-side,-overhead)
	size=Vector2(footprint.x+side*2,footprint.y+overhead+side)
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode=TextureRect.STRETCH_SCALE
	if battle_meshes.has(uid):
		if not wood:
			wood = ShaderMaterial.new()
			wood.shader = preload("res://map/wound_sand.gdshader")
			wood.set_shader_parameter("relief",block_material.get_shader_parameter("relief"))
		var card: MeshInstance3D = battle_meshes[uid]
		var tuning = map_screen.hover_preview.tuning
		if tuning is Object and tuning.has_signal("battle_changed"):
			tuning.battle_changed.connect(_finish_changed)
		_finish_changed()
		# Card nodes survive redraws and seeks. Remember where this hit landed.
		if not card.has_meta("wound_seed"):
			card.set_meta("wound_seed",RandomNumberGenerator.new().randi())
			card.set_meta("wound_poses",{})
		hit_seed = card.get_meta("wound_seed")
		landings = card.get_meta("wound_poses")
		markers = Node3D.new()
		card.add_child(markers)
		# Use a fixed fraction of the parent card across all projection sizes.
		side = footprint.x * 0.136 * map_screen.hover_preview.tuning.battle.cube_scale
		var rng := RandomNumberGenerator.new()
		rng.seed = 749 * uid + 13
		# A stable shuffle keeps earlier wounds in place during replay and healing.
		for i in _grid().x * _grid().y:
			scatter.insert(rng.randi_range(0,i),i)
		set_counts(wounds,wounds,0,1.0)
		return
	surface = SubViewport.new()
	camera = Camera3D.new()
	surface.size=Vector2i(size.ceil())
	surface.own_world_3d=true
	surface.transparent_bg=true
	surface.handle_input_locally=false
	surface.gui_disable_input=true
	surface.msaa_3d=Viewport.MSAA_2X
	add_child(surface)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect=Camera3D.KEEP_HEIGHT
	camera.size=surface.size.y
	camera.position=Vector3(surface.size.x*.5,-surface.size.y*.5,256)
	camera.far=512
	surface.add_child(camera)
	texture=surface.get_texture()
	set_counts(wounds,wounds,0,1.0)

func _exit_tree() -> void:
	if erosion: erosion.cancel()
	if is_instance_valid(drop_world): drop_world.queue_free()
	if is_instance_valid(markers):
		markers.hide()
		markers.queue_free()

func _finish_changed() -> void:
	var cfg: Dictionary = map_screen.hover_preview.tuning.battle
	for ink in [wood,erosion.effect if erosion else null]:
		if not ink: continue
		ink.set_shader_parameter("finish",cfg.cube_roughness)
		ink.set_shader_parameter("wood_grain",cfg.get("cube_grain",1.0))
		ink.set_shader_parameter("wear",cfg.get("cube_wear",1.0))
	for c in cubes:
		_shadow_finish(c.shadow.material_override)

func _shadow_finish(ink: ShaderMaterial) -> void:
	var cfg: Dictionary = map_screen.hover_preview.tuning.battle
	ink.set_shader_parameter("strength",cfg.get("cube_shadow",1.0))
	ink.set_shader_parameter("softness",cfg.get("cube_softness",1.0))

func _add_cube(index: int) -> Dictionary:
	var cube:=MeshInstance3D.new()
	cube.mesh=block_mesh
	cube.material_override = wood if markers else block_material
	if markers:
		markers.add_child(cube)
		cube.set_instance_shader_parameter("board_cut",fmod((unit_id+index*13)*0.618033989,1.0))
	else:
		cube.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		surface.add_child(cube)
	var shadow:=MeshInstance3D.new()
	shadow.mesh=shadow_mesh
	shadow.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if markers:
		var ink := ShaderMaterial.new()
		ink.shader = preload("res://map/wound_shadow.gdshader")
		_shadow_finish(ink)
		shadow.material_override=ink
		markers.add_child(shadow)
	else:
		shadow.material_override=shadow_material.duplicate()
		surface.add_child(shadow)
	var rng:=RandomNumberGenerator.new()
	rng.seed=(unit_id+31)*4903+index*139
	return {"mesh":cube,"shadow":shadow,"yaw":rng.randf_range(-PI,PI),
		"roll":rng.randf_range(-1.1,1.1),"pitch":rng.randf_range(-.9,.9),"jitter":Vector2(rng.randf_range(-.10,.10),rng.randf_range(-.10,.10)),
		"time":0.0,"kind":0,"height":0.0,"delay":0.0}

func _clear_erosion() -> void:
	if is_instance_valid(erosion):
		erosion.cancel()
		for cube in cubes:
			cube.mesh.material_override = wood
			cube.shadow.material_override.set_shader_parameter("progress",0.0)
		erosion = null

func set_counts(before: int, after: int, start_delay: float, speed: float, settled_global:=Vector2.INF) -> void:
	_clear_erosion()
	count=maxi(0,after)
	rate=speed
	clock=0
	target_global=settled_global
	var total:=maxi(before,count)
	while cubes.size()>total:
		var old:Dictionary=cubes.pop_back()
		old.mesh.queue_free()
		old.shadow.queue_free()
	while cubes.size()<total: cubes.append(_add_cube(cubes.size()))
	var moving:=absi(before-count)
	if markers and before > count:
		erosion = WoundSand.new()
		erosion.prepare(self)
	for i in cubes.size():
		var c:=cubes[i]
		c.kind=1 if i>=before else (-1 if i>=count else 0)
		# The legacy viewport retains its original scripted motion.
		var rank: int=(i+unit_id)%maxi(1,moving)
		c.height=side*(2.8+1.3*rank)
		c.delay=start_delay
		c.time=.34+sqrt(float(rank))*.07 if c.kind==1 else .32+rank*.045
		if erosion and c.kind < 0:
			c.time = removal_duration(moving)
	if markers:
		if drop_world and drop_world.poses.size() == before and moving > 0:
			settled = drop_world.poses.duplicate()
		else:
			settled = _resting(before)
		if drop_world and (before >= count or drop_world.poses.size() != before):
			drop_world.queue_free()
			drop_world = null
	animated=moving>0
	set_process(animated)
	draw_at(0)

func _grid() -> Vector2i:
	if markers:
		# Reserve the nameplate, rules text and stats. A larger cube setting
		# reduces available slots before additional wounds form a second layer.
		return Vector2i(maxi(1,int(face_size.x*.84/(side*1.48))),maxi(1,int(face_size.y*.43/(side*1.54))))
	return Vector2i(maxi(1,int((face_size.x*.84)/(side*1.38))),maxi(1,int((face_size.y*.65)/(side*1.30))))

func _floor_point(index: int) -> Vector2:
	# Reserve the lower illustration for wound markers. Cycling a permuted grid
	# makes a scattered pile while leaving at least half a cube to every edge.
	var cols:=_grid().x
	var rows:=_grid().y
	var capacity:=rows*cols
	var slot: int=(index+unit_id*7)%capacity
	if markers: slot = scatter[index % capacity]
	# Traverse diagonally to avoid building a straight row with the first hits.
	var row:=floori(float(slot)/cols)
	var col: int=slot%cols
	row=(row+col)%rows
	var disp:Vector2=cubes[index].jitter
	if markers:
		var u := (col + 0.5 + 0.58 * disp.x) / cols
		var v := (row + 0.5 + 0.58 * disp.y) / rows
		return face_size * Vector2(0.08 + 0.84*u,0.19 + 0.43*v) - position
	var x:=face_size.x*(.10+.8*(col+.5+disp.x)/cols)
	var y:=face_size.y*(.22+.65*(row+.5+disp.y)/rows)
	return Vector2(x,y)-position

func _landing_key(amount: int) -> Vector2i:
	return Vector2i(amount,roundi(1000.0*side/face_size.x))

# A seek directly to a frame may not have played its incoming hit.
func _resting(amount: int) -> Array[Transform3D]:
	var key := _landing_key(amount)
	if landings.has(key): return landings[key]
	var fallback: Array[Transform3D] = []
	for i in amount:
		var xy := (_floor_point(i) + position - face_size*0.5)/side
		var level := floori(float(i)/(_grid().x*_grid().y))
		fallback.append(Transform3D(Basis(Vector3.UP,cubes[i].yaw),Vector3(xy.x,level+0.5,xy.y)))
	return fallback

func blocks_playback() -> bool:
	if not animated: return false
	if not markers or erosion: return true
	return not drop_world or drop_world.poses.size() < count or not drop_world.contacted

func resume_drop(sim: Drop) -> void:
	drop_world = sim
	if sim.poses.size() != count: return # set_counts follows for a new hit or heal.
	settled = []
	animated = true
	set_process(true)
	draw_at(0)

func _draw_hit(elapsed: float) -> bool:
	var first := cubes[settled.size()]
	var active: bool = elapsed >= first.delay
	if active and (not drop_world or drop_world.poses.size() < count):
		var seed_value := hit_seed + count*497 + settled.size()
		var physics: Dictionary = map_screen.hover_preview.tuning.battle
		if drop_world:
			drop_world.append_hit(self,count,physics,seed_value)
		else:
			drop_world = Drop.new()
			drop_world.start(self,settled,count,physics,seed_value)
	for i in count:
		var fresh := i >= settled.size()
		var cube := cubes[i]
		cube.mesh.visible = active or not fresh
		cube.shadow.visible = cube.mesh.visible
		if not cube.mesh.visible: continue
		var pose := drop_world.poses[i] if drop_world else settled[i]
		var opacity := smoothstep(0.0,0.07,float(drop_world.steps)/Engine.physics_ticks_per_second) if fresh and cube.kind > 0 else 1.0
		_place_block(cube,pose,opacity)
	if not active or not drop_world.resting: return true
	settled = drop_world.poses.duplicate()
	landings[_landing_key(count)] = settled
	drop_world.queue_free()
	drop_world = null
	return false

func draw_at(elapsed: float) -> void:
	if markers and count > settled.size():
		animated = _draw_hit(elapsed)
		set_process(animated)
		return
	var any_moving:=false
	if erosion:
		var first := cubes[count]
		var progress := clampf((elapsed-first.delay)/first.time,0.0,1.0)
		erosion.erode(self,progress,first.time/maxf(rate,0.01))
	for i in cubes.size():
		var c:=cubes[i]
		var kind:=int(c.kind)
		var t:=clampf((elapsed-c.delay)/c.time,0,1) if kind!=0 else 1.0
		var cube:MeshInstance3D=c.mesh
		var shadow:MeshInstance3D=c.shadow
		if kind<0 and t>=1:
			cube.hide()
			shadow.hide()
			continue
		var waiting:bool=kind>0 and elapsed<c.delay
		cube.visible=not waiting
		shadow.visible=not waiting
		any_moving=any_moving or (kind!=0 and t<1.0)
		if markers:
			_place_block(c,settled[i],1.0)
			continue
		var air:=0.0
		var angle:=0.0
		if kind>0:
			# Gravity into a brief, damped rebound on the printed surface.
			if t<.72:
				var fall:=t/.72
				air=c.height*(1-fall*fall)
				angle=1.0-fall
			else:
				var bounce:=(t-.72)/.28
				air=side*.31*sin(PI*bounce)*(1-bounce)
				angle=.12*sin(PI*bounce)*(1-bounce)
		elif kind<0 and not erosion:
			air=side*4*t*t
			angle=t
		var base:=_floor_point(i)
		if not markers and kind>0 and target_global.is_finite():
			# During a clash, aim at the final slot until the cube is close to contact.
			var owner:=get_parent() as Control
			if owner:
				var blend:=smoothstep(0,side*2.5,air)
				base+=owner.get_global_transform().affine_inverse().basis_xform(target_global-owner.global_position)*blend
		var floor_z:=side*(1.0 if markers else .74)*floori(float(i)/_grid().x/_grid().y)
		var fade:=1.0-smoothstep(.66,1,t) if kind<0 else 1.0
		var scale_factor:=side*(.68+.32*fade)
		var basis:=Basis(Vector3.RIGHT,1.00+c.pitch*angle)*Basis(Vector3.UP,c.yaw+angle*1.6)*Basis(Vector3.FORWARD,c.roll*angle)
		cube.transform=Transform3D(basis.scaled(Vector3.ONE*scale_factor),Vector3(base.x,-base.y+(floor_z+air)*.55,4+floor_z+air*.82))
		shadow.position=Vector3(base.x+side*.12,-base.y-side*.20,.1)
		shadow.scale=Vector3.ONE*(side*1.9+air*.22)
		shadow.material_override.set_shader_parameter("strength",clampf(1-air/(side*5),0,1)*.72*fade)
	if markers and erosion and not any_moving and count > 0:
		# A healed cube may have supported another. Let gravity take over.
		var survivors := settled.slice(0,count)
		_clear_erosion()
		for i in count: cubes[i].delay = 0.0
		var sim := Drop.new()
		sim.start(self,survivors,count,map_screen.hover_preview.tuning.battle,hit_seed)
		sim.contacted = true
		resume_drop(sim)
		return
	if surface: surface.render_target_update_mode=SubViewport.UPDATE_ONCE
	if not any_moving:
		animated=false
		set_process(false)

# Keep the cube square even on cards with non-uniform print scaling.
func _place_block(c: Dictionary, pose: Transform3D, fade: float) -> void:
	var scale3 := markers.global_basis.get_scale()
	var compensate := Basis.from_scale(Vector3.ONE / scale3)
	var edge := TileStock.Stock.FACE_SIZE.x * scale3.x * side / face_size.x
	var at := pose.origin * edge / scale3 + Vector3.UP * TileStock.FACE_Y
	c.mesh.transform = Transform3D(compensate * pose.basis.scaled(Vector3.ONE*edge),at)
	c.mesh.set_instance_shader_parameter("appearance",fade if c.kind>0 else 1.0)
	var footprint := edge * 3.8
	at.y = TileStock.FACE_Y+0.001
	c.shadow.transform = Transform3D(compensate * Basis(Vector3.RIGHT,-PI*0.5).scaled(Vector3.ONE*footprint),at)
	var ink: ShaderMaterial = c.shadow.material_override
	ink.set_shader_parameter("axes",pose.basis)
	ink.set_shader_parameter("height",pose.origin.y)
	ink.set_shader_parameter("fade",fade)
	ink.set_shader_parameter("card_center",-Vector2(pose.origin.x,pose.origin.z))
	ink.set_shader_parameter("card_half",TileStock.Stock.FACE_SIZE*Vector2(scale3.x,scale3.z)*0.5/edge)

func _process(dt:float) -> void:
	clock+=dt*rate
	draw_at(clock)
