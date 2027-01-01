extends RefCounted
## Each move is a distinct legal group, with an explicit retention choice on overflow.
const Rules = preload("res://map_rules.gd")
const MAX_GROUPS := 40
const EXTRA_KEEPS := 16

static func _add(groups: Array, ids: Array) -> void:
	if ids.is_empty() or groups.size() >= MAX_GROUPS: return
	var key := ids.duplicate()
	key.sort()
	if key not in groups: groups.append(key)

static func choices(r: Rules) -> Array:
	var s := r.state
	var field: int = s.order.at
	var pool := r.origins(s.active,field)
	var ranked := r.strongest(pool,pool.size())
	var limit := mini(s.order.get("pack_limit",Rules.CAP),ranked.size())
	var groups := []
	var ids := ranked.map(func(u): return u.id)
	for id in ids: _add(groups,[id])
	if ids.size() <= Rules.CAP:
		# All 31 nonempty subsets of a five-unit roster, including weak combos.
		for mask in range(1,1 << ids.size()):
			var subset := []
			for i in ids.size():
				if mask & (1 << i): subset.append(ids[i])
			if subset.size() <= limit: _add(groups,subset)
	else:
		# Keep full-strength and garrison alternatives. Spread extra candidates
		# across sizes and origins, including units outside the top five.
		var reserve := []
		var left := {}
		for unit in ranked: left[unit.at] = left.get(unit.at,0)+1
		for unit in ranked:
			if unit.at not in Rules.BASES and left[unit.at] == 1: continue
			left[unit.at] -= 1
			reserve.append(unit.id)
		for size in range(2,limit+1):
			_add(groups,ids.slice(0,size))
			_add(groups,reserve.slice(0,size))
		for offset in ids.size():
			if groups.size() >= MAX_GROUPS: break
			for size in range(2,limit+1):
				_add(groups,(ids+ids).slice(offset,offset+size))
				if size == 2: _add(groups,[ids[offset],ids[(offset+ids.size()/2)%ids.size()]])
	var resident := r.at(s.active,field)
	var actions := []
	var overflow := []
	for group in groups:
		if resident.size()+group.size() <= Rules.CAP:
			actions.append(["move",group])
			continue
		var combined := resident + pool.filter(func(u): return u.id in group)
		var order := r.strongest(combined,combined.size()).map(func(u): return u.id)
		var keep := order.slice(0,Rules.CAP)
		actions.append(["move",group,keep])
		overflow.append([group,order])
	# Spread the extra budget across columns of the move/keep choice.
	var extras := 0
	for sweep in Rules.CAP:
		if extras >= EXTRA_KEEPS: break
		var width := mini(overflow.size(),EXTRA_KEEPS)
		for j in width:
			if extras >= EXTRA_KEEPS: break
			var idx := roundi(float(j)*(overflow.size()-1)/maxi(1,width-1))
			var order: Array = overflow[idx][1]
			var variant := order.slice(0,Rules.CAP)
			variant[Rules.CAP-1-sweep] = order[Rules.CAP+(idx+sweep)%(order.size()-Rules.CAP)]
			actions.append(["move",overflow[idx][0],variant])
			extras += 1
	actions.append(["pass"])
	return actions
