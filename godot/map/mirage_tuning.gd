extends Control

signal camera_changed()

const Feel = preload("res://map/feel.gd")
# Caption, lower and upper limits, step and display unit.
const CONTROLS := {
	"fade_in_ms":["Glow fade in",0,1000,5," ms"],
	"fade_out_ms":["Glow fade out",0,1500,5," ms"],
	"card_sand":["Card sand",0,3,0.05,"x"],
	"field_sand":["Destination sand",0,3,0.05,"x"],
	"rim_px":["Edge width",0.3,3,0.1," px"],
	"glow":["Glow",0,3,0.05,"x"],
	"density_fx":["Sand density",0,10,0.05,"x"],
	"grain_size":["Grain size",0.2,3,0.05,"x"],
	"grain_speed":["Sand speed",0,3,0.05,"x"],
	"grain_life":["Grain lifetime",0.15,6,0.05," s"],
	"grain_randomness":["Lifetime variation",0,100,1,"%"],
	"grain_wind":["Wind influence",0,5,0.05,"x"],
	"grain_turbulence":["Turbulence",0,5,0.05,"x"],
	"swirl_pulse":["Swirl pulsing",0,2,0.05,"x"],
	"swirl_drift":["Swirl drift",0,3,0.05,"x"],
	"wake_force":["Card airflow",0,4,0.05,"x"],
	"wake_curl":["Corner curl",0,4,0.05,"x"],
	"wake_scale":["Swirl scale",0.25,4,0.05,"x"],
	"wake_ms":["Wake duration",0,1800,5," ms"],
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
	"hand_retract_ms":["Hand Retract",100,800,5," ms"],
	"return_ms":["Return time",100,600,5," ms"],
	"magnet":["Target pull",0,0.35,0.01,"%"],
	"finish":["Satin reflection",0,3,0.05,"x"],
}
const HUD = preload("res://game_hud_style.gd")
const DEFAULTS := {
	"hover": 150, "shimmer": 175, "reveal": 165, "sand": 150,
	"dismiss": 645, "switch": 80, "parallax": 1.5, "inspector_tilt": 6.0, "gap": 24, "table_tilt": 1.5,
	"linger":3000, "gold_time":525, "wind":1.0, "cursor_force":1.35, "cursor_radius":120, "turbulence":0.35, "density":2.7,
}
const SHOP := {"tray_enter":950,"deal":610,"deal_stagger":80,"retract":950,"tray_drag_ms":470,"drag_clear":190,"purchase_flip":585,
	"deck_return":585,"return_stagger":80,"tray_exit":950}
var shop_rows: GridContainer
var shop := SHOP.duplicate()
const CAMERA := {"angle":22.45, "height":1.0}
var camera := CAMERA.duplicate()
var _camera_dragging := false
var pages: TabContainer
const MULTIPLIERS := ["parallax", "wind", "cursor_force", "turbulence", "density"]
const SAND_LIMITS := {
	"dismiss":1500, "linger":6000, "gold_time":2000, "wind":5,
	"cursor_force":5, "cursor_radius":500, "turbulence":5, "density":5,
}
const CAPTIONS := {"dismiss":"Erosion", "linger":"Sand lifetime", "gold_time":"Turn to gold", "wind":"Wind strength",
	"retract":"After draw retract", "tray_drag_ms":"Tray card retract", "drag_clear":"Hand drag clear",
	"cursor_force":"Cursor influence", "cursor_radius":"Cursor radius", "turbulence":"Turbulence", "density":"Grain density",
	"hover": "Hover delay", "sand": "Sand trail", "angle":"Angle from vertical", "height":"Camera height",
	"parallax": "Preview & hand tilt", "inspector_tilt": "Inspector tilt", "gap": "Preview gap", "table_tilt": "Tabletop tilt"}

