extends Node
## Canvas layouts sample the same physical print as the tabletop.
## One viewport per used title renders the print and serves every copy of it.

const Stock = preload("res://card_stock.gd")
const Shape = preload("res://card_shape.gd")
const Tuning = preload("res://visual_tuning.gd")
const PRINT_SIZE := Vector2i(320,443)
const CACHE_KEY := &"oasis_print_views"
const WARM_FRAMES := 6

static var reading_finish: ShaderMaterial

var views: Dictionary = {}
var lighting: Dictionary = Tuning.clean()
var warming: Dictionary = {}

static func texture(card_name: String, for_reading := false) -> Texture2D:
	var tree := Engine.get_main_loop() as SceneTree
	if for_reading or tree==null: return Stock.source_art(card_name)
	return _cache(tree)._texture_for(card_name.get_slice(" → ",0))

static func _cache(tree: SceneTree):
	var cache = tree.get_meta(CACHE_KEY,null) if tree.has_meta(CACHE_KEY) else null
	if not is_instance_valid(cache):
		cache = new()
		cache.name="OasisPrintViews"
		var profiles := Tuning.read_presets()
		cache.lighting=Tuning.clean(profiles.profiles.get(profiles.active,{}))
		tree.set_meta(CACHE_KEY,cache)
		tree.root.add_child.call_deferred(cache)
	return cache

static func reading_material() -> ShaderMaterial:
	if reading_finish==null:
		reading_finish = ShaderMaterial.new()
		reading_finish.shader = preload("res://inspect_card.gdshader")
		reading_finish.set_shader_parameter("corner_width_fraction",Shape.CORNER_FRACTION)
	return reading_finish

static func face(card_name: String, printed_size: Vector2, for_reading: = false, artwork: Texture2D = null) -> TextureRect:
	var art: = _rect(printed_size)
	art.texture = artwork if artwork else texture(card_name, for_reading)
	if for_reading: art.material = reading_material()
	return art

static func turnable_face(card_name: String, printed_size: Vector2) -> TextureRect:
	var art := _rect(printed_size)
	var cache = _cache(Engine.get_main_loop() as SceneTree)
	var view: SubViewport = cache._make_view(card_name,true)
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	art.add_child(view)
	art.texture=view.get_texture()
	return art

static func _rect(printed_size: Vector2) -> TextureRect:
	var art := TextureRect.new()
	art.name="Art"
	art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode=TextureRect.STRETCH_SCALE
	art.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	art.mouse_filter=Control.MOUSE_FILTER_IGNORE
	art.size=printed_size
	return art

func _texture_for(card_name: String) -> Texture2D:
	if views.has(card_name): return views[card_name].get_texture()
	var view := _make_view(card_name)
	if DisplayServer.get_name()!="headless":
		# WebGL can compile a print's shader after the first draw. Keep this
		# buffer updating until the stock and light have appeared together.
		view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
		warming[view]=WARM_FRAMES
		if not RenderingServer.frame_post_draw.is_connected(_warm_prints):
			RenderingServer.frame_post_draw.connect(_warm_prints)
	add_child(view)
	views[card_name]=view
	return view.get_texture()

func _warm_prints() -> void:
	if not is_inside_tree(): return
	for view: SubViewport in warming.keys():
		warming[view]-=1
		if warming[view]>0: continue
		view.render_target_update_mode=SubViewport.UPDATE_DISABLED
		warming.erase(view)
	if warming.is_empty(): RenderingServer.frame_post_draw.disconnect(_warm_prints)

func _make_view(card_name: String, phase_print := false) -> SubViewport:
	var view := SubViewport.new()
	view.name="PrintStage"
	view.size=Vector2i(Stock.source_art(card_name).get_size()) if phase_print else PRINT_SIZE
	view.transparent_bg=true
	view.world_3d=World3D.new()
	view.render_target_update_mode=SubViewport.UPDATE_ONCE

	var env := Environment.new()
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color(0.957,0.957,0.949)
	env.ambient_light_energy=lighting.ambient
	var world := WorldEnvironment.new()
	world.environment=env
	view.add_child(world)
	var key := DirectionalLight3D.new()
	key.light_energy=lighting.sun_energy
	key.light_color=Color.WHITE.lerp(Color("#ffd4a4"),lighting.sun_warmth)
	key.rotation_degrees=Vector3(-lighting.sun_angle,lighting.sun_direction,0)
	view.add_child(key)

	var card := Stock.make(card_name)
	card.name="PhysicalCard"
	if phase_print:
		for side in 2:
			card.set_surface_override_material(side,Stock.phase_material(card.get_surface_override_material(side)))
	view.add_child(card)
	var camera := Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect=Camera3D.KEEP_WIDTH
	camera.size=Stock.FACE_SIZE.x
	camera.position=Vector3.UP*4.0
	camera.rotation.x=-PI*.5
	camera.current=true
	view.add_child(camera)
	return view
