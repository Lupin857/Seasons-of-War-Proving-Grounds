extends SceneTree

# Source-only workbench. No match or feedback session is loaded.
const Lab = preload("res://map_lab/map_lab.tscn")
const Stock = preload("res://card_stock.gd")
const Tile = preload("res://map/tile_stock.gd")
const L = preload("res://map_lab/layout.gd")
const WearSettings = preload("res://map/wear_settings.gd")
var duels := preload("res://tests/wear_duel_lab.gd").new()
const Prints = {
	"Moisture Harvester":"18.webp", "Smithy":"dec22/090.png", "Assassin":"dec22/034.png",
	"Dew Collector":"dec22/000.png", "Ration Line":"dec22/088.png",
	"Red order back":"prints/red.png", "Blue order back":"prints/blue.png", "Unit back":"prints/unit.png"
}
# Presentation presets scale the real material controls. First row leaves defaults intact.
const KEYS = ["light_micro","light_hairline","light_surface","light_deep","light_edges","light_smudge"]
const PRESETS = {
	"Game defaults":[1,1,1,1,1,1],
	"Barely handled":[.4,.15,0,0,.1,.1],
	"Sleeve rub":[1.8,.8,0,0,.2,.1],
	"Table slide":[1.2,1.6,1.3,.4,.2,.2],
	"Shuffled edges":[.6,.6,.3,0,1.8,.5],
	"Thumb polish":[.6,.4,0,0,.35,1.8],
	"Regular play":[1.1,.95,.8,.4,1,.85],
	"Soft corners":[.8,.6,.5,.2,2,.8],
	"Grit and scuffs":[1.7,1.8,1.6,1.1,1,1.5],
	"Long campaign":[2,1.7,1.9,2,2,1.8]
}
var screen
var tuning
var stage
var card: MeshInstance3D
var area := Control.new()
var photo := TextureRect.new()
var paper := ColorRect.new()
var art := OptionButton.new()
var choice := OptionButton.new()
var condition := OptionButton.new()
const LEVELS := ["Near mint","Lightly played","Moderately played","Heavily played","Damaged"]
const LIMITS := [0,9831,36045,58982,64880,65536]
var daylight := OptionButton.new()
var number := SpinBox.new()
var column := VBoxContainer.new()
var scroll := ScrollContainer.new()
var wear_section: Control
var info := Label.new()
var sliders := {}
var defaults: Dictionary
var zoom := 1.
var tilt := Vector2.ZERO
var pan := Vector2.ZERO
var spinning := false
var clean := false
var table := false
var held := false
var mask := false
var batch := false
var drag := 0
var clock := 0.
var sweep: Button
var mode: Button
var send_button: Button
var receipt := Label.new()
var reports := preload("res://playtest/reports.gd").new()
var isolate := OptionButton.new()
const MARK_KEYS = ["light_smudge_color","light_pockmarks","light_specks"]
var save_keys = KEYS + MARK_KEYS + ["light_wear","light_scratch","light_scratch_visible","light_scratch_depth","light_card_normal","light_card_gloss"]

func _initialize():
	start.call_deferred()