# Keyed by the first slider in each section. Copy and Reset still operate
# on the existing tab dictionaries, independent of visual grouping.
const SECTIONS := {
	"hover":"Preview timing", "parallax":"Tilt & placement",
	"dismiss":"Dissolve", "wind":"Wind & cursor",
	"tray_enter":"Draw & purchase", "deck_return":"Closing the shop",
	"fade_in_ms":"Selection glow", "card_sand":"Sand grains",
	"grain_wind":"Wind & swirls", "wake_force":"Drag trail",
	"spring":"Hand movement", "inertia":"Dragging", "hand_retract_ms":"Hand timing", "magnet":"Placement & finish",
}
const HELP := {
	"hover":"How long the pointer rests on a card before its preview starts.",
	"shimmer":"How long the faint image shimmers before the print appears.",
	"reveal":"How long the print takes to become fully readable.",
	"sand":"How long the flecks around a newly revealed preview last.",
	"switch":"How long the new print brightens when moving between previews.",
	"parallax":"How far a preview or hand card turns as the pointer moves across it.",
	"inspector_tilt":"Maximum tilt of a card in an open pile.",
	"gap":"Space between a tabletop card and its preview.",
	"table_tilt":"Maximum tilt of an exposed card on the table.",
	"dismiss":"Time for the preview to break into sand.",
	"linger":"How long released sand can stay in the air.",
	"gold_time":"How long grains keep the print colors before turning gold.",
	"wind":"Strength of the background current carrying sand.",
	"cursor_force":"How strongly pointer movement pushes nearby grains.",
	"cursor_radius":"Distance around the pointer where grains feel its movement.",
	"turbulence":"Strength of the swirls in the sand.",
	"density":"Number of grains released by a dissolving preview.",
	"tray_enter":"Time for the tray to slide down into view.",
	"deal":"Time for each drawn card to reach the shop hand.",
	"deal_stagger":"Delay between the two cards drawn together.",
	"retract":"Time to tuck the unit decks above the screen after drawing.",
	"tray_drag_ms":"Time for the tray to slide away when you pick up a support, gear or harvester from it.",
	"drag_clear":"Time for the tray to move away during a shop hand drag or reopen for deck returns.",
	"purchase_flip":"Time for a purchase to fly to its destination.",
	"deck_return":"Time for each unused card to turn over and slide under its deck.",
	"return_stagger":"Delay between unused cards returning to the decks.",
	"tray_exit":"Time for the tray to leave after every card has returned.",
	"angle":"Zero looks straight down. Higher angles show more of the card edges.",
	"height":"Camera distance above the table. The table stays framed.",
	"fade_in_ms":"Time for legal cards, battlefields and bases to light up. Zero shows the glow immediately.",
	"fade_out_ms":"Time for a full glow to disappear. Input and new grains stop immediately. Airborne sand lives on.",
	"rim_px":"Width of the bright line along the card or destination edge.",
	"glow":"Brightness of the soft halo outside the line.",
	"glint_speed":"Speed of the highlight traveling around the edge.",
	"hover_gain":"Extra brightness when the pointer rests on a card or target.",
	"burst":"Flash of light and sand as an order resolves.",
	"card_sand":"Sand emitted by selectable cards. Zero leaves only the glow.",
	"field_sand":"Sand emitted by legal drop targets, including bases. Zero leaves only the glow.",
	"density_fx":"Overall grain count for both cards and destinations.",
	"grain_size":"Size of each grain. Increase density for more grains.",
	"grain_speed":"How fast airborne grains move.",
	"grain_life":"How long selection sand can linger after release.",
	"grain_randomness":"Variation in grain lifetime. Higher values spread out the fade.",
	"grain_wind":"How strongly the wind carries selection sand.",
	"grain_turbulence":"Strength of irregular movement within the airflow.",
	"swirl_pulse":"How much the swirl changes strength over time. Zero removes pulsing.",
	"swirl_drift":"How fast the swirl pattern shifts. Lower values look steadier.",
	"wake_force":"How strongly a dragged card pushes nearby sand.",
	"wake_curl":"How much sand curls around the corners of a dragged card.",
	"wake_scale":"Size of the swirls behind the dragged card.",
	"wake_ms":"How slowly the air settles after the card stops moving.",
	"spring":"Speed at which the hand responds to hovering.",
	"damping":"How quickly the fan settles. Lower values let the cards bounce.",
	"lift":"How far the hovered card rises, as a fraction of its height.",
	"spread":"How far neighboring cards move aside to show the hovered card.",
	"cascade":"Delay between neighboring cards moving in sequence.",
	"inertia":"How strongly moving the cursor tips the dragged card.",
	"drag_tilt":"Maximum tilt while dragging.",
	"grip":"How much the original pickup point influences the card's pose.",
	"impact":"Strength of the landing motion.",
	"hand_retract_ms":"Time for the other cards to move down when a drag starts.",
	"return_ms":"Time for cards to move back into the planning or shop hand.",
	"magnet":"How far a held card shifts toward a legal target.",
	"finish":"Strength of the satin reflection on the card.",
}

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
	body.add_child(pages)
	var hover_rows := _page(pages, "Hover")
	var wind_rows := _page(pages, "Sand")
	shop_rows = _page(pages, "Shop")
	var selection := _page(pages, "Selection FX")
	var motion := _page(pages, "Card Motion")
	var camera_rows := _page(pages, "Camera")
	for key in DEFAULTS.merged(SHOP).merged(Feel.values).merged(CAMERA):
		var rows := wind_rows if key in SAND_LIMITS else hover_rows
		if key in SHOP: rows = shop_rows
		if key in CAMERA: rows = camera_rows
		if key in CONTROLS: rows = selection if key in Feel.SELECTION else motion
		if key in SECTIONS:
			_label(rows, SECTIONS[key], HUD.BRASS)
			for column in 2: rows.add_child(HSeparator.new())
		var caption := _label(rows, CONTROLS[key][0] if key in CONTROLS else CAPTIONS.get(key, key.capitalize()))
		var slider := HSlider.new()
		slider.custom_minimum_size = Vector2(150, 22)
		slider.max_value = SAND_LIMITS.get(key, {"parallax":2.0, "gap":160, "inspector_tilt":12.0, "table_tilt":5.0}.get(key, 500.0))
		slider.step = 0.05 if key in MULTIPLIERS else {"cursor_radius":1, "gap":1, "inspector_tilt":0.1, "table_tilt":0.1}.get(key, 5.0)
		slider.scrollable = false
		if key in SHOP: slider.max_value = 1500 if key == "tray_drag_ms" else 950
		if key in CAMERA:
			slider.min_value = 0.0 if key == "angle" else 0.7
			slider.max_value = 35.0 if key == "angle" else 1.6
			slider.step = 0.05 if key == "angle" else 0.01
			slider.value = camera[key]
			slider.drag_started.connect(func(): _camera_dragging = true)
			slider.drag_ended.connect(func(_changed):
				_camera_dragging = false
				_apply_camera())
		elif key in CONTROLS:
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
		if key in HELP:
			for part in [caption, slider, value]:
				part.mouse_filter = MOUSE_FILTER_STOP
				part.tooltip_text = HELP[key]
		value.custom_minimum_size.x = 56
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		slider.value_changed.connect(_adjust.bind(key, value))
	_summary = _label(body, "")
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_button(actions, "Reset", _reset)
	_copy = _button(actions, "Copy settings", _copy_settings, "primary")
	_copy.size_flags_horizontal = SIZE_EXPAND_FILL
	get_tree().call_group("oasis_playtest", "attach_tuning", self, actions)
	_refresh()
	pages.tab_changed.connect(func(_index): _refresh())
	resized.connect(_resize_panel)
	_resize_panel()

