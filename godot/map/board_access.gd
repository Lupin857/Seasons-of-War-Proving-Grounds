extends RefCounted

# Manual board access is presentation state. Drag and phase transitions take
# ownership of their own meshes, and a new render always starts unpinned.
const Hand = preload("res://map/hand_motion.gd")
const HAND := 1
const TRAY := 2
const INSPECTOR := 4
const DWELL := 0.15
const STRIP := 22.0
var hidden := 0
var peek := 0
var waiting := 0
var elapsed := 0.0
var anchor := Vector2.INF

func reset() -> void:
	hidden = 0
	peek = 0
	waiting = 0
	anchor = Vector2.INF

func inspector_closed() -> void:
	hidden &= ~INSPECTOR
	if peek == INSPECTOR: peek = 0
	waiting = 0

func hand_hidden() -> bool:
	return (hidden & HAND) != 0 and peek != HAND

func _available(s) -> int:
	if not s.on_map or not s.is_visible_in_tree() or not s.rules or s.placing_order or s.resolving_motion or s.has_meta("returning_hand") or not s.choice.is_empty(): return 0
	if s.get_viewport().gui_is_dragging() or is_instance_valid(s.drag_mesh): return 0
	var parts := 0
	if is_instance_valid(s.modal):
		if not is_instance_valid(s.board_fan) or not s.board_fan.ready_for_input or s.board_fan.closing: return 0
		parts |= INSPECTOR
	elif not s.hand_meshes[0].is_empty() and s.hand_meshes[0][0].mesh.is_visible_in_tree():
		parts |= HAND
	if s.merchant.open and is_instance_valid(s.merchant.group) and s.rules.state.phase == "shop":
		parts |= TRAY
	return parts

func _tray_rect(s) -> Rect2:
	var m = s.merchant
	var r: Rect2 = m._rect(0,0,m.TRAY_W,442)
	if m.folded: r.position.y -= m.inward * m.FOLD_DISTANCE * m.unit
	return r

func _strip_offset(s) -> float:
	# The camera projects the raised lip differently from the tray floor.
	var m = s.merchant
	var edge := 2 if m.inward > 0 else 0
	var lip: Vector3 = (m.tray_corners[edge] + m.tray_corners[edge+1]) * 0.5
	var goal_y: float = STRIP if m.inward > 0 else s.rendered_size.y - STRIP
	var goal: Vector3 = s.table._project(Vector2(m.center.x,goal_y),lip.y)
	var center: Vector3 = s.table._project(m.center,m.tray_floor) + goal - lip
	return (s.table.cam.unproject_position(center).y - m.center.y) / (m.unit * m.inward) + (m.FOLD_DISTANCE if m.folded else 0.0)

func _animate(s, part: int, down: bool) -> void:
	s.hover_preview.suspend_until_motion()
	match part:
		HAND:
			if down: Hand.retract(s,null)
			else:
				for entry in s.hand_meshes[0]:
					Hand._slide(s,entry,Vector2.ZERO,Hand.Feel.values.hand_retract_ms * 0.001)
		TRAY:
			var m = s.merchant
			var offset: float = _strip_offset(s) if down else 0.0
			m._move(s,offset,m._seconds("tray_drag_ms" if down else "tray_return_ms"),0.0,Tween.EASE_IN_OUT)
		INSPECTOR:
			s._retract_inspector(down)

func _set_hidden(s, parts: int, down: bool) -> void:
	for part in [HAND,TRAY,INSPECTOR]:
		if not (parts & part): continue
		var was_down: bool = (hidden & part) != 0 and peek != part
		if down: hidden |= part
		else: hidden &= ~part
		if peek == part: peek = 0
		if was_down != down: _animate(s,part,down)
	waiting = 0
	anchor = s.pointer

func _over(s, part: int, open: bool) -> bool:
	var point: Vector2 = s.pointer
	if part == TRAY:
		var r := _tray_rect(s)
		if point.x < r.position.x or point.x > r.end.x: return false
		if s.merchant.inward < 0:
			return point.y >= (r.position.y if open else s.rendered_size.y - STRIP)
		return point.y <= (r.end.y if open else STRIP)
	if part == INSPECTOR:
		for pose in s.board_fan.poses:
			var rect := Rect2(pose.center - pose.size * 0.5,pose.size)
			if not open: rect.position.y = s.rendered_size.y - pose.size.y * 0.20
			else: rect.end.y = s.rendered_size.y
			if rect.grow(6).has_point(point): return true
	else:
		for entry in s.hand_meshes[0]:
			var rect: Rect2 = entry.rect
			if not open: rect.position.y = s.rendered_size.y - rect.size.y * Hand.TITLE_FRACTION
			if rect.grow(6).has_point(point): return true
	if open:
		var hit = s._front_card(point)
		return hit != null and hit.has_meta("fan_card")
	return false

func _target(s, parts: int) -> int:
	for part in [INSPECTOR,HAND,TRAY]:
		if (hidden & parts & part) and _over(s,part,false): return part
	return 0

func tick(s, delta: float) -> void:
	if not hidden: return
	var parts := _available(s)
	if not parts: return
	if peek:
		if not (parts & peek) or _over(s,peek,true) or _over(s,peek,false): return
		var old := peek
		peek = 0
		_animate(s,old,true)
	if anchor != Vector2.INF:
		if anchor.distance_squared_to(s.pointer) < 4.0: return
		anchor = Vector2.INF
	var target := _target(s,parts)
	if target != waiting:
		waiting = target
		elapsed = 0.0
	if waiting:
		elapsed += delta
		if elapsed >= DWELL:
			peek = waiting
			waiting = 0
			_animate(s,peek,false)

func press(s, button: int) -> bool:
	var parts := _available(s)
	if not parts: return false
	if button == MOUSE_BUTTON_RIGHT:
		_set_hidden(s,parts,(hidden & parts) == 0)
		return true
	if button != MOUSE_BUTTON_LEFT: return false
	var target := _target(s,parts)
	if target:
		_set_hidden(s,target,false)
		return true
	if peek and (parts & peek) and _over(s,peek,true):
		_set_hidden(s,peek,false)
		return false
	if (parts & HAND) and s._front_card(s.pointer) == null and not s.tabletop.rug_corners.is_empty():
		if s.tabletop.bowl_areas.get(0,Rect2()).has_point(s.pointer): return false
		if s.tabletop.gear_areas.get(0,Rect2()).has_point(s.pointer): return false
		var rug := PackedVector2Array()
		for corner in s.tabletop.rug_corners[0]: rug.append(s.table.cam.unproject_position(corner))
		if Geometry2D.is_point_in_polygon(s.pointer,rug):
			_set_hidden(s,HAND,not hand_hidden())
			return true
	return false

func pickup(kind: String) -> void:
	if kind in ["purchase","sale","support"]: hidden &= ~TRAY
	if kind in ["order","purchase"]: hidden &= ~HAND
	peek &= hidden
	waiting = 0
