extends Node3D

# A standard is a decoration. It receives neither input nor private card data.
const Brass = preload("res://map/brass.gd")
const Motion = preload("res://game_motion.gd")
const Layout = preload("res://map_lab/layout.gd")
const RADIUS := 0.138
const BAR_Y := 1.35
const TAIL := 0.735
const NOTCH := 0.215
const TEXTILES := [preload("res://art/map/table/blue-mat.png"),preload("res://art/map/table/red-mat.png")]
const RELIEF := [preload("res://art/map/table/blue-mat-relief.png"),preload("res://art/map/table/red-mat-relief.png")]
const PRINTS := [preload("res://art/map/prints/blue.png"),preload("res://art/map/prints/red.png")]
static var metal: ArrayMesh
static var linen: ArrayMesh
static var foot: PlaneMesh

const BannerPanel = preload("res://map/banner_panel.gd")
const BAR := Vector3(0,BAR_Y,.052)
const HANG := BAR + Vector3.DOWN * BannerPanel.LOOP_DROP
const TABS := [-.196875,-.05625,.05625,.196875]
var panel: BannerPanel
var camera: Camera3D
var wind
var gust := Vector2.ZERO
var card_gust := Vector2.ZERO
var clock: Dictionary
var cfg: Dictionary
var anchor: Vector3
var tuning
var holder := MeshInstance3D.new()
var cloth := ShaderMaterial.new()
var shade := MeshInstance3D.new()
var in_handoff := false
var battle_wind := false

func place(card: MeshInstance3D, timing: Dictionary, controls, airflow, cam: Camera3D) -> void:
	camera = cam
	wind = airflow
	wind.airflow.connect(_airflow)
	if not timing.has("panel"): timing.panel = BannerPanel.new()
	panel = timing.panel
	clock = timing
	tuning = controls
	cfg = controls.standards
	anchor = card.position + Vector3.UP * Layout.TileStock.FACE_Y
	if not metal:
		metal = _metal()
		linen = _cloth()
		foot = PlaneMesh.new()
		foot.size = Vector2.ONE * (RADIUS * 3.0)
		foot.material = ShaderMaterial.new()
		foot.material.shader = preload("res://map/standard_contact.gdshader")
	shade.mesh = foot
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.position.y = 0.001
	add_child(shade)
	holder.mesh = metal
	holder.layers |= preload("res://map/cursor_lamp.gd").BRASS
	holder.name = "Brass"
	add_child(holder)
	var fabric := MeshInstance3D.new()
	fabric.name = "Swallowtail"
	fabric.mesh = linen
	fabric.extra_cull_margin = 0.75
	fabric.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	cloth.shader = preload("res://map/standard_cloth.gdshader")
	cloth.set_shader_parameter("weave_relief",RELIEF[clock.seat])
	cloth.set_shader_parameter("weave",TEXTILES[clock.seat])
	cloth.set_shader_parameter("print_face",PRINTS[clock.seat])
	fabric.material_override = cloth
	holder.add_child(fabric)
	tuning.standards_changed.connect(_configure)
	_configure(false)

func _exit_tree() -> void:
	if is_instance_valid(wind) and wind.airflow.is_connected(_airflow):
		wind.airflow.disconnect(_airflow)
	if is_instance_valid(tuning) and tuning.standards_changed.is_connected(_configure):
		tuning.standards_changed.disconnect(_configure)

static func map_offset(settings: Dictionary, seat: int) -> Vector3:
	# Both seats fan orders to the right. Reserve a complete foot on the tile.
	var margin := RADIUS * float(settings.standard_size) + 0.02
	var x := -Layout.WORLD_CARD.x + maxf(margin,settings.standard_inset_x)
	var z := Layout.WORLD_CARD.y * 0.5 - maxf(margin,settings.standard_inset_y)
	return Vector3(x,0,z if seat == 0 else -z)