func _resize_panel() -> void:
	# Keep Reset and Copy reachable even on a short window.
	pages.custom_minimum_size = Vector2(510, clampf(size.y - 172.0, 100.0, 510.0))
	_panel.reset_size()
	_clamp_panel()

func _page(pages: TabContainer, title: String) -> GridContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	pages.add_child(scroll)
	var rows := GridContainer.new()
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	rows.columns = 3
	rows.add_theme_constant_override("h_separation", 12)
	rows.add_theme_constant_override("v_separation", 6)
	scroll.add_child(rows)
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
	if key == "angle": return "%.2f deg" % _sliders[key].value
	if key == "height": return "%.2fx" % _sliders[key].value
	if key in CONTROLS:
		var unit: String = CONTROLS[key][4]
		var amount: float = Feel.values[key]
		if unit == "%" and CONTROLS[key][2] <= 1.0: amount *= 100.0
		return String.num(amount, 2) + unit
	if key in SHOP: return "%d ms" % shop[key]
	if key in ["table_tilt", "inspector_tilt"]: return "%.1f°" % timings[key]
	if key in ["gap", "cursor_radius"]: return "%d px" % timings[key]
	return "%.2f×" % timings[key] if key in MULTIPLIERS else "%d ms" % timings[key]

func _adjust(amount: float, key: String, value: Label) -> void:
	if key in CAMERA:
		# A track click may change the value before drag_started. Let that
		# event finish before deciding whether this was a keyboard adjustment.
		if not _camera_dragging: _apply_camera.call_deferred()
	elif key in CONTROLS:
		Feel.values[key] = amount
		if key == "finish": RenderingServer.global_shader_parameter_set("oasis_satin", amount)
	elif key in SHOP: shop[key] = int(amount)
	else: timings[key] = amount if key in MULTIPLIERS or key in ["table_tilt", "inspector_tilt"] else int(amount)
	value.text = _format(key)
	_refresh()

