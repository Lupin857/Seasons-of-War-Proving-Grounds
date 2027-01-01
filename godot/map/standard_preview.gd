extends Node

# The lab borrows only public art and the tabletop lighting. Its temporary
# World3D never moves the match camera, pauses playback or spends an action.
const Handoff = preload("res://map/standard_handoff.gd")
const Stack = preload("res://map/attachment_stack.gd")
const L = preload("res://map_lab/layout.gd")
var tuning
var screen
var outcome := OptionButton.new()
var layers := SpinBox.new()
var looping := CheckBox.new()
var timeline := HSlider.new()
var pause_button: Button
var counter: Label
var picture: SubViewportContainer
var stage: SubViewport
var take: Handoff
var playing := false
var time := 0.

static func install(settings, column: VBoxContainer) -> void:
	var lab := new()
	lab.name = "StandardPreview"
	settings.add_child(lab)
	lab.setup(settings,column)

func setup(settings, column: VBoxContainer) -> void:
	tuning = settings
	screen = tuning.get_parent().screen
	var rows: GridContainer = tuning._fold(column,"Replacement preview")
	for title in ["Moon wins","Sun wins","Both fall"]: outcome.add_item(title)
	outcome.tooltip_text = "Preview either winner or a simultaneous loss. No battle is consumed."
	rows.add_child(outcome)
	var depth_label: Label = tuning._label(rows,"Attachments")
	depth_label.tooltip_text = "Add visible Shield sheets under the example fighter on each side."
	layers.max_value = 8
	layers.rounded = true
	layers.value = 2
	layers.tooltip_text = depth_label.tooltip_text
	rows.add_child(layers)
	tuning._button(rows,"Replay",replay,"primary").tooltip_text = "Start the replacement in an isolated 3D view. You can also drag the timeline."
	pause_button = tuning._button(rows,"Pause",_toggle)
	pause_button.disabled = true
	looping.text = "Loop"
	rows.add_child(looping)
	tuning._button(rows,"Close",close)
	timeline.max_value = 1.
	timeline.step = .001
	timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline.custom_minimum_size.x = 120
	timeline.scrollable = false
	timeline.tooltip_text = "Scrub the standards. Released grains run independently."
	rows.add_child(timeline)
	counter = tuning._label(rows,"0 ms")
	rows.visibility_changed.connect(func():
		if not rows.is_visible_in_tree(): close())
	outcome.item_selected.connect(_rebuild)
	layers.value_changed.connect(_rebuild)
	timeline.value_changed.connect(_seek)
	tuning.standards_changed.connect(_retime)
	set_process(false)

func _retime(_replay: bool) -> void:
	if not is_instance_valid(take): return
	time = timeline.value*take.duration()
	_sample()

func _rebuild(_value) -> void:
	if is_instance_valid(picture): replay()

func close() -> void:
	if is_instance_valid(picture):
		picture.hide()
		picture.queue_free()
	picture = null
	take = null
	playing = false
	time = 0.
	pause_button.disabled = true
	pause_button.text = "Pause"
	counter.text = "0 ms"
	timeline.set_value_no_signal(0.)
	set_process(false)

func _toggle() -> void:
	if not is_instance_valid(take): return
	if time>=take.duration(): time = 0.
	playing = not playing
	pause_button.text = "Pause" if playing else "Resume"

func _seek(value: float) -> void:
	if not is_instance_valid(take): replay()
	if not is_instance_valid(take): return
	playing = false
	pause_button.text = "Resume"
	time = value*take.duration()
	_sample()

func _place() -> void:
	var panel: Rect2 = tuning._panel.get_global_rect()
	var frame: Vector2 = tuning.size
	var right := frame.x-panel.end.x
	var side := minf(frame.y-32.,maxf(180.,maxf(right,panel.position.x)-28.))
	picture.size = Vector2.ONE*side
	var x := panel.end.x+right*.5 if right>=panel.position.x else panel.position.x*.5
	picture.global_position = Vector2(x-side*.5,(frame.y-side)*.5)

func replay() -> void:
	close()
	if not is_instance_valid(screen) or not screen.field_cards.has(1) or not is_instance_valid(screen.field_cards[1].mesh):
		counter.text = "Open map"
		return
	picture = SubViewportContainer.new()
	tuning.add_child(picture)
	tuning.move_child(picture,0)
	picture.stretch = true
	picture.mouse_filter = Control.MOUSE_FILTER_STOP
	_place()
	stage = SubViewport.new()
	stage.own_world_3d = true
	stage.gui_disable_input = true
	picture.add_child(stage)
	var cam := Camera3D.new()
	stage.add_child(cam)
	cam.environment = screen.map_environment
	cam.position = Vector3(0,11.,11.*tan(deg_to_rad(tuning.battle.battle_angle)))
	cam.look_at(Vector3.ZERO)
	cam.fov = 33.+maxf(layers.value-4.,0.)*1.4
	for lamp in screen.table.get_children():
		if lamp is DirectionalLight3D:
			var copy := lamp.duplicate(0) as DirectionalLight3D
			stage.add_child(copy)
			copy.global_transform = lamp.global_transform
	var top = screen.tabletop
	var paper: ShaderMaterial = top.layers[top.sheet.get_texture()]
	var ground := MeshInstance3D.new()
	ground.mesh = top.surface_meshes[paper]
	ground.material_override = paper.duplicate()
	ground.position.y = L.PAPER_Y
	stage.add_child(ground)
	var original: MeshInstance3D = screen.field_cards[1].mesh
	var field := original.duplicate(0) as MeshInstance3D
	stage.add_child(field)
	field.position = Vector3.UP*original.position.y
	take = Handoff.new()
	stage.add_child(take)
	var host := {"hover_preview":screen.hover_preview,"table":{"cam":cam}}
	take.prepare(host,field,0,null,cam)
	take.winner = [0,1,-1][outcome.selected]
	take.phase = 2
	take.deck_depth = int(layers.value)
	var span := L.WORLD_CARD/L.Stock.FACE_SIZE
	for seat in 2:
		var sign_x := -1. if seat==0 else 1.
		var point := Vector3(sign_x*L.WORLD_CARD.x*1.78,L.CONTACT_Y+(take.deck_depth+1)*Stack.PITCH,-sign_x*L.WORLD_CARD.y*1.10)
		take.top = point.y+L.TileStock.FACE_Y
		var pose := Transform3D(Basis.from_scale(Vector3(span.x,1.,span.y)),point)
		for i in take.deck_depth+1:
			var art: String = screen.rules.state.cards["Drifter"].art if i==0 else screen.rules.state.combat.sh.map_art
			var card: MeshInstance3D = screen.table._card(take,art,Vector3.ZERO)
			L.TileStock.apply(card,false)
			card.transform = Stack.tucked(pose,i,tuning.battle)
	pause_button.disabled = false
	playing = true
	set_process(true)
	_sample()

func _sample() -> void:
	take.sample(time)
	counter.text = "%d ms" % roundi(time*1000.)
	timeline.set_value_no_signal(time/take.duration())

func _process(delta: float) -> void:
	_place()
	if not playing: return
	time += delta
	if time>=take.duration():
		if looping.button_pressed:
			if time>take.duration()+.4: time = 0.
		else:
			time = take.duration()
			playing = false
			pause_button.text = "Replay"
	_sample()