func _configure(replay: bool) -> void:
	if not in_handoff:
		scale = Vector3.ONE * float(cfg.standard_size)
		rotation.y = deg_to_rad(cfg.standard_yaw)
		position = anchor + map_offset(cfg,clock.seat)
	panel.configure(cfg,clock.seat,replay)
	if not panel.awake: gust = Vector2.ZERO
	cloth.set_shader_parameter("normal_strength",cfg.standard_normal)
	cloth.set_shader_parameter("height_strength",cfg.standard_height)
	cloth.set_shader_parameter("cloth_thickness",cfg.standard_thickness)
	var brass: ShaderMaterial = metal.surface_get_material(0)
	brass.set_shader_parameter("normal_strength",cfg.standard_brass_normal)
	brass.set_shader_parameter("height_strength",cfg.standard_brass_height)
	cloth.set_shader_parameter("panel",panel.points)
	if in_handoff: return
	if replay: clock.elapsed = 0.0
	if Motion.skip_visuals(): clock.elapsed = -1.0
	_pose()
	set_process(clock.elapsed >= 0.0 or panel.awake or cfg.standard_breeze > 0.)

func clearance_y() -> float:
	# Include the finial, current landing height and live F6 scale.
	var top := holder.mesh.get_aabb().end.y
	return maxf(to_global(Vector3.UP*top).y,(holder.global_transform*holder.mesh.get_aabb()).end.y)

func _airflow(start: Vector2, finish: Vector2, breeze: Vector2, _sand_radius: float) -> void:
	if cfg.standard_wind == 0 or cfg.standard_reach == 0 or Motion.skip_visuals() or not is_visible_in_tree(): return
	var unit := maxf(1.,wind.get_viewport_rect().size.y)/1080.
	_push(start,finish,breeze/unit,float(cfg.standard_reach)*unit,cfg.standard_wind,false)

func card_pass(start: Vector2, finish: Vector2, speed: Vector2, half_width: float) -> void:
	if cfg.standard_card_wind == 0 or not is_visible_in_tree(): return
	var unit := maxf(1.,wind.get_viewport_rect().size.y)/1080.
	var reach := float(cfg.standard_charge_radius) if battle_wind else 120.
	var gain := float(cfg.standard_charge_wind) if battle_wind else 1.
	_push(start,finish,speed/unit,half_width+reach*unit,cfg.standard_card_wind*gain,true)

func _push(start: Vector2, finish: Vector2, force: Vector2, radius: float, strength: float, card: bool) -> void:
	var centre := camera.unproject_position(holder.to_global(HANG+panel.points[BannerPanel.MID]))
	var distance := centre.distance_to(Geometry2D.get_closest_point_to_segment(centre,start,finish))
	if distance >= radius: return
	var edge := camera.unproject_position(holder.to_global(HANG+panel.points[BannerPanel.MID+8]))
	panel.load_x = clampf(.5+.5*(finish.x-centre.x)/maxf(1.,edge.x-centre.x),0.,1.)
	var impulse := force.limit_length(2200)*.006*strength*(1.0-smoothstep(0.,radius,distance))
	if not card: gust = impulse
	elif impulse.length_squared() > card_gust.length_squared(): card_gust = impulse
	set_process(true)

func landing_gust() -> void:
	gust += Vector2(-2.2 if clock.seat == 0 else 2.2,5.2)*cfg.standard_sway

func _process(delta: float) -> void:
	if not in_handoff and clock.elapsed >= 0.0:
		var before := float(clock.elapsed)
		clock.elapsed += delta * 1000.0
		if before < cfg.standard_land_ms and clock.elapsed >= cfg.standard_land_ms:
			landing_gust()
		_pose()
	var idle: bool = cfg.standard_breeze > 0. and not Motion.skip_visuals()
	# The same drag can send both signals. Use the stronger impulse once.
	var air := card_gust if card_gust.length_squared() > gust.length_squared() else gust
	if idle and is_visible_in_tree():
		air += panel.breeze(delta*cfg.standard_breeze_rate,anchor.x)*float(cfg.standard_breeze)
	if panel.advance(delta,air,5400.0/float(cfg.standard_sway_ms),cfg.standard_body):
		cloth.set_shader_parameter("panel",panel.points)
	gust *= exp(-delta*16.0)
	card_gust *= exp(-delta*(4600./cfg.standard_settle_ms if battle_wind else 13.))
	set_process(clock.elapsed >= 0.0 or panel.awake or idle)

