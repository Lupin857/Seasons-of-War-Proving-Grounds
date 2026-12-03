extends PanelContainer

signal changed(settings: Dictionary)
signal replay(opening: bool)
signal scene_requested
signal exited

const Tuning = preload("res://visual_tuning.gd")
const Motion = preload("res://game_motion.gd")
const Hud = preload("res://game_hud_style.gd")
const PHASES := ["shop","mobilize","battle"]

var store: Dictionary
var values: Dictionary
var sliders := {}
var labels := {}
var presets := OptionButton.new()
var name_box := LineEdit.new()
var status := Label.new()
var transfer := TextEdit.new()
var body := VBoxContainer.new()
var action_buttons: Array[Button] = []
var phase_picker := OptionButton.new()
var seed_box := SpinBox.new()
var roster_box := SpinBox.new()
var equipment := CheckButton.new()
var tabs := TabContainer.new()
var preview_entrance: Button
var preview_purchase: Button
var effect_checks := {}
var heading := Label.new()

func phase() -> String:
	return PHASES[maxi(0,phase_picker.selected)]

func set_phase(next: String) -> void:
	var index := PHASES.find(next)
	phase_picker.select(maxi(0,index))
	var current := phase()
	heading.text = "Table Lab · "+current.capitalize()
	preview_entrance.text = "Replay deal" if current=="shop" else "Replay entrance"
	preview_purchase.visible = current=="shop"

func preview_settings() -> Dictionary:
	var settings := values.duplicate()
	for key in effect_checks:
		settings[key] = effect_checks[key].button_pressed
	return settings


func _ready() -> void:
	store = Tuning.read_presets()
	var loaded = store.profiles.get(store.active,{})
	values = Tuning.clean(loaded if loaded is Dictionary else {})
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -380
	offset_right = -10
	offset_top = 10
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#292522")
	style.border_color = Color("#9a8460")
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	add_theme_stylebox_override("panel",style)
	var layout := VBoxContainer.new()
	add_child(layout)
	var header := HBoxContainer.new()
	layout.add_child(header)
	heading.text = "Table Lab"
	heading.add_theme_font_size_override("font_size",18)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	_button(header,"Hide",func():
		body.visible = not body.visible
		header.get_child(1).text = "Hide" if body.visible else "Show"
		if not body.visible: reset_size())
	action_buttons.append(_button(header,"Exit",func(): exited.emit()))
	layout.add_child(body)

	var scene := HBoxContainer.new()
	body.add_child(scene)
	for tab in PHASES: phase_picker.add_item(tab.capitalize())
	Hud.apply(phase_picker,"secondary",true)
	phase_picker.accessibility_name = "Preview phase"
	phase_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scene.add_child(phase_picker)
	phase_picker.item_selected.connect(func(index: int):
		set_phase(PHASES[index])
		scene_requested.emit())
	action_buttons.append(_button(scene,"Reroll",func():
		seed_box.set_value_no_signal(randi_range(1,2147483646))
		scene_requested.emit()))

	var setup := HBoxContainer.new()
	body.add_child(setup)
	_number(setup,seed_box,"Seed",1,2147483646,73)
	_number(setup,roster_box,"Roster",3,9,6)
	action_buttons.append(_button(setup,"Apply",func():
		seed_box.apply()
		roster_box.apply()
		scene_requested.emit()))
	equipment.text = "Gear and tokens"
	equipment.button_pressed = true
	body.add_child(equipment)
	equipment.toggled.connect(func(_on): scene_requested.emit())

	var replay_row := HBoxContainer.new()
	body.add_child(replay_row)
	preview_entrance = _button(replay_row,"Replay deal",func(): replay.emit(true))
	preview_purchase = _button(replay_row,"Replay purchase",func(): replay.emit(false))
	action_buttons.append_array([preview_entrance,preview_purchase])

	body.add_child(tabs)
	for group_name in Tuning.GROUPS:
		var scroll := ScrollContainer.new()
		scroll.name = group_name
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		tabs.add_child(scroll)
		var fields := VBoxContainer.new()
		fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(fields)
		if group_name=="Phase motion":
			_add_effect(fields,"animations","Play animations",not Motion.reduced)
			_add_effect(fields,"battle_ink","Battle ink",true)
			_add_effect(fields,"battle_notes","Ability notes",true)
			_add_effect(fields,"battle_sounds","Battle sounds",true)
		for field in Tuning.GROUPS[group_name]:
			_add_slider(fields,field)

	presets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(presets)
	presets.item_selected.connect(_load_preset)
	var save_row := HBoxContainer.new()
	body.add_child(save_row)
	name_box.placeholder_text = "Preset name"
	name_box.text = str(store.active)
	name_box.max_length = 40
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_row.add_child(name_box)
	_button(save_row,"Save",_save)
	_button(save_row,"Defaults",func():
		_apply(Tuning.clean())
		status.text = "Defaults loaded. Save to keep them.")

	var json_row := HBoxContainer.new()
	body.add_child(json_row)
	_button(json_row,"Copy",_copy)
	_button(json_row,"Show JSON",func(): transfer.visible = not transfer.visible)
	_button(json_row,"Apply JSON",_import)
	transfer.custom_minimum_size.y = 86
	transfer.placeholder_text = "Paste a copied preset here"
	transfer.hide()
	body.add_child(transfer)
	status.text = "Reuse a seed to compare timings on the same cards."
	status.add_theme_font_size_override("font_size",14)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(status)
	_rebuild_preset_list()
	set_phase("shop")
	get_viewport().size_changed.connect(_fit)
	_fit()

