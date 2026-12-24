extends Control

const Feel = preload("res://map/feel.gd")
# Caption, lower and upper limits, step and display unit.
const CONTROLS := {
	"rim_px":["Edge width",0.3,3,0.1," px"],
	"glow":["Glow",0,3,0.05,"x"],
	"density_fx":["Sand density",0,3,0.05,"x"],
	"grain_size":["Grain size",0.2,3,0.05,"x"],
	"grain_speed":["Sand speed",0,3,0.05,"x"],
	"grain_life":["Grain lifetime",0.15,2,0.05," s"],
	"glint_speed":["Traveling light",0,3,0.05,"x"],
	"hover_gain":["Hover brightness",1,3,0.05,"x"],
	"burst":["Order burst",0,3,0.05,"x"],
	"spring":["Hand speed",20,48,1," rad/s"],
	"damping":["Damping",0.65,1.15,0.01,""],
	"lift":["Hover lift",0,0.2,0.005,"%"],
	"spread":["Fan spread",0,0.65,0.01,"%"],
	"cascade":["Neighbor delay",0,25,1," ms"],
	"inertia":["Drag inertia",0,2,0.05,"x"],
	"drag_tilt":["Drag tilt",0,24,0.1," deg"],
	"grip":["Grip influence",0,1,0.01,"%"],
	"impact":["Landing impact",0,2,0.05,"x"],
	"return_ms":["Return time",100,600,5," ms"],
	"magnet":["Target pull",0,0.35,0.01,"%"],
	"finish":["Satin reflection",0,3,0.05,"x"],
}
const HUD = preload("res://game_hud_style.gd")
const DEFAULTS := {
	"hover": 150, "shimmer": 40, "reveal": 110, "sand": 150,
	"dismiss": 645, "switch": 80, "parallax": 1.0, "inspector_tilt": 6.0, "gap": 24, "table_tilt": 1.5,
	"linger":3000, "gold_time":525, "wind":1.0, "cursor_force":1.35, "cursor_radius":120, "turbulence":0.35, "density":2.0,
}
const SHOP := {"tray_enter":450,"deal":310,"deal_stagger":80,"retract":350,"drag_clear":190,"purchase_flip":310,"tray_exit":370}
var shop := SHOP.duplicate()
var pages: TabContainer
const MULTIPLIERS := ["parallax", "wind", "cursor_force", "turbulence", "density"]
const CAPTIONS := {"dismiss":"Erosion", "linger":"Sand lifetime", "gold_time":"Turn to gold", "wind":"Wind strength",
	"cursor_force":"Cursor influence", "cursor_radius":"Cursor radius", "turbulence":"Turbulence", "density":"Grain density",
	"hover": "Hover delay", "sand": "Sand trail",
	"parallax": "Preview & hand tilt", "inspector_tilt": "Inspector tilt", "gap": "Preview gap", "table_tilt": "Tabletop tilt"}

# The preview and hover timer share this dictionary, including after Reset.
var timings: Dictionary = DEFAULTS.duplicate()
var _sliders := {}
var _panel: PanelContainer
var _summary: Label
var _copy: Button

func _enter_tree() -> void:
	RenderingServer.global_shader_parameter_set("oasis_satin", Feel.values.finish)

func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set("oasis_satin", 1.0)

