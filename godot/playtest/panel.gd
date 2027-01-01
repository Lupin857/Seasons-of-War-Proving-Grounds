extends CanvasLayer

const HUD = preload("res://game_hud_style.gd")
const Reports = preload("res://playtest/reports.gd")
var reports := Reports.new()
var trigger: Button
var backdrop := ColorRect.new()
var preview := TextureRect.new()
var pin := Label.new()
var attach := CheckBox.new()
var details := Label.new()
var log_view := RichTextLabel.new()
var draft := TextEdit.new()
var status := Label.new()
var save: Button
var frame: Image
var view := {}
var was_paused := false
var previous_focus: Control
var in_capture := false
var note_count := 0
var send: Button
var pending := ""
var pending_view := {}
var pending_image := false
var sending_settings := false
var settings_button: Button
const SETTINGS_HINT := "Save this tab as the project defaults and send it to Codex."
var defaults_saved := false
var timer := 0.0
var previous_window_mode := Window.MODE_WINDOWED

func _button(parent: Node, title: String, action: Callable, role := "secondary") -> Button:
	var btn := Button.new()
	btn.text = title
	HUD.apply(btn, role, true)
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn

func _text(parent: Control, label: Label, title: String, px := 15, tint := Color("#c8ccc7")) -> void:
	label.text = title
	label.add_theme_font_size_override("font_size",px)
	label.add_theme_color_override("font_color",tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)

func _ready() -> void:
	add_to_group("oasis_playtest")
	trigger = _button(self, "F8  ·  Notes", open.bind(true), "surface")
	trigger.tooltip_text = "F8 captures the game. F7 opens notes without an image."
	trigger.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	trigger.offset_left = -145
	trigger.offset_right = -12
	trigger.offset_top = 52
	trigger.offset_bottom = 86
	backdrop.color = Color("#070e13c9")
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.hide()
	var panel := PanelContainer.new()
	var style := HUD.band(24,20)
	style.bg_color = Color("#152020")
	style.set_corner_radius_all(12)
	style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel",style)
	backdrop.add_child(panel)
	panel.anchor_left = 0.045
	panel.anchor_right = 0.955
	panel.anchor_top = 0.07
	panel.anchor_bottom = 0.93
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation",14)
	panel.add_child(body)
	var head := HBoxContainer.new()
	body.add_child(head)
	_text(head, Label.new(), "OASIS   /   Playtest",24,HUD.BRASS)
	_button(head,"Reports",_folder)
	_button(head,"Resume   Esc",close,"surface")
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation",24)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(columns)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.45
	columns.add_child(left)
	_text(left, details, "",16,HUD.CREAM)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.mouse_filter = Control.MOUSE_FILTER_STOP
	preview.mouse_default_cursor_shape = Control.CURSOR_CROSS
	preview.gui_input.connect(_point)
	left.add_child(preview)
	pin.text = "+"
	pin.add_theme_font_size_override("font_size",32)
	pin.add_theme_color_override("font_color",Color("#ffe193"))
	pin.add_theme_color_override("font_outline_color",Color("#1b0b07"))
	pin.add_theme_constant_override("outline_size",7)
	pin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.add_child(pin)
	preview.resized.connect(_place_pin)
	attach.text = "Include game screenshot"
	left.add_child(attach)
	_text(left, Label.new(),"Click the preview to mark a spot. Right-click clears it. Check for private cards before sending.",14)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation",10)
	columns.add_child(right)
	_text(right,Label.new(),"Notes this session",20,HUD.CREAM)
	_text(right,Label.new(),"Save on this PC or send the note, match details and optional image to Codex for cataloging.",14)
	log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_view.selection_enabled = true
	log_view.scroll_following = true
	log_view.add_theme_font_size_override("normal_font_size",16)
	log_view.add_theme_stylebox_override("normal",HUD.band(12,10))
	right.add_child(log_view)
	draft.placeholder_text = "Describe what you noticed…"
	draft.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	draft.custom_minimum_size.y = 98
	draft.add_theme_font_size_override("font_size",16)
	right.add_child(draft)
	var actions := HBoxContainer.new()
	right.add_child(actions)
	save = _button(actions,"Save note",submit.bind(false),"surface")
	send = _button(actions,"Send to Codex",submit.bind(true),"primary")
	send.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(right,status,"",14,HUD.BRASS)
	status.custom_minimum_size.y = 48