func start():
	root.title = "Oasis  /  Card wear studio"
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	screen._reset_fixture(true)
	await create_timer(.8).timeout
	app.process_mode = Node.PROCESS_MODE_DISABLED
	tuning = screen.hover_preview.tuning
	defaults = tuning.lighting.duplicate()
	stage = screen.hover_preview.view._stage
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	photo.texture = stage.get_texture()
	card = Stock.make("res://art/map/18.webp")
	Tile.apply(card,false)
	screen.table.add_child(card)
	var layer := CanvasLayer.new()
	layer.layer = 120
	root.add_child(layer)
	var wrap := HBoxContainer.new()
	layer.add_child(wrap)
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wrap.add_theme_constant_override("separation",0)
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(area)
	paper.color = Color("#282d2b")
	for node in [paper,photo]:
		area.add_child(node)
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	area.clip_contents = true
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	wrap.add_child(panel)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#171b1a")
	panel.add_theme_stylebox_override("panel",bg)
	panel.add_child(scroll)
	scroll.custom_minimum_size.x = 352
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var margin := MarginContainer.new()
	for side in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+side,16)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(margin)
	margin.add_child(column)
	column.add_theme_constant_override("separation",7)
	label("OASIS    /    WEAR STUDIO",19)
	duels.setup(self)
	var jump := button(column,"F6    Battle wear controls",_jump_to_wear)
	var key_event := InputEventKey.new()
	key_event.keycode = KEY_F6
	jump.shortcut = Shortcut.new()
	jump.shortcut.events = [key_event]
	jump.tooltip_text = "Jump between the simulator and its F6 settings. Send to Codex saves the wear controls."
	for title in tuning.DAYLIGHT: daylight.add_item("Lighting   /   "+title)
	column.add_child(daylight)
	daylight.item_selected.connect(set_daylight)
	for key in Prints: art.add_item(key)
	for key in PRESETS: choice.add_item(key)
	column.add_child(art)
	column.add_child(choice)
	art.item_selected.connect(func(_i): refresh())
	choice.item_selected.connect(func(_i): preset())
	for grade in LEVELS: condition.add_item(grade)
	column.add_child(condition)
	condition.item_selected.connect(func(i): number.value = randi_range(LIMITS[i],LIMITS[i+1]-1))
	var line := row()
	number.min_value = 0
	number.max_value = 65535
	number.value = 7481
	number.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	number.value_changed.connect(func(_n): refresh())
	line.add_child(number)
	button(line,"Reroll seed",func(): number.value = randi_range(0,65535))
	mode = button(column,"View on table",toggle_table)
	line = row()
	button(line,"Reset view",reset_view)
	button(line,"Clean",func(): clean = !clean; refresh(),true)
	button(line,"Mask",func(): mask = !mask; refresh(),true)
	line = row()
	button(line,"Held finish",func(): held = !held; pose(),true)
	var touch := button(line,"Touch",duels.touch)
	touch.tooltip_text = "Preview a fading pickup mark on the visible battle specimens."
	duels.viewing.item_selected.connect(func(_i): touch.visible = duels.active())
	sweep = button(line,"Sweep light",func(): spinning = !spinning; clock = 0.,true)
	column.add_child(info)
	info.add_theme_color_override("font_color",Color("#efca8c"))
	label("Drag to tilt   ·   Wheel to zoom\nRight-drag to pan   ·   Double-click to reset",13)
	send_button = button(column,"Send to Codex",send_wear)
	send_button.tooltip_text = "Save card finish and wear only. Lighting, seed and inspection modes stay local."
	receipt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	receipt.add_theme_font_size_override("font_size",13)
	column.add_child(receipt)
	for title in ["All wear","Smudges only","Pockmarks only","Brown specks only"]:
		isolate.add_item(title)
	isolate.item_selected.connect(func(_i): refresh())
	column.add_child(isolate)
	label("Mask   /   Red scuffs · Blue chips and creases\nGreen oils · Cyan pits · Gold dirt",12)
	slider("light_smudge","Smudge gloss",0,4)
	slider("light_smudge_color","Smudge tint",0,4)
	slider("light_pockmarks","Pockmark depth",0,4)
	slider("light_specks","Brown specks",0,4)
	slider("light_scratch_visible","Scratch at rest",0,5)
	slider("light_scratch_depth","Scratch depth",0,4)
	slider("light_scratch","All scratches")
	slider("light_angle","Sun elevation",30,70,1)
	slider("light_direction","Sun rotation",-180,180,1)
	slider("light_card_normal","Linen relief")
	slider("light_card_gloss","Card gloss")
	slider("light_wear","Wear intensity")
	var names := ["Micro-abrasions","Hairlines","Surface marks","Deep scratches","Edges"]
	for i in names.size(): slider(KEYS[i],names[i])
	for title in WearSettings.GROUPS:
		label(title,16)
		if not wear_section: wear_section = column.get_child(-1)
		for key in WearSettings.GROUPS[title]:
			var entry: Array = WearSettings.GROUPS[title][key]
			slider(key,entry[0],entry[1],entry[2],entry[3],entry[4])
			sliders[key].tooltip_text = WearSettings.HELP[key]
			save_keys.append(key)
	button(column,"Restore game lighting",restore)
	button(column,"Back to top",func(): scroll.scroll_vertical = 0)
	area.gui_input.connect(pointer)
	area.resized.connect(pose)
	await process_frame
	refresh()
	if "--verify" in OS.get_cmdline_user_args(): await verify()