func setup() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if not (OS.has_feature("oasis_playtest") or OS.is_debug_build()):
		set_process_input(false)
		return
	_panel = PanelContainer.new()
	_panel.hide()
	_panel.position = Vector2(14, 94)
	_panel.mouse_filter = MOUSE_FILTER_STOP
	_panel.mouse_force_pass_scroll_events = false
	var plate := HUD.band(14, 12)
	plate.set_border_width_all(1)
	plate.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", plate)
	add_child(_panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_panel.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := _label(header, "Tabletop tuning", HUD.BRASS)
	title.add_theme_font_size_override("font_size", 19)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.mouse_filter = MOUSE_FILTER_STOP
	title.mouse_default_cursor_shape = CURSOR_MOVE
	title.gui_input.connect(_drag_header)
	_button(header, "Hide   F6", _panel.hide)
	pages = TabContainer.new()
	pages.custom_minimum_size = Vector2(434, 330)
	body.add_child(pages)
	var hover_rows := _page(pages, "Hover")
	var wind_rows := _page(pages, "Sand")
	var shop_rows := _page(pages, "Shop")
	var selection := _page(pages, "Selection FX")
	var motion := _page(pages, "Card Motion")
	for key in DEFAULTS.merged(SHOP).merged(Feel.values):
		var rows := wind_rows if key in ["dismiss", "linger", "gold_time", "wind", "cursor_force", "cursor_radius", "turbulence", "density"] else hover_rows
		if key in SHOP: rows = shop_rows
		if key in CONTROLS: rows = selection if key in Feel.SELECTION else motion
		_label(rows, CONTROLS[key][0] if key in CONTROLS else CAPTIONS.get(key, key.capitalize()))
		var slider := HSlider.new()
		slider.custom_minimum_size = Vector2(150, 22)
		slider.max_value = 2.0 if key in MULTIPLIERS else {"dismiss":1000, "linger":3000, "gold_time":1500, "gap":160, "inspector_tilt":12.0, "table_tilt":5.0}.get(key, 500.0)
		slider.step = 0.05 if key in MULTIPLIERS else {"cursor_radius":1, "gap":1, "inspector_tilt":0.1, "table_tilt":0.1}.get(key, 5.0)
		if key in SHOP: slider.max_value = 950
		if key in CONTROLS:
			var config: Array = CONTROLS[key]
			slider.min_value = config[1]
			slider.max_value = config[2]
			slider.step = config[3]
			slider.value = Feel.values[key]
		else:
			slider.value = shop[key] if key in SHOP else timings[key]
		rows.add_child(slider)
		_sliders[key] = slider
		var value := _label(rows, _format(key), HUD.BRASS)
		value.custom_minimum_size.x = 56
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		slider.value_changed.connect(_adjust.bind(key, value))
	_summary = _label(body, "")
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_button(actions, "Reset", _reset)
	_copy = _button(actions, "Copy settings", _copy_settings, "primary")
	_copy.size_flags_horizontal = SIZE_EXPAND_FILL
	_refresh()
	pages.tab_changed.connect(func(_index): _refresh())
	resized.connect(_clamp_panel)

func _page(pages: TabContainer, title: String) -> GridContainer:
	var rows := GridContainer.new()
	rows.name = title
	rows.columns = 3
	rows.add_theme_constant_override("h_separation", 12)
	rows.add_theme_constant_override("v_separation", 6)
	pages.add_child(rows)
	return rows

func _input(event: InputEvent) -> void:
	if _panel == null: return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F6:
		_panel.visible = not _panel.visible
		_clamp_panel()
		get_viewport().set_input_as_handled()

func avoid_panel(rect: Rect2) -> Rect2:
	if _panel == null or not _panel.is_visible_in_tree(): return rect
	var panel := _panel.get_global_rect().grow(12)
	if rect.intersects(panel):
		if panel.end.y + rect.size.y <= size.y:
			rect.position.y = panel.end.y
		elif panel.position.y >= rect.size.y:
			rect.position.y = panel.position.y - rect.size.y
		elif panel.end.x + rect.size.x <= size.x:
			rect.position.x = panel.end.x
		else:
			rect.position.x = maxf(0, panel.position.x - rect.size.x)
	return rect

func contains_point(point: Vector2) -> bool:
	return _panel != null and _panel.is_visible_in_tree() and _panel.get_global_rect().has_point(point)

func contains_pointer() -> bool:
	return contains_point(get_global_mouse_position())

func _drag_header(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_panel.position += event.relative
		_clamp_panel()

func _clamp_panel() -> void:
	_panel.position = _panel.position.clamp(Vector2.ZERO, (size - _panel.size).max(Vector2.ZERO))

func _format(key: String) -> String:
	if key in CONTROLS:
		var unit: String = CONTROLS[key][4]
		var amount: float = Feel.values[key]
		if unit == "%": amount *= 100.0
		return String.num(amount, 2) + unit
	if key in SHOP: return "%d ms" % shop[key]
	if key in ["table_tilt", "inspector_tilt"]: return "%.1f°" % timings[key]
	if key in ["gap", "cursor_radius"]: return "%d px" % timings[key]
	return "%.2f×" % timings[key] if key in MULTIPLIERS else "%d ms" % timings[key]

func _adjust(amount: float, key: String, value: Label) -> void:
	if key in CONTROLS:
		Feel.values[key] = amount
		if key == "finish": RenderingServer.global_shader_parameter_set("oasis_satin", amount)
	elif key in SHOP: shop[key] = int(amount)
	else: timings[key] = amount if key in MULTIPLIERS or key in ["table_tilt", "inspector_tilt"] else int(amount)
	value.text = _format(key)
	_refresh()

func _refresh() -> void:
	_summary.text = "Readable after %d ms" % (timings.hover + timings.shimmer + timings.reveal)
	if pages.current_tab == 2: _summary.text = "Applies to the next Shop animation"
	if pages.current_tab >= 3: _summary.text = "Try a hover or drag to feel the change"
	_copy.text = "Copy settings"

func _reset() -> void:
	var defaults := SHOP if pages.current_tab == 2 else DEFAULTS
	if pages.current_tab == 3: defaults = Feel.SELECTION
	if pages.current_tab == 4: defaults = Feel.MOTION
	for key in defaults:
		_sliders[key].value = defaults[key]

func _copy_settings() -> void:
	if pages.current_tab >= 3:
		var group := Feel.SELECTION if pages.current_tab == 3 else Feel.MOTION
		var settings := {}
		for key in group: settings[key] = Feel.values[key]
		DisplayServer.clipboard_set("Oasis " + str(pages.get_current_tab_control().name) + " " + JSON.stringify(settings))
	elif pages.current_tab == 2: DisplayServer.clipboard_set("Oasis Shop (ms) " + JSON.stringify(shop))
	else: DisplayServer.clipboard_set("Oasis Mirage (ms, tilt degrees, gap/radius px, parallax/wind/cursor_force/turbulence/density multipliers) " + JSON.stringify(timings))
	_copy.text = "Copied"

func _label(parent: Control, caption: String, color := HUD.CREAM) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _button(parent: Control, caption: String, action: Callable, role := "secondary") -> Button:
	var button := Button.new()
	button.text = caption
	HUD.apply(button, role, true)
	button.pressed.connect(action)
	parent.add_child(button)
	return button