func _input(event: InputEvent) -> void:
	if in_capture and (event is InputEventMouse or event is InputEventScreenTouch):
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed or event.echo: return
	if event.keycode == KEY_F11:
		get_viewport().set_input_as_handled()
		if in_capture or backdrop.visible or get_viewport().gui_is_dragging(): return
		var window := get_window()
		if window.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]:
			window.mode = previous_window_mode
		else:
			previous_window_mode = window.mode
			window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
	elif event.keycode in [KEY_F7,KEY_F8]:
		get_viewport().set_input_as_handled()
		if backdrop.visible: close()
		else: open(event.keycode == KEY_F8)
	elif backdrop.visible and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
	elif backdrop.visible and event.keycode == KEY_ENTER and event.ctrl_pressed:
		get_viewport().set_input_as_handled()
		submit(true)

func open(with_image: bool) -> void:
	if in_capture or backdrop.visible: return
	var dragging := get_viewport().gui_is_dragging()
	in_capture = true
	previous_focus = get_viewport().gui_get_focus_owner()
	was_paused = get_tree().paused
	get_tree().paused = true
	trigger.hide()
	view = reports.describe(get_parent().map_screen,get_window().size)
	frame = null
	preview.texture = null
	if with_image:
		await RenderingServer.frame_post_draw
		frame = get_viewport().get_texture().get_image()
		if frame != null and not frame.is_empty():
			preview.texture = ImageTexture.create_from_image(frame)
		else: frame = null
	attach.button_pressed = frame != null
	status.text = "Capture failed. Text only." if with_image and not frame else "Ctrl + Enter sends. Esc resumes play."
	# Keep the drag mesh and guides alive until the screenshot has been read.
	if dragging:
		if get_viewport().gui_is_dragging(): get_viewport().gui_cancel_drag()
		if frame: status.text = "Drag captured and cancelled. Esc resumes play."
	preview.visible = frame != null
	attach.visible = frame != null
	preview.get_parent().visible = frame != null
	details.text = "Round %s   /   %s   ·   %s × %s" % [view.get("round","–"),str(view.phase).capitalize(),view.pixels[0],view.pixels[1]]
	backdrop.show()
	_place_pin()
	if reports.waiting: status.text = "Sending to Codex..."
	else: draft.grab_focus()
	in_capture = false

func close() -> void:
	if not backdrop.visible: return
	draft.release_focus()
	backdrop.hide()
	trigger.text = "Sending..." if reports.waiting else "F8  ·  Notes"
	trigger.show()
	get_tree().paused = was_paused
	if is_instance_valid(previous_focus) and previous_focus.is_visible_in_tree(): previous_focus.grab_focus()

func _image_rect() -> Rect2:
	var pixels := Vector2(frame.get_size())
	var fit := pixels * minf(preview.size.x/pixels.x,preview.size.y/pixels.y)
	return Rect2((preview.size-fit)*0.5,fit)