func row() -> HBoxContainer:
	var line := HBoxContainer.new()
	column.add_child(line)
	return line

func label(text:String,size_px:int):
	var item := Label.new()
	item.text = text
	item.add_theme_font_size_override("font_size",size_px)
	item.add_theme_color_override("font_color",Color("#e0c599"))
	column.add_child(item)

func button(parent:Control,text:String,action:Callable,toggle:=false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func _jump_to_wear():
	var offset := int(wear_section.position.y)
	scroll.scroll_vertical = 0 if scroll.scroll_vertical >= offset - 10 else offset

func slider(key:String,title:String,lo:=0.,hi:=2.,step_size:=.05,unit:=""):
	var line := row()
	var caption := Label.new()
	caption.add_theme_font_size_override("font_size",14)
	caption.custom_minimum_size.x = 164
	line.add_child(caption)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step_size
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(s)
	sliders[key] = s
	s.value = defaults[key]
	caption.text = title+"  "+str(s.value)+unit
	s.value_changed.connect(func(v):
		caption.text = title+"  "+str(snappedf(v,.01))+unit
		if not batch: refresh())

func preset():
	batch = true
	for i in KEYS.size():
		sliders[KEYS[i]].value = defaults[KEYS[i]]*PRESETS.values()[choice.selected][i]
	batch = false
	refresh()

func set_daylight(i:int):
	var settings: Dictionary = tuning.daylight_settings(tuning.DAYLIGHT.keys()[i])
	spinning = false
	sweep.button_pressed = false
	batch = true
	for key in ["light_angle","light_direction"]: sliders[key].value = settings[key]
	batch = false
	refresh()

func restore():
	batch = true
	for key in sliders: sliders[key].value = defaults[key]
	choice.select(0)
	isolate.select(0)
	daylight.select(0)
	spinning = false
	sweep.button_pressed = false
	batch = false
	refresh()

func refresh():
	var path: String = "res://art/map/"+Prints.values()[art.selected]
	var settings: Dictionary = tuning.daylight_settings(tuning.DAYLIGHT.keys()[daylight.selected])
	for k in sliders: settings[k] = sliders[k].value
	# Isolation is local to this preview. Save only actual slider values.
	if isolate.selected != 0:
		settings.light_edges = 0.
		settings.light_scratch = 0.
		if isolate.selected != 1:
			settings.light_smudge = 0.
			settings.light_smudge_color = 0.
		if isolate.selected != 2: settings.light_pockmarks = 0.
		if isolate.selected != 3: settings.light_specks = 0.
	if clean: settings.light_wear = 0.
	tuning._set_lighting(settings)
	if mask: tuning._diagnose(6)
	duels.refresh()
	if duels.active():
		pose()
		return
	card.set_surface_override_material(0,Stock._face_ink(path,false))
	# Match Tile.expose's mesh and shader for an exact 16-bit cosmetic seed.
	var seed_id := int(number.value)
	condition.select(Tile._profile(seed_id).z)
	Tile.expose_seed(card,seed_id)
	for item in [card,stage.stock]:
		item.set_instance_shader_parameter("studio_reverse",1.)
		item.set_surface_override_material(0,card.get_active_material(0))
		item.set_surface_override_material(1,card.get_active_material(0))
	stage.stock.set_surface_override_material(2,card.get_active_material(2))
	stage.copy_wear(card)
	stage.stock.mesh = card.mesh
	pose()
func pose():
	if not stage or area.size.y<2: return
	if duels.active():
		duels.pose()
		return
	card.visible = table
	paper.visible = not table
	photo.visible = not table
	var angle := Vector3(-tilt.y,0.,-tilt.x)
	for item in [stage.stock,card]:
		item.rotation_degrees = angle
		if art.selected>=5: item.rotate_object_local(Vector3.BACK,PI)
		item.set_instance_shader_parameter("held_satin",float(held))
	var bounds := area.size
	var h := minf(bounds.y*.86,bounds.x*.82/Stock.FACE_SIZE.aspect())
	if table:
		var lift := absf(sin(deg_to_rad(tilt.x)))*L.WORLD_CARD.x*.5+absf(sin(deg_to_rad(tilt.y)))*L.WORLD_CARD.y*.5
		var at := Vector2(bounds.x*.30,bounds.y*.31)+pan
		card.global_position = screen.table._project(at,L.CONTACT_Y+lift+(2.*Tile.FACE_Y if art.selected>=5 else 0.)+(.15 if held else .008))
		card.scale = Vector3(L.WORLD_CARD.x/Stock.FACE_SIZE.x,1.,L.WORLD_CARD.y/Stock.FACE_SIZE.y)
		stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	else:
		var view_size := Vector2(h*Stock.FACE_SIZE.aspect(),h)*1.2*zoom
		photo.size = view_size
		photo.position = (bounds-view_size)*.5+pan
		var render_size := Vector2i((view_size*root.get_final_transform().get_scale().x*2.).ceil())
		if render_size.y>4096: render_size = Vector2i(4096*Stock.FACE_SIZE.aspect(),4096)
		if stage.size!=render_size: stage.size = render_size
		stage.camera.fov = rad_to_deg(2.*atan(Stock.FACE_SIZE.y*1.2/10.))
		stage.render_target_update_mode = SubViewport.UPDATE_ONCE

	info.text = ("Map camera" if table else "Mirage   %d%%" % roundi(zoom*100))+"   /   Seed %d" % int(number.value)

func reset_view():
	tilt = Vector2.ZERO
	pan = Vector2.ZERO
	zoom = 1.
	pose()

func toggle_table():
	table = !table
	mode.text = "Inspect in Mirage" if table else "View on table"
	reset_view()

func pointer(e:InputEvent):
	if e is InputEventMouseButton:
		if e.double_click: reset_view(); return
		if e.button_index in [1,2]:
			drag = e.button_index if e.pressed else 0
		if (duels.active() or not table) and e.pressed and e.button_index in [4,5]:
			var old := zoom
			zoom = clampf(zoom*(1.15 if e.button_index==4 else 1./1.15),.5,3.)
			var p: Vector2 = e.position-area.size*.5
			if duels.active():
				for panel in duels.panels:
					if panel.clip.visible and panel.clip.get_rect().has_point(e.position):
						p = e.position-panel.clip.get_rect().get_center()
						break
			pan = p-(p-pan)*zoom/old
			pose()
	if e is InputEventMouseMotion and drag:
		if drag==2 or e.shift_pressed: pan += e.relative
		else: tilt = (tilt+e.relative*.12).clamp(Vector2(-89,-89),Vector2(89,89))
		pose()

func wear_snapshot() -> Dictionary:
	# Read again at Send time so other F6 changes survive an open studio.
	var path := reports.repo.path_join("godot").path_join(reports.Presets.FILE)
	var disk := reports.Presets.read(path)
	if not disk.has("Lighting"): return {}
	var values: Dictionary = disk.Lighting
	for key in save_keys:
		if not values.has(key): return {}
		values[key] = sliders[key].value
	return values

func send_wear():
	if reports.waiting: return
	var values := wear_snapshot()
	if values.is_empty() or not reports.save_tab("Lighting",values):
		receipt.text = "Save failed. Check the project defaults."
		return
	for key in save_keys: defaults[key] = values[key]
	var context := reports.describe(null,root.size)
	context.merge({"defaults_saved":true,"source":"Wear Studio"})
	var error := reports.record("Oasis Lighting "+JSON.stringify(values),context,null,true)
	send_button.disabled = reports.waiting
	receipt.text = "Saved. Sending..." if error.is_empty() else "Saved. "+error

func _process(delta:float) -> bool:
	duels.update_touch()
	if reports.waiting:
		var reply := reports.poll()
		if not reply.is_empty():
			send_button.disabled = false
			receipt.text = "Saved and sent." if reply.get("received",false) else "Saved. "+str(reply.get("error","Delivery failed."))
	if spinning:
		clock += delta
		var center: float = tuning.daylight_settings(tuning.DAYLIGHT.keys()[daylight.selected]).light_direction
		sliders.light_direction.value = center+34.*sin(clock*1.15)
	return false

func verify():
	duels.select_view(duels.LIBRARY)
	var failed := false
	var initial_ssao: bool = screen.map_environment.ssao_enabled
	var initial_shadows: bool = screen.table.sun.shadow_enabled
	for i in tuning.DAYLIGHT.size():
		daylight.select(i)
		set_daylight(i)
		if stage.key.light_energy != screen.table.sun.light_energy:
			print("FAIL: ", "Daylight mismatch ",i)
			failed = true
	restore()
	for i in Prints.size():
		art.select(i)
		refresh()
		var mat: ShaderMaterial = stage.stock.get_active_material(0)
		if mat != card.get_active_material(0) or mat.get_shader_parameter("linen") != Stock.Linen.normal_map():
			print("FAIL: ", "Ink or linen mismatch ",i)
			failed = true
		if stage.stock.get_instance_shader_parameter("wear_seed") != card.get_instance_shader_parameter("wear_seed"):
			print("FAIL: ", "Wear seed mismatch ",i)
			failed = true
		if mat.get_shader_parameter("wear_marks") != preload("res://map/wear_marks.png"):
			print("FAIL: ", "Wear mask mismatch ",i)
			failed = true
		if stage.stock.get_active_material(2) != Tile.edge:
			print("FAIL: ", "Cardstock edge mismatch ",i)
			failed = true
	for i in PRESETS.size():
		choice.select(i)
		preset()
	art.select(3)
	choice.select(8)
	number.value = 60317
	preset()
	for tag in ["previous","inspect","strong","depth","tilt","mask","reverse","edge","table"]:
		if tag=="previous": sliders.light_scratch_visible.value = 0.
		if tag=="inspect": sliders.light_scratch_visible.value = 1.
		if tag=="strong": sliders.light_scratch_visible.value = 4.
		if tag=="depth": sliders.light_scratch_depth.value = 4.
		if tag=="tilt":
			sliders.light_scratch_visible.value = defaults.light_scratch_visible
			sliders.light_scratch_depth.value = defaults.light_scratch_depth
		if tag=="mask":
			number.value = 64896
			mask = true
			reset_view()
			refresh()
		if tag=="reverse":
			art.select(7)
			refresh()
		if tag=="edge":
			mask = false
			art.select(3)
			tilt = Vector2(0.,85.)
			refresh()
		if tag=="tilt":
			tilt = Vector2(8,-12)
			pose()
		if tag=="table": toggle_table()
		if stage.stock.get_instance_shader_parameter("wear_fold") != Tile.crease_uv(int(number.value)):
			print("FAIL: ", "Crease mismatch ",tag)
			failed = true
		for i in 6: await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("res://../.playtest/native-wear-"+tag+".png")
		if root.get_texture().get_image().save_png(path)!=OK:
			print("FAIL: ", "Could not save ",path)
			failed = true
	toggle_table()
	restore()
	var samples: Array[Image] = []
	for i in 4:
		isolate.select(maxi(1,i))
		clean = i==0
		refresh()
		for frame in 5: await RenderingServer.frame_post_draw
		var scale := root.get_final_transform().get_scale()
		var crop := root.get_texture().get_image().get_region(Rect2i((photo.position+photo.size*.09)*scale,photo.size*.82*scale))
		samples.append(crop)
		if i>0 and crop.get_data()==samples[0].get_data():
			print("FAIL: ", "Isolated layer invisible ",i)
			failed = true
	var dim := samples[0].get_size()
	var sheet := Image.create(dim.x*4,dim.y,false,samples[0].get_format())
	for i in 4: sheet.blit_rect(samples[i],Rect2i(Vector2i.ZERO,dim),Vector2i(i*dim.x,0))
	sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/wear-surface-comparison.png"))
	# Inspect a small area at native Studio zoom with each control raised.
	var detail := Image.create(900,480,false,samples[0].get_format())
	var locations := [Vector2(.79,.44), Vector2(.677,.196),Vector2(.518,.725)]
	sliders.light_pockmarks.value = 2.5
	sliders.light_smudge_color.value = 1.5
	sliders.light_specks.value = 2.5
	for i in 3:
		isolate.select(i+1)
		zoom = 3.
		pan = Vector2.ZERO
		pose()
		pan = (.5*Vector2.ONE-locations[i])*photo.size/1.2
		for j in 2:
			clean = j==0
			refresh()
			for frame in 4: await RenderingServer.frame_post_draw
			var center := Vector2i(area.size*.5*root.get_final_transform().get_scale())
			var rect := Rect2i(center-Vector2i(150,120),Vector2i(300,240))
			detail.blit_rect(root.get_texture().get_image(),rect,Vector2i(300*i,240*j))
	detail.save_png(ProjectSettings.globalize_path("res://../.playtest/wear-details.png"))
	# Exercise the real F6 save on a disposable copy, never send a test note.
	var original_repo := reports.repo
	reports.repo = original_repo.path_join(".playtest/wear-save-test")
	var path := reports.repo.path_join("godot").path_join(reports.Presets.FILE)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var fixture := reports.Presets.tabs.duplicate(true)
	fixture.Lighting.light_direction = 17.
	var out := FileAccess.open(path,FileAccess.WRITE)
	out.store_string(JSON.stringify(fixture))
	out.close()
	sliders.light_scratch_visible.value = 2.35
	sliders.light_scratch_depth.value = 1.65
	sliders.light_smudge_color.value = .55
	sliders.light_pockmarks.value = 1.45
	sliders.light_specks.value = 1.25
	var snapshot := wear_snapshot()
	if not reports.save_tab("Lighting",snapshot):
		print("FAIL: ", "Cannot save fixture")
		failed = true
	var saved := reports.Presets.read(path)
	for key in save_keys:
		if not is_equal_approx(saved.Lighting[key],sliders[key].value):
			print("FAIL: ", "Saved value mismatch ",key)
			failed = true
	if saved.Lighting.light_direction != 17. or saved.Lighting.light_scratch_visible != 2.35 or saved.Lighting.light_scratch_depth != 1.65:
		print("FAIL: ", "Fixture lighting changed")
		failed = true
	reports.repo = original_repo
	reports.Presets.tabs.Lighting.merge(defaults,true)
	if screen.map_environment.ssao_enabled != initial_ssao or screen.table.sun.shadow_enabled != initial_shadows:
		print("FAIL: ", "Viewer changed shadow or SSAO settings")
		failed = true
	clean = true
	refresh()
	if tuning.lighting.light_wear != 0.:
		print("FAIL: ", "Clean did not disable wear")
		failed = true
	clean = false
	restore()
	if not is_equal_approx(tuning.lighting.light_wear,defaults.light_wear):
		print("FAIL: ", "Restore did not recover wear")
		failed = true
	print("FAIL: viewer" if failed else "PASS native viewer")
	quit(int(failed))

