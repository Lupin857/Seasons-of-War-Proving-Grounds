extends RefCounted

const Hand = preload("res://map/hand_motion.gd")
const Layout = preload("res://map_lab/layout.gd")

# Preview only moves meshes. Revalidate and change the ordered list on release.
var preview_slot := -1

func _area(s, index: int, count: int) -> Rect2:
	return s.tabletop.card_rect(Layout.support(0,index,count))

func _slot(s, count: int) -> int:
	for index in range(count-1):
		var left := _area(s,index,count).get_center().x
		var right := _area(s,index+1,count).get_center().x
		if s.pointer.x < (left + right) * 0.5: return index
	return count - 1

func can_move(s, data: Dictionary) -> bool:
	var row: Array = s.tabletop.support_rows[0]
	var index: int = data.get("index",-1)
	return s.rules.can_reorder_supports(0) and index >= 0 and index < row.size() and row[index].mesh == s.drag_mesh

func aim(s, data: Dictionary, target: int) -> void:
	var row: Array = s.tabletop.support_rows[0]
	var purchase: bool = data.kind == "purchase"
	if target != 3:
		restore(s)
		return
	if purchase:
		var name: String = s.rules.shop_offers()[data.index]
		if s.rules.state.cards[name].kind != "support" or row.size() >= s.Rules.CAP: return
	var count := row.size() + int(purchase)
	var slot := _slot(s,count)
	s.table.map_drag_target = _area(s,slot,count).get_center()
	if preview_slot == slot: return
	preview_slot = slot
	var next := 0
	for entry in row:
		if entry.mesh == s.drag_mesh: continue
		if next == slot: next += 1
		var offset: Vector2 = _area(s,next,count).get_center() - entry.rect.get_center()
		Hand._slide(s,entry,offset)
		next += 1

func restore(s) -> void:
	if preview_slot < 0: return
	preview_slot = -1
	for entry in s.tabletop.support_rows[0]:
		if is_instance_valid(entry.mesh) and entry.mesh != s.drag_mesh:
			Hand._slide(s,entry,Vector2.ZERO)

func _poses(s) -> Array:
	var result := []
	for entry in s.tabletop.support_rows[0]:
		result.append(entry.mesh.global_transform)
	return result

func commit(s, index: int) -> void:
	var slot := _slot(s,s.tabletop.support_rows[0].size())
	if not s.rules.reorder_support(0,index,slot): return
	var poses := _poses(s)
	var moved: Transform3D = poses.pop_at(index)
	poses.insert(slot,moved)
	preview_slot = -1
	s._end_drag(false)
	s.render()
	Hand.reflow(s.content.create_tween().set_parallel(),s.tabletop.support_rows[0],poses)

func prepare_purchase(s, pickup: Dictionary, replaced: int) -> void:
	var poses := _poses(s)
	if replaced >= 0 and replaced < poses.size(): poses.remove_at(replaced)
	var last: int = s.rules.state.players[0].support.size()-1
	# The purchase and its triggers resolve first, just like a manual reorder.
	var slot := last
	if last >= 0 and preview_slot >= 0 and s.rules.reorder_support(0,last,preview_slot):
		slot = preview_slot
	preview_slot = -1
	pickup.support_slot = slot
	pickup.support_poses = poses

func land(s, pickup: Dictionary) -> void:
	var row: Array = s.tabletop.support_rows[0].duplicate()
	if pickup.support_slot < 0 or pickup.support_slot >= row.size(): return
	s.tabletop.latest_support[0] = row.pop_at(pickup.support_slot)
	if not row.is_empty() and row.size() == pickup.support_poses.size():
		Hand.reflow(s.content.create_tween().set_parallel(),row,pickup.support_poses)