func _point(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed or reports.waiting or not frame: return
	var rect := _image_rect()
	if event.button_index == MOUSE_BUTTON_RIGHT: view.erase("pin_percent_from_top_left")
	elif event.button_index == MOUSE_BUTTON_LEFT and rect.has_point(event.position):
		var p: Vector2 = (event.position-rect.position)/rect.size
		view.pin_percent_from_top_left = [snappedf(p.x*100,0.1), snappedf(p.y*100,0.1)]
		attach.button_pressed = true
	_place_pin()

func _place_pin() -> void:
	pin.visible = frame != null and view.has("pin_percent_from_top_left")
	if pin.visible:
		var rect := _image_rect()
		var xy: Array = view.pin_percent_from_top_left
		pin.position = rect.position + rect.size * Vector2(xy[0],xy[1])/100.0 - pin.size/2

func _folder() -> void:
	if DirAccess.make_dir_recursive_absolute(reports.archive) == OK: OS.shell_open(reports.archive)

func _busy(value: bool) -> void:
	if is_instance_valid(settings_button): settings_button.disabled = value
	send.disabled = value
	save.disabled = value
	draft.editable = not value
	attach.disabled = value

func attach_tuning(tuning: Control, actions: Control) -> void:
	settings_button = _button(actions, "Send to Codex", _send_settings.bind(tuning))
	settings_button.tooltip_text = SETTINGS_HINT
	settings_button.disabled = reports.waiting

func _send_settings(tuning) -> void:
	if reports.waiting: return
	var tab := str(tuning.pages.get_current_tab_control().name)
	defaults_saved = reports.save_tab(tab,tuning.current_settings())
	var message: String = tuning.tab_note()
	var context := reports.describe(get_parent().map_screen,get_window().size)
	context["defaults_saved"] = defaults_saved
	_deliver(message,context,null,true,true)

func submit(to_codex: bool) -> void:
	if not backdrop.visible or reports.waiting: return
	var message := draft.text.strip_edges()
	if message.is_empty() or message.length() > 4000:
		status.text = "Write a note of 1 to 4,000 characters."
		return
	var context := view.duplicate(true)
	if not attach.button_pressed: context.erase("pin_percent_from_top_left")
	_deliver(message,context,frame if attach.button_pressed else null,to_codex,false)

func _deliver(message: String, context: Dictionary, image: Image, to_codex: bool, settings: bool) -> void:
	var error := reports.record(message,context,image,to_codex)
	if not error.is_empty():
		status.text = error
		if settings: _settings_status("Applied, retry send" if defaults_saved else "Save failed",error)
		return
	if not settings: draft.clear()
	if not to_codex:
		_catalog(message, context, image != null, "Saved locally")
		status.text = "Saved locally. Esc resumes play."
		draft.grab_focus()
		return
	pending = message
	pending_view = context
	pending_image = image != null
	sending_settings = settings
	if settings: settings_button.text = "Sending..."
	status.text = "Sending to Codex..."
	_busy(true)

func _settings_status(caption: String, detail: String) -> void:
	if not is_instance_valid(settings_button): return
	var button := settings_button
	button.text = caption
	button.tooltip_text = detail
	await get_tree().create_timer(3.0).timeout
	if is_instance_valid(button) and button.text == caption:
		button.text = "Send to Codex"
		button.tooltip_text = SETTINGS_HINT

func _catalog(message: String, context: Dictionary, image: bool, delivery: String) -> void:
	note_count += 1
	var title := "%d   /   %s   /   Round %s   /   %s" % [note_count, delivery, context.get("round","-"), str(context.phase).capitalize()]
	if image: title += "   ·   Screenshot"
	log_view.push_color(HUD.BRASS)
	log_view.add_text(title + "\n")
	log_view.pop()
	log_view.add_text(message + "\n\n")

func _process(delta: float) -> void:
	if not reports.waiting: return
	timer -= delta
	if timer > 0: return
	timer = 0.25
	var result := reports.poll()
	if result.is_empty(): return
	_busy(false)
	if result.get("received") == true:
		_catalog(pending, pending_view, pending_image, "Received")
		status.text = "Received by Codex."
		trigger.text = "Received   F7"
	else:
		if not sending_settings: draft.text = pending
		status.text = "Saved locally. " + str(result.error)
		trigger.text = "Retry   F6" if sending_settings else "Retry   F7"
	if sending_settings:
		var sent: bool = result.get("received") == true
		var caption := "Applied + sent" if sent else "Applied, retry send"
		if not defaults_saved: caption = "Sent, save failed" if sent else "Save failed"
		_settings_status(caption,status.text + (" Project defaults saved." if defaults_saved else " Could not save project defaults."))
		sending_settings = false
	if backdrop.visible: draft.grab_focus()
	pending = ""
	pending_view = {}
	pending_image = false