func _pose() -> void:
	var after := float(clock.elapsed) - float(cfg.standard_land_ms)
	if clock.elapsed < 0.0 or after >= maxf(cfg.standard_rock_ms,cfg.standard_sway_ms):
		clock.elapsed = -1.0
		holder.transform = Transform3D.IDENTITY
		shade.transparency = 0.0
		return
	var drop := clampf(1.0 + after / float(cfg.standard_land_ms),0.0,1.0)
	var rock := clampf(after / float(cfg.standard_rock_ms),0.0,1.0)
	var tilt := deg_to_rad(cfg.standard_angle) * (-1.0 if clock.seat == 0 else 1.0)
	var angle := tilt * cos(rock * TAU * 1.08) * pow(1.0 - rock,2)
	var height := float(cfg.standard_drop) * (1.0 - drop * drop)
	# Rotate about the rim in contact with the card.
	holder.rotation.z = angle
	holder.position = Vector3(signf(angle)*RADIUS*(cos(angle)-1.0),height + RADIUS*absf(sin(angle)),0)
	shade.transparency = minf(1.0,height*4.0)

# All turned hardware shares one surface and one brass finish.
class Lathe extends SurfaceTool:
	var count := 0

static func _metal() -> ArrayMesh:
	var st := Lathe.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(Brass.finish(preload("res://map/standard_brass.gdshader")))
	# Rolled lip, dark channel, bell-shaped plinth and two turned collars.
	_turn(st, [Vector2(.131,0),Vector2(RADIUS,.005),Vector2(RADIUS,.019),
		Vector2(.132,.025),Vector2(.119,.029),Vector2(.115,.032),
		Vector2(.115,.039),Vector2(.121,.043),Vector2(.121,.049),
		Vector2(.115,.055),Vector2(.096,.058),Vector2(.083,.062),
		Vector2(.066,.073),Vector2(.053,.086),Vector2(.044,.104),
		Vector2(.04,.122),Vector2(.041,.132),Vector2(.047,.136),
		Vector2(.047,.144),Vector2(.039,.15),Vector2(.029,.154),
		Vector2(.03,.165),Vector2(.04,.178),Vector2(.041,.191),
		Vector2(.034,.204),Vector2(.021,.21),Vector2(.021,.23),
		Vector2(.019,.24),Vector2(.019,BAR_Y-.05),Vector2(.021,BAR_Y-.043),
		Vector2(.036,BAR_Y-.029),Vector2(.036,BAR_Y+.024),Vector2(.022,BAR_Y+.036),
		Vector2(.028,BAR_Y+.047),Vector2(.014,BAR_Y+.06)],Transform3D.IDENTITY,48)
	# A short socket puts the load directly beneath the crossbar and keeps
	# both halves of the loop in front of the upright.
	_turn(st,[Vector2(.026,0),Vector2(.024,.035),Vector2(.029,.041),
		Vector2(.029,.065),Vector2(.023,.073),Vector2(.0,.075)],
		Transform3D(Basis(Vector3.RIGHT,PI*.5),Vector3.UP*BAR_Y),32)
	var axis := Transform3D(Basis(Vector3.FORWARD,PI*.5),BAR)
	_turn(st,[Vector2(.017,-.28),Vector2(.017,.28)],axis,24)
	var spike := [Vector2(.013,0),Vector2(.038,.035),Vector2(.039,.044),
		Vector2(.032,.062),Vector2(.018,.083),Vector2(0,.14)]
	_turn(st,spike,Transform3D(Basis.IDENTITY,Vector3(0,BAR_Y+.058,0)),20)
	for side in [-1,1]:
		var direction := Transform3D(Basis(Vector3.FORWARD,PI*.5*side),BAR)
		_turn(st,[Vector2(.012,.233),Vector2(.022,.24),Vector2(.022,.25),
			Vector2(.014,.26),Vector2(.014,.28),Vector2(.023,.285),Vector2(.019,.29)],direction,24)
		_turn(st,spike,direction.translated_local(Vector3.UP*.29).scaled_local(Vector3(.84,.6,.84)),20)
	return st.commit()

