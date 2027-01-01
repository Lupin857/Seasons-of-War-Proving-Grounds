extends RefCounted

# One action for both the tabletop bell and Space. Query the live state
# again on press because the board may have changed during a drag or flight.
var formation
var playback
var dialog: Control
var dialog_label := ""
var accept: Callable
var ready: Callable
var last_label := ""
var last_enabled := false

func reset() -> void:
	formation = null
	playback = null
	dialog = null
	accept = Callable()
	ready = Callable()

func offer(panel: Control, words: String, action: Callable, allowed := Callable()) -> void:
	dialog = panel
	dialog_label = words
	accept = action
	ready = allowed

func label(s) -> String:
	if is_instance_valid(s.modal):
		return dialog_label if s.modal == dialog else ""
	var state = s.rules.state
	match state.phase:
		"formation": return "Fight"
		"battle":
			if is_instance_valid(playback) and playback.step == playback.frames.size() - 1:
				return "Return"
	if state.active != 0: return ""
	if not state.deployment.is_empty(): return ""
	match state.phase:
		"shop": return "Finish Shop" if state.market.fence_offers.is_empty() else "Pass offer"
		"move":
			if s.selected.is_empty(): return "Skip"
			return "Attack" if not s.rules.at(1,state.order.at).is_empty() else "Move"
		"produce_move": return "Finish"
	return ""

func available(s, words: String) -> bool:
	if words.is_empty() or not s.on_map or not s.is_visible_in_tree(): return false
	if s.placing_order or s.resolving_motion or s.get_tree().paused: return false
	if s.get_viewport().gui_is_dragging() or is_instance_valid(s.drag_mesh) or not s.drag_action.is_empty(): return false
	if s.has_meta("returning_hand") or is_instance_valid(s.board_fan) or s.focused_field >= 0: return false
	if is_instance_valid(s.modal):
		return s.modal == dialog and accept.is_valid() and (not ready.is_valid() or ready.call())
	var state = s.rules.state
	if not state.deployment.is_empty(): return false
	match state.phase:
		"formation": return is_instance_valid(formation) and formation.can_lock_formation()
		"battle": return is_instance_valid(playback) and playback.can_return_to_map()
		"shop": return s.merchant.can_finish(s)
		"move": return s.selected.is_empty() or s.rules.can_stage_move(0,state.order.at,s.selected)
		"produce_move": return true
	return false

func refresh(s, build := false) -> void:
	if not s.on_map or not s.rules or not is_instance_valid(s.content): return
	var words := label(s)
	var enabled := available(s,words)
	if build:
		s.table_bell.build(s,words,enabled,activate.bind(s))
	elif last_label != words or last_enabled != enabled:
		s.table_bell.update_state(words,enabled)
	if is_instance_valid(dialog) and dialog == s.modal and s.table_bell.button.get_index() < dialog.get_index():
		s.move_child(s.table_bell.button,-1)
	last_label = words
	last_enabled = enabled

func activate(s) -> void:
	var words := label(s)
	if not available(s,words) or words != last_label: return
	s.table_bell.ring()
	if is_instance_valid(s.modal):
		accept.call()
		return
	match s.rules.state.phase:
		"formation": formation.lock_formation()
		"battle": playback.proceed.emit()
		"shop": s.merchant.finish(s)
		"move":
			if s.selected.is_empty(): s._finish_order()
			else: s._confirm_move()
		"produce_move": s._finish_order()

func shortcut(s, event: InputEvent) -> bool:
	if not s.on_map or not event is InputEventKey or event.keycode != KEY_SPACE: return false
	if not s.is_visible_in_tree() or not s.rules or s.hover_preview.tuning.is_open(): return false
	if event.alt_pressed or event.ctrl_pressed or event.meta_pressed or event.shift_pressed: return false
	var focus = s.get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or focus is CheckButton: return false
	if label(s).is_empty(): return false
	if event.pressed and not event.echo: activate(s)
	return true