func _apply_camera() -> void:
	if _camera_dragging: return
	var changed := false
	for key in CAMERA:
		var amount: float = _sliders[key].value
		if not is_equal_approx(amount, camera[key]):
			camera[key] = amount
			changed = true
	if changed: camera_changed.emit()

func _refresh() -> void:
	_summary.text = "Readable after %d ms" % (timings.hover + timings.shimmer + timings.reveal)
	if pages.current_tab == 1: _summary.text = "Try dismissing a preview to see the sand"
	if pages.current_tab == 2: _summary.text = "Applies to the next Shop animation"
	if pages.current_tab in [3,4]: _summary.text = "Hover a setting for help. Changes apply live."
	if pages.current_tab == 5: _summary.text = "Release to apply. The view fits the table."
	_copy.text = "Copy settings"

func _reset() -> void:
	var defaults := SHOP if pages.current_tab == 2 else DEFAULTS
	if pages.current_tab == 3: defaults = Feel.SELECTION
	if pages.current_tab == 4: defaults = Feel.MOTION
	if pages.current_tab == 5: defaults = CAMERA
	for key in defaults:
		_sliders[key].value = defaults[key]
	if pages.current_tab == 5: _apply_camera()

func current_settings() -> Dictionary:
	var page := pages.get_current_tab_control()
	var values := timings.merged(shop).merged(Feel.values).merged(camera)
	var settings := {}
	for key in _sliders:
		if page.is_ancestor_of(_sliders[key]): settings[key] = values[key]
	return settings

func tab_note() -> String:
	return "Oasis " + str(pages.get_current_tab_control().name) + " " + JSON.stringify(current_settings())

func _copy_settings() -> void:
	if pages.current_tab == 5:
		DisplayServer.clipboard_set("Oasis Camera (angle from vertical in degrees, height multiplier) " + JSON.stringify(camera))
	elif pages.current_tab >= 3:
		DisplayServer.clipboard_set(tab_note())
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