static func _turn(st: Lathe, profile: Array, pose: Transform3D, sides: int) -> void:
	var normal_basis := pose.basis.inverse().transposed()
	for row in profile.size():
		var p: Vector2 = profile[row]
		# Average normalized segment directions so short bevels keep their
		# highlight next to a long shaft. The UV seam shares one normal.
		var before: Vector2 = profile[maxi(0,row-1)]
		var after: Vector2 = profile[mini(profile.size()-1,row+1)]
		var slope := ((p-before).normalized()+(after-p).normalized()).normalized()
		var recess := clampf((before.x+after.x-2.0*p.x)*60.0,0.0,1.0)
		for j in sides+1:
			var u := float(j)/sides
			var radial := Vector3(cos(TAU*u),0,sin(TAU*u))
			st.set_normal((normal_basis * (radial*slope.y-Vector3.UP*slope.x)).normalized())
			st.set_uv(Vector2(u,p.y*1.65))
			st.set_uv2(Vector2(recess,0.0))
			st.add_vertex(pose * (p.x*radial + Vector3.UP*p.y))
			st.count += 1
			if row > 0 and j > 0:
				var first := st.count - sides - 3
				_quad(st,first,sides+1)

static func _quad(st: SurfaceTool, a: int, stride: int) -> void:
	for idx in [a,a+1,a+stride,a+1,a+stride+1,a+stride]: st.add_index(idx)

static func _cloth() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const COLS := 48
	const ROWS := 24
	for row in ROWS+1:
		for col in COLS+1:
			var u := float(col)/COLS
			var v := float(row)/ROWS
			var length := TAIL - NOTCH*(1.0-absf(2*u-1))
			st.set_uv(Vector2(u,v))
			st.set_uv2(Vector2(v*length/TAIL,v*length))
			st.set_normal(Vector3.BACK)
			st.add_vertex(HANG+Vector3((u-.5)*.45,-v*length,0))
			if row < ROWS and col < COLS: _quad(st,row*(COLS+1)+col,COLS+1)
	# Loop directly over the .017 shaft. Crown the strap across its width
	# and flare its stitched ends into the cloth on either side of the hem.
	const STRIDE := 7
	const STEPS := 16
	for tab in TABS.size():
		var first := (ROWS+1)*(COLS+1)+tab*STRIDE*(STEPS+1)
		for row in STEPS+1:
			var angle := PI*clampf((row-2)/12.0,0,1)
			var radial := Vector3(0,sin(angle),-cos(angle))
			for col in STRIDE:
				var u := float(col)/(STRIDE-1)
				var edge := u*2.-1.
				var offset := radial*(.0215-.003*edge*edge)
				var normal := radial
				if row == 1 or row == 15:
					offset = Vector3(0,-.039,radial.z*(.015-.002*edge*edge))
				if row == 0 or row == STEPS:
					offset = Vector3(0,-BannerPanel.LOOP_DROP-.014,radial.z*.005)
				if row < 2 or row > 14: normal = Vector3(0,-.24,radial.z)
				var width := .0155 + .003*smoothstep(.0,.05,-offset.y)
				st.set_uv(Vector2(u,float(row)/STEPS))
				st.set_uv2(Vector2(-1,BannerPanel.PINS[tab]))
				st.set_normal((normal+Vector3.RIGHT*edge*.36).normalized())
				st.add_vertex(BAR+Vector3.RIGHT*(TABS[tab]+edge*width)+offset)
				if row < STEPS and col < STRIDE-1: _quad(st,first+row*STRIDE+col,STRIDE)
	return _thicken(st.commit_to_arrays())

