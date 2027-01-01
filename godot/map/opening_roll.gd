extends RefCounted

# Borrow just the six existing planes. Never modify the tabletop's shared
# materials or relief meshes, so skipping and rewinding restore the same board.
const Roll = preload("res://map/opening_roll.gdshader")
const Shade = preload("res://map/opening_shade.gdshader")
const Dust = preload("res://map/opening_dust.gdshader")
var planes := []
var puffs := []
var flicks := []
var table
var walnut: ShaderMaterial
var tuning

func setup(s) -> void:
	clear()
	table = s.table
	tuning = s.hover_preview.tuning
	var top = s.tabletop
	walnut = top.layers[top.materials.wood]
	var prints := [top.sheet.get_texture(),top.rugs[0],top.rugs[1]]
	for node in s.board.root.get_children():
		if not node is MeshInstance3D or not node.mesh is PlaneMesh: continue
		for i in prints.size():
			var art: Texture2D = prints[i]
			var shade: bool = node.material_override == top.shadows[art]
			if not shade and node.material_override != top.layers[art]: continue
			var mat := ShaderMaterial.new()
			mat.shader = Shade if shade else Roll
			mat.render_priority = node.material_override.render_priority
			var outline: Texture2D = top.layers[art].get_shader_parameter("outline")
			mat.set_shader_parameter("printed",outline if shade else art)
			var span: Vector2 = top.layers[art].get_shader_parameter("span")
			var side: float = [0.0,1.0,-1.0][i]
			mat.set_shader_parameter("span",span)
			mat.set_shader_parameter("roll_side",side)
			var patch: PlaneMesh = node.mesh
			if not shade:
				mat.set_shader_parameter("outline",outline)
				mat.set_shader_parameter("relief_map",top.layers[art].get_shader_parameter("relief_map"))
				mat.set_shader_parameter("reverse_art",[top.materials.paper,top.materials.cloth,top.materials.rival_cloth][i])
				patch = PlaneMesh.new()
				patch.size = node.mesh.size
				patch.subdivide_width = 383
				patch.subdivide_depth = 71 if i == 0 else 31
				_make_puff(node,side,false)
				_make_puff(node,side,true)
			planes.append({"node":node,"home":node.position,"span":span,"side":side,"cast":node.cast_shadow,
				"visible":node.visible,"flat":node.mesh,"original":node.material_override,
				"patch":patch,"mat":mat,"margin":node.extra_cull_margin,"paper":i==0,"mode":-1})
			break
	sample(0.0,0.0,s.hover_preview.tuning.opening)

func _make_puff(parent: MeshInstance3D,side: float,finish: bool) -> void:
	var puff := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = QuadMesh.new()
	mm.instance_count = 160 if finish else 320
	for i in mm.instance_count: mm.set_instance_transform(i,Transform3D.IDENTITY)
	puff.multimesh = mm
	puff.extra_cull_margin = parent.mesh.size.length()
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = Dust
	mat.set_shader_parameter("span",parent.mesh.size)
	mat.set_shader_parameter("side",side)
	mat.set_shader_parameter("roll_side",side)
	mat.set_shader_parameter("finish",finish)
	if finish: flicks.append(puff)
	else: puffs.append(puff)
	puff.material_override = mat
	parent.add_child(puff)

func _mode(entry: Dictionary,mode: int) -> void:
	if entry.mode == mode: return
	entry.mode = mode
	var node: MeshInstance3D = entry.node
	node.position = entry.home
	node.visible = entry.visible and mode != 0
	# All three rolling meshes cast the sun. Wood receives paper contact in
	# its own shader. The two rug helpers only darken contact on the paper.
	if entry.paper and entry.mat.shader == Shade and mode == 1: node.visible = false
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if mode == 1 and entry.mat.shader == Roll else entry.cast
	node.mesh = entry.patch if mode == 1 else entry.flat
	node.material_override = entry.mat if mode == 1 else entry.original
	node.extra_cull_margin = 4.0 if mode == 1 else entry.margin