func _fit() -> void:
	var window := get_viewport().get_visible_rect()
	offset_left = -minf(380.0,window.size.x-20.0)
	tabs.custom_minimum_size.y = clampf(window.size.y-285.0,105.0,220.0)

func _number(parent: Control, box: SpinBox, title: String, low: int, high: int, initial: int) -> void:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size",14)
	parent.add_child(label)
	box.min_value = low
	box.max_value = high
	box.value = initial
	box.accessibility_name = title
	box.get_line_edit().add_theme_font_size_override("font_size",14)
	parent.add_child(box)
	if box==seed_box: box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _add_effect(parent: Control, key: String, title: String, initial: bool) -> void:
	var control := CheckButton.new()
	control.text = title
	control.button_pressed = initial
	parent.add_child(control)
	effect_checks[key] = control
	control.toggled.connect(func(_on): changed.emit(values.duplicate()))

func _button(parent: Control, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	Hud.apply(b,"secondary",true)
	b.add_theme_font_size_override("font_size",14)
	parent.add_child(b)
	b.pressed.connect(action)
	return b

func _add_slider(parent: Control, field: Array) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var caption := Label.new()
	caption.text = field[1]
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.add_theme_font_size_override("font_size",14)
	row.add_child(caption)
	var amount := Label.new()
	amount.text = "%0.2f" % values[field[0]]
	amount.add_theme_font_size_override("font_size",14)
	row.add_child(amount)
	var slider := HSlider.new()
	slider.min_value = field[2]
	slider.max_value = field[3]
	slider.step = field[4]
	slider.set_value_no_signal(values[field[0]])
	slider.custom_minimum_size.x = 112
	row.add_child(slider)
	sliders[field[0]] = slider
	labels[field[0]] = amount
	slider.value_changed.connect(func(value):
		values[field[0]] = value
		amount.text = "%0.2f" % value
		changed.emit(values.duplicate()))

func _apply(settings: Dictionary) -> void:
	values = Tuning.clean(settings)
	for key in values:
		sliders[key].set_value_no_signal(values[key])
		labels[key].text = "%0.2f" % values[key]
	changed.emit(values.duplicate())

func _rebuild_preset_list() -> void:
	presets.clear()
	presets.add_item("Saved presets")
	var names: Array = store.profiles.keys()
	names.sort()
	for preset in names: presets.add_item(preset)
	presets.select(maxi(0,names.find(store.active)+1))

func _save() -> void:
	var label := name_box.text.strip_edges()
	if label.is_empty():
		label = "My table"
		name_box.text = label
	store.profiles[label] = values.duplicate()
	store.active = label
	status.text = "Saved and applied: "+label if Tuning.write_presets(store) else "Could not save settings. Use Copy settings to keep a copy."
	_rebuild_preset_list()

func _load_preset(index: int) -> void:
	if index==0: return
	var label := presets.get_item_text(index)
	name_box.text = label
	_apply(store.profiles[label])
	store.active = label
	status.text = "Applied: "+label if Tuning.write_presets(store) else "Applied for this session."

func _copy() -> void:
	transfer.text = JSON.stringify(values,"  ")
	transfer.show()
	transfer.grab_focus()
	transfer.select_all()
	DisplayServer.clipboard_set(transfer.text)
	status.text = "Settings selected. Use your copy shortcut if needed."

func _import() -> void:
	var parsed = JSON.parse_string(transfer.text)
	if not parsed is Dictionary or not parsed.keys().any(func(key): return sliders.has(key)):
		status.text = "Paste settings copied from Table Lab."
		return
	_apply(parsed)
	status.text = "Settings applied. Save to keep them."

func set_preview_busy(locked: bool) -> void:
	for b in action_buttons: b.disabled = locked
	phase_picker.disabled = locked
	equipment.disabled = locked