# Copy both skins once, then bridge only unshared edges (including the
# fork and the four straps). The shader offsets them after wind deformation.
static func _thicken(arrays: Array) -> ArrayMesh:
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	var triangles: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var boundary := {}
	for i in triangles.size():
		var a := triangles[i]
		var b := triangles[i-2 if i%3 == 2 else i+1]
		var key := Vector2i(mini(a,b),maxi(a,b))
		if not boundary.erase(key): boundary[key] = Vector2i(a,b)
	var reverse := triangles.duplicate()
	reverse.reverse()
	for i in reverse.size(): reverse[i] += count
	triangles.append_array(reverse)
	for pair: Vector2i in boundary.values():
		var a := pair.x
		var b := pair.y
		triangles.append_array(PackedInt32Array([b,a,a+count,b,a+count,b+count]))
	for slot in [Mesh.ARRAY_VERTEX,Mesh.ARRAY_NORMAL,Mesh.ARRAY_TEX_UV,Mesh.ARRAY_TEX_UV2]:
		arrays[slot] = arrays[slot]+arrays[slot]
	var skin := PackedColorArray()
	skin.resize(count*2)
	skin.fill(Color.BLACK)
	for i in count: skin[i] = Color.WHITE
	arrays[Mesh.ARRAY_COLOR] = skin
	arrays[Mesh.ARRAY_INDEX] = triangles
	var shell := ArrayMesh.new()
	shell.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return shell

# The standard occludes the printed face for previews only. Test in holder
# space so camera changes, placement tilt and F6 scale all follow the mesh.
func covers_pointer(point: Vector2) -> bool:
	if not holder.is_visible_in_tree() or panel.points.is_empty(): return false
	var inverse := holder.global_transform.affine_inverse()
	var origin := inverse * camera.project_ray_origin(point)
	var ray := (inverse.basis * camera.project_ray_normal(point)).normalized()
	var bounds := AABB(Vector3(-.52,-.02,-.18),Vector3(1.04,1.6,1.05))
	if bounds.intersects_ray(origin,ray) == null: return false
	var end := origin + ray*(origin.length()+2.)
	var bar := BAR
	if _near_rod(origin,end,Vector3.ZERO,Vector3.UP*(BAR_Y+.19),.023): return true
	if _near_rod(origin,end,Vector3.UP*BAR_Y,bar,.035): return true
	if _near_rod(origin,end,bar-Vector3.RIGHT*.37,bar+Vector3.RIGHT*.37,.023): return true
	for side in [-1.,1.]:
		if _near_rod(origin,end,bar+Vector3.RIGHT*side*.30,bar+Vector3.RIGHT*side*.34,.034): return true
	if _near_rod(origin,end,Vector3.UP*(BAR_Y+.085),Vector3.UP*(BAR_Y+.12),.04): return true
	# Thin turned foot, leaving the open area below either tail hoverable.
	if absf(ray.y) > .00001:
		for ring in [Vector2(0.,RADIUS),Vector2(.035,RADIUS),Vector2(.055,.10),
				Vector2(.085,.064),Vector2(.145,.045),Vector2(.20,.045)]:
			var at: Vector3 = origin + ray*((ring.x-origin.y)/ray.y)
			if Vector2(at.x,at.z).length() <= ring.y: return true
	for i in TABS.size():
		if _near_rod(origin,end,bar+Vector3.RIGHT*TABS[i],HANG+panel.points[BannerPanel.PINS[i]],.023): return true
	# Walk the deformed perimeter, including the open swallowtail notch.
	var edge := PackedVector2Array()
	var w := BannerPanel.W
	var h := BannerPanel.H
	for i in w: edge.append(_project_cloth(i))
	for j in range(1,h): edge.append(_project_cloth(j*w+w-1))
	for i in range(w-2,-1,-1): edge.append(_project_cloth((h-1)*w+i))
	for j in range(h-2,0,-1): edge.append(_project_cloth(j*w))
	return Geometry2D.is_point_in_polygon(point,edge)

func _project_cloth(i: int) -> Vector2:
	return camera.unproject_position(holder.to_global(HANG+panel.points[i]))

static func _near_rod(origin: Vector3, end: Vector3, a: Vector3, b: Vector3, radius: float) -> bool:
	var pair := Geometry3D.get_closest_points_between_segments(origin,end,a,b)
	return pair[0].distance_squared_to(pair[1]) <= radius*radius