# The shadow and mesh share the same clock and projected contact line.
# No horizontal drift or rotation is applied during the drop.
func sample(paper: float,rugs: float,cfg: Dictionary) -> void:
	if walnut: walnut.set_shader_parameter("roll_weight",0.)
	for entry in planes:
		if not is_instance_valid(entry.node): continue
		var ms: float = (paper if entry.paper else rugs)*1000.0
		var drop: float = cfg.paper_drop_ms if entry.paper else cfg.rugs_drop_ms
		var hold: float = cfg.paper_hold_ms if entry.paper else cfg.rugs_hold_ms
		var duration: float = cfg.paper_ms if entry.paper else cfg.rugs_ms
		var t := clampf((ms-drop-hold)/duration,0,1)
		_mode(entry,0 if ms <= 0 else (2 if t >= 1 else 1))
		if entry.mode != 1 or not entry.node.visible: continue
		var mat: ShaderMaterial = entry.mat
		if mat.shader == Shade:
			mat.set_shader_parameter("shadow_strength",entry.original.get_shader_parameter("shadow_strength"))
			for key in [&"cloth_thickness",&"cloth_ripple",&"cloth_corner",&"cloth_phase"]:
				var setting = entry.original.get_shader_parameter(key)
				if setting != null: mat.set_shader_parameter(key,setting)
		if mat.shader == Roll:
			for key in [&"tint",&"relief_strength",&"height_strength",&"sheen_strength",&"cloth_thickness",&"cloth_ripple",&"cloth_corner",&"cloth_phase",&"stitch_height"]:
				var setting = entry.original.get_shader_parameter(key)
				if setting != null: mat.set_shader_parameter(key,setting)
		var height: float = cfg.paper_drop_height if entry.paper else cfg.rugs_height
		var bounce: float = cfg.paper_bounce if entry.paper else cfg.rugs_bounce
		var fall := clampf(ms/drop,0,1)
		var weight: float = (1.-smoothstep(.75,.91,t))*tuning.lighting.light_roll_contact*smoothstep(.6,1.,fall)
		mat.set_shader_parameter("roll_weight",weight)
		# The two rugs enter from their own seat, in lockstep.
		var direction := 1.0 if entry.side > 0.0 else -1.0
		var edge := Vector2(0,table.cam.get_viewport().get_visible_rect().size.y if direction > 0 else 0.0)
		var edge_z: float = table._project(edge,entry.home.y).z
		var shift: float = edge_z-entry.home.z+direction*(entry.span.y*0.6+1.0)
		entry.node.position.z = entry.home.z + shift * pow(1.0-fall,3.0)
		var recoil := clampf((ms-drop)/minf(150,hold+duration),0,1)
		mat.set_shader_parameter("lift",height*(1.0-fall*fall) + bounce*4*recoil*(1-recoil))
		mat.set_shader_parameter("unroll_phase",t)
		mat.set_shader_parameter("curl",cfg.curl if entry.paper else cfg.rugs_curl)
		mat.set_shader_parameter("wave",cfg.wave if entry.paper else cfg.rugs_wave)
		if entry.paper and mat.shader == Roll:
			var half_width: float = entry.span.x*.5
			var front := half_width*lerpf(.058,1.,smoothstep(0.,.89,t))
			var core: float = .14*(.72+.28*cfg.curl)
			var radius := sqrt(core*core+.014*(.58+.42*cfg.curl)*(half_width-front))
			var shape := Vector3(front,radius,entry.span.y*.48)
			for surface in [mat,walnut]:
				surface.set_shader_parameter("roll_shape",shape)
				surface.set_shader_parameter("roll_center",entry.node.global_position)
			walnut.set_shader_parameter("roll_weight",weight)
		elif mat.shader == Roll:
			# A rug has one moving coil. Center the same occlusion profile on
			# its axle, using the cloth dimensions from opening_spool.
			var front: float = entry.span.x*lerpf(.035,1.,smoothstep(0.,.89,t))
			var core: float = .115*(.72+.28*cfg.rugs_curl)
			var radius: float = sqrt(core*core+.012*(.58+.42*cfg.rugs_curl)*(entry.span.x-front))
			var axle: Vector3 = entry.node.global_position
			axle.x += entry.side*(front-entry.span.x*.5)
			mat.set_shader_parameter("roll_center",axle)
			mat.set_shader_parameter("roll_shape",Vector3(0.,radius,entry.span.y*.48))
	for puff in puffs + flicks:
		if not is_instance_valid(puff): continue
		var mat: ShaderMaterial = puff.material_override
		var sheet: bool = mat.get_shader_parameter("side") == 0.0
		var dust: float = cfg.dust if sheet else cfg.rugs_dust
		var age: float = (paper*1000-cfg.paper_drop_ms) if sheet else (rugs*1000-cfg.rugs_drop_ms)
		var lifetime: float = cfg.dust_ms if sheet else cfg.rug_puff_ms
		var finish: bool = mat.get_shader_parameter("finish")
		if finish:
			# laid_length reaches the free edge at 89% of the unroll.
			age -= (cfg.paper_hold_ms+0.89*cfg.paper_ms) if sheet else (cfg.rugs_hold_ms+0.89*cfg.rugs_ms)
			lifetime = minf(lifetime,350.0)
		puff.visible = dust > 0 and age >= 0 and age < lifetime
		if puff.visible:
			var count := int(cfg.dust_count if sheet else cfg.rug_puff_count)
			puff.multimesh.visible_instance_count = ceili(count*0.5) if finish else count
			mat.set_shader_parameter("curl",cfg.curl if sheet else cfg.rugs_curl)
			mat.set_shader_parameter("phase",age/lifetime)
			mat.set_shader_parameter("dust",dust)
			mat.set_shader_parameter("warmth",cfg.dust_warmth if sheet else cfg.rug_puff_warmth)
			mat.set_shader_parameter("spread",cfg.dust_spread if sheet else cfg.rug_puff_spread)
			mat.set_shader_parameter("scale_factor",cfg.dust_size if sheet else cfg.rug_puff_size)

func clear() -> void:
	tuning = null
	if walnut: walnut.set_shader_parameter("roll_weight",0.)
	walnut = null
	for entry in planes:
		if is_instance_valid(entry.node): _mode(entry,2)
	planes.clear()
	for puff in puffs + flicks:
		if is_instance_valid(puff):
			puff.hide()
			puff.queue_free()
	puffs.clear()
	flicks.clear()
