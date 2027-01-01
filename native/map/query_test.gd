extends "res://tests/native_rules_test.gd"
## Compare each read at every public transition of the audited match.
var positions := 0
var legal_shifts := 0
var mixed_recovery := 0
const Draft = preload("res://mobilize_draft.gd")
var edits := 0
var accepted := 0
var prior_draft
var prior_generation := -1
var transfers := 0

func compare_draft() -> String:
	var s := rules.state
	var bonus := rules.battle_bonuses(0)
	var p: Dictionary = s.players[0]
	var expected := Draft.new()
	var actual = native.make_draft()
	for draft in [expected,actual]:
		draft.configure_map(s.combat,s.battle.armies[0],{"arm":p.arm+bonus.arm,"sh":p.sh+bonus.sh},p.gear)
		draft.deck.reverse()
	var initial := expected.deck.duplicate(true)
	var titles := ["arm","sh"]
	titles.append_array(expected.player.owned.keys())
	for title in titles:
		for target in initial.size():
			for source in range(-1,initial.size()):
				if source == target: continue
				if source >= 0 and title not in Draft.Gear.items(initial[source]): continue
				expected.deck = initial.duplicate(true)
				actual.deck = initial.duplicate(true)
				var original: Dictionary = actual.deck[target]
				var allowed := expected.attachment_error(title,target,source).is_empty()
				for repeat in 2:
					if actual.attachment_error(title,target,source).is_empty() != allowed: return "preview"
				if actual.deck != initial: return "preview changed deck"
				var ok := expected.attach(title,target,source)
				if actual.attach(title,target,source) != ok or ok != allowed: return "drop"
				if not is_same(original,actual.deck[target]) or actual.deck != expected.deck: return "attachment identity or data"
				edits += 1
				if ok:
					accepted += 1
					if title in ["arm","sh"] and initial.size() > 1:
						var other: int = (target+1)%initial.size()
						var legal := expected.attachment_error(title,other,target).is_empty()
						if actual.attachment_error(title,other,target).is_empty() != legal: return "transfer preview"
						if legal:
							if not actual.attach(title,other,target) or not expected.attach(title,other,target) or actual.deck != expected.deck: return "token move"
							if not actual.attach(title,target,other) or not expected.attach(title,target,other) or actual.deck != expected.deck: return "token return"
							transfers += 1
					if not expected.detach(title,target) or not actual.detach(title,target): return "detach"
					if actual.deck != expected.deck: return "detached data"
	actual.deck = initial.duplicate(true)
	if actual.attach("arm",-1) or actual.detach("sh",initial.size()) or actual.deck != initial: return "bounds"
	if prior_draft != null and prior_draft.attachment_error("arm",0).is_empty(): return "obsolete draft"
	prior_draft = actual
	prior_generation = client.formation_generation
	return ""

# The mirror must preserve native order and object identity even when
# two distinct units tie in strength and carry identical equipment.
func recovery_links() -> String:
	var first := {"id":12,"name":"Master Swordsman","gear":"Katana","extra_gear":["Buckler"]}
	var second := first.duplicate(true)
	second.id = 17
	var pair := [first,second]
	var linked := native._units_by_id([17,12],pair)
	if linked.size() != 2 or not is_same(linked[0],second) or not is_same(linked[1],first): return "recovery identity"
	for ids in [[12,12],[12,99],[12,"17"]]:
		if not native._units_by_id(ids,pair).is_empty(): return "invalid recovery id"
	if not native._units_by_id([12],[first,first]).is_empty(): return "ambiguous recovery id"
	return ""

func differences() -> String:
	var error := super()
	if not error.is_empty(): return error
	var before := client.revision
	var s := rules.state
	if s.phase == "formation" and client.formation_generation != prior_generation:
		var issue := compare_draft()
		if not issue.is_empty():
			printerr("FAIL formation edit ",issue)
			return "formation edit "+issue
	if client.query(99) != null or client.query(Client.Query.CONTROL,1 << 32) != null: return "invalid query"
	if native.first_chooser() != rules.first_chooser(): return "chooser"
	if native.automatic_starter() != rules.automatic_starter(): return "automatic starter"
	var offers := rules.shop_offers()
	if native.shop_offers() != offers: return "offers"
	var market := native.state.market
	if market.ready() != s.market.ready(): return "market ready"
	if market.can_sell() != (s.phase == "shop" and s.deployment.is_empty() and s.market.can_sell()): return "market sale"
	for tier in range(0,5):
		if market.can_draw(tier) != (s.phase == "shop" and s.market.can_draw(tier)): return "market draw"
	for i in offers.size():
		if native.shop_price(offers[i]) != rules.shop_price(offers[i]): return "price"
		for seat in 2:
			if native.can_start_purchase(seat,i) != rules.can_start_purchase(seat,i): return "purchase"
	var player: Dictionary = s.players[s.active]
	for i in player.support.size():
		var title: String = player.support[i]
		if native.can_sell_support(i,title) != rules.can_sell_support(i,title): return "sell support"
	for unit in player.units + player.recover:
		if native.sale_cost(unit.id) != rules.sale_cost(unit.id): return "unit sale"
		for place in 5:
			var shift := rules.can_produce_shift(unit.id,place)
			if native.can_produce_shift(unit.id,place) != shift: return "shift"
			legal_shifts += int(shift)
	for place in 5:
		if native.control(place) != rules.control(place): return "control"
	for invalid in [-1,2]:
		if client.query(Client.Query.RECOVERING,invalid) != [] or not native.recovering(invalid).is_empty(): return "recovery seat"
	for seat in 2:
		var home := native.recovering(seat)
		if home != rules.recovering(seat): return "recovery order or gear"
		var owner: Dictionary = native.state.players[seat]
		var candidates: Array = owner.units + owner.recover
		for unit in home:
			var index := candidates.find(unit)
			if index < 0 or not is_same(unit,candidates[index]): return "recovery link"
		if not owner.recover.is_empty() and home.size() > owner.recover.size(): mixed_recovery += 1
		if native.exposed(seat) != rules.exposed(seat): return "exposed"
		if native.can_reorder_supports(seat) != rules.can_reorder_supports(seat): return "reorder"
		if not s.battle.is_empty() and native.battle_bonuses(seat) != rules.battle_bonuses(seat): return "bonuses"
		for place in 5:
			for action in Rules.ACTIONS:
				if native.can_place_order(seat,action,place) != rules.can_place_order(seat,action,place): return "order"
			var origins := native.origins(seat,place)
			if origins != rules.origins(seat,place): return "origins"
			var roster: Array = native.state.players[seat].units
			var ids := []
			for unit in origins:
				if not is_same(unit,roster[roster.find(unit)]): return "unit link"
				ids.append(unit.id)
				if native.can_stage_move(seat,place,ids) != rules.can_stage_move(seat,place,ids): return "stage"
			if not ids.is_empty() and native.can_stage_move(seat,place,[ids[0],ids[0]]): return "duplicate move"
	if client.revision != before or not client.refresh(): return "read revision"
	positions += 1
	return super()

func replay() -> String:
	var error := recovery_links()
	if not error.is_empty(): return error
	error = super()
	if not error.is_empty(): return error
	if positions < steps + 1: return "missing query checks"
	if not mixed_recovery: return "missing mixed recovery roster"
	if not accepted or accepted >= edits: return "missing accepted or declined edits"
	print("Compared ",edits," formation edits, accepted ",accepted,", token transfers ",transfers)
	print("Compared 16 native queries across ",positions," checks, legal shifts ",legal_shifts,", mixed recovery ",mixed_recovery)
	return ""
