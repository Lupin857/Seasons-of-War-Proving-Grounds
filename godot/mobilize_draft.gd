extends RefCounted

const TOKENS: = {"arm": "Might", "sh": "Shield", "tr": "Training"}
const SUPPORTS: = {"rec": "Drifter Camp", "arm": "Smithy", "sh": "Dowser's Bathhouse", "tr": "Training Yard"}
const WEAPONS: = ["Zweihander", "Battle Axe", "Heirloom Blade", "Lance"]
var cards: Dictionary
var player: Dictionary
var role: String
var hand: Dictionary
var deck: Array
var bench_order: Array
var ready: Array
var error: = ""
var map_battle: = false
var map_tokens: = {}

func configure_map(catalog: Dictionary, units: Array, tokens: Dictionary, gear: Array) -> void :
	map_battle = true
	cards = catalog
	role = ""
	hand = {}
	ready = []
	bench_order = []
	deck = []
	map_tokens = tokens
	player = {"owned": {}, "miracles": []}
	for item in gear: player.owned[item] = int(player.owned.get(item, 0)) + 1
	for unit in units:
		var entry: = {"name": unit.name, "map_id": unit.id, "copies": 1, "arm": 0, "sh": 0, "tr": 0}
		if not unit.gear.is_empty():
			entry.gear = unit.gear
			player.owned[unit.gear] = int(player.owned.get(unit.gear, 0)) + 1
		if not unit.get("extra", []).is_empty():
			entry.extra = unit.extra.duplicate()
			for item in unit.extra: player.owned[item] = int(player.owned.get(item, 0)) + 1
		deck.append(entry)

# Map: Master Swordsman can equip up to three gear (its slot plus two extras).
func extra_slots(u: Dictionary) -> int:
	return 2 if map_battle and u.name == "Master Swordsman" else 0

func configure(catalog: Dictionary, owner: Dictionary, assignment: String, saved: Dictionary) -> void:
	cards = catalog
	player = owner
	role = assignment
	hand = player.owned if role.is_empty() else player.roster[role]
	bench_order=saved.get("bench_order",[]).duplicate()
	ready = saved.get("ready",[]).duplicate()
	deck = saved.get("deck",[]).duplicate(true)
	if saved.has("deck"): return
	var previous: Array = player.get("formations",{}).get(role,[])
	var prior_hand: Array = player.get("mobilized_units",{}).get(role,[])
	for u in previous:
		if cards[u.name].group!="units" or (u.name!="Drifter" and not hand.has(u.name)): continue
		if not add(u.name,deck.size()): continue
		var index := deck.size()-1
		if u.has("gear"): attach(u.gear,index)
		for kind in TOKENS:
			for i in int(u.get(kind,0)):
				if not attach(kind,index): break
	var ordered := purchase_order()
	for n in ordered:
		if n=="Drifter":
			if count_name(n)<mini(int(player.owned.get(n,0)),limit("rec")): add(n,deck.size())
		elif count_name(n)==0 and (not prior_hand.has(n) or role!=""): add(n,deck.size())
	error = ""

func purchase_order() -> Array:
	# Only the retained copies contribute after a sale and repurchase.
	var remaining: Dictionary = hand.duplicate()
	remaining["Drifter"]=int(player.owned.get("Drifter",0))
	var owned_units := []
	var history: Array = player.get("history",[])
	for i in range(history.size()-1,-1,-1):
		var n: String=history[i]
		if int(remaining.get(n,0))<=0 or cards[n].group!="units": continue
		remaining[n]-=1
		owned_units.push_front(n)
	for n in remaining:
		if cards[n].group=="units":
			for i in int(remaining[n]): owned_units.append(n)
	return owned_units

func saved_state() -> Dictionary:
	return {"deck":deck.duplicate(true),"ready":ready.duplicate(),"bench_order":bench_order.duplicate()}

func support(n: String) -> int:
	var copies := int(player.owned.get(n,0))
	if copies == 0: return 0
	var levels: Array = cards[n].lv
	return int(levels[mini(copies,levels.size())-1])

func base_limit(k: String) -> int:
	if map_battle: return int(map_tokens.get(k, 0))
	if k == "units": return 5 + (support("Pack Beasts") if role.is_empty() else 0)
	var base: = support(SUPPORTS[k])
	if k == "rec": base += int(player.owned.get("Drifter", 0))
	return maxi(0, base - int(player.get("raid_spent", {}).get(k, 0)))

func limit(k: String) -> int:
	var amount := base_limit(k)
	for i in ready: amount += int(cards[player.miracles[i]].get(k,0))
	return amount

func count_name(n: String) -> int:
	return deck.filter(func(u): return u.name==n).size()

func used(k: String) -> int:
	if k == "rec":
		# Map: only Drifters from hand count (Drifter units already on the map carry a map_id).
		if map_battle: return deck.filter(func(u): return u.name == "Drifter" and not u.has("map_id")).size()
		return count_name("Drifter")
	if k == "units": return deck.filter(func(u): return cards[u.name].group=="units" and u.name not in ["Drifter","Mercenary"]).size()
	var n := 0
	for u in deck: n += int(u.get(k,0))
	return n

func copies(n: String) -> int:
	if map_battle: return 1
	return 1 if n == "Drifter" else maxi(1, int(hand.get(n, 1)))

func level(u: Dictionary) -> int:
	var training: = int(u.get("tr", 0))
	if not map_battle and u.name == "Drifter": training = maxi(training, support("Ration Line"))
	return mini(copies(u.name) + training, cards[u.name].p.size())

func power(u: Dictionary) -> int:
	var bonus := 0
	for gear in [u.get("gear","")] + u.get("extra", []):
		if gear in WEAPONS: bonus += int(cards[gear].lv[0])
	return int(cards[u.name].p[level(u)-1])+int(u.get("arm",0))+bonus

func available(n: String) -> int:
	if n in TOKENS: return limit(n) - used(n)
	if n == "Drifter": return limit("rec") - used("rec")
	if cards[n].has("bat"): return player.miracles.count(n) - count_name(n)
	if cards[n].get("gear", false):
		var placed: = deck.filter( func(u): return u.get("gear", "") == n).size()
		for u in deck: placed += u.get("extra", []).count(n)
		return int(player.owned.get(n, 0)) - placed - int(player.get("raid_spent", {}).get("gear", {}).get(n, 0))
	return int(hand.has(n) and count_name(n) == 0)

func bench() -> Array:
	var names := TOKENS.keys()
	var gear: Array = player.owned.keys().filter(func(n): return cards[n].get("gear",false))
	gear.sort()
	names.append_array(gear)
	for n in player.miracles:
		if cards[n].has("bat") and not names.has(n): names.append(n)
	names.append("Drifter")
	for n in hand:
		if n!="Drifter" and cards[n].group=="units": names.append(n)
	var sorted := []
	for n in bench_order+names:
		if n in names and n not in sorted and available(n)>0: sorted.append(n)
	return sorted

func fail(note: String) -> bool:
	error = note
	return false

func add_error(n: String) -> String:
	if map_battle and n != "Drifter": return "Only committed units fight here."
	if map_battle and available(n) <= 0: return "No Drifters left in your hand."
	if available(n) <= 0: return "No more %s on the bench." % n
	if cards[n].group == "units" and n not in ["Mercenary", "Drifter"] and used("units") >= limit("units"):
		return "Your deck holds %d unique units. Bench one first." % limit("units")
	return ""

func add(n: String, at: int) -> bool:
	var reason: = add_error(n)
	if not reason.is_empty(): return fail(reason)
	deck.insert(clampi(at, 0, deck.size()), {"name": n, "copies": copies(n), "arm": 0, "sh": 0, "tr": 0})
	error = ""
	return true

func attachment_error(n: String, to: int, source: int = -1) -> String:
	var target: Dictionary = deck[to]
	if cards[target.name].group != "units": return "Attach tokens and gear to a unit."
	if source < 0 and available(n) <= 0: return "None left on the bench."
	if n in TOKENS:
		if n == "tr" and level(target) >= cards[target.name].p.size(): return "%s is at max level." % target.name
		if n != "tr" and (target.get("gear", "") == "Zweihander" or target.get("extra", []).has("Zweihander")): return "A Zweihander cannot carry Might or Shields."
	else:
		if target.has("gear") and source < 0 and target.get("extra", []).size() < extra_slots(target):
			if n == "Zweihander" and (target.arm or target.sh): return "Remove Might and Shields before equipping a Zweihander."
			return ""
		if target.has("gear"):
			if not map_battle or source < 0: return "Remove this unit's gear first."
			var donor: Dictionary = deck[source]
			if target.gear == "Zweihander" and (donor.arm or donor.sh): return "Remove Might and Shields before equipping a Zweihander."
		if n == "Zweihander" and (target.arm or target.sh): return "Remove Might and Shields before equipping a Zweihander."
	return ""

func attach(n: String, to: int, source: int = -1) -> bool:
	if to < 0 or to >= deck.size() or to == source: return false
	var reason: = attachment_error(n, to, source)
	if not reason.is_empty(): return fail(reason)
	var target: Dictionary = deck[to]
	if n not in TOKENS and target.has("gear") and source < 0 and target.get("extra", []).size() < extra_slots(target):
		if not target.has("extra"): target.extra = []
		target.extra.append(n)
		error = ""
		return true
	if n not in TOKENS and target.has("gear"):
		deck[source].gear = target.gear
		target.gear = n
		error = ""
		return true
	if source >= 0 and not detach(n, source): return false
	if n in TOKENS: target[n] += 1
	else: target.gear = n
	error = ""
	return true

func detach(n: String, at: int) -> bool:
	var u: Dictionary = deck[at]
	if n in TOKENS and u.get(n,0)>0: u[n]-=1
	elif u.get("extra", []).has(n):
		u.extra.erase(n)
		if u.extra.is_empty(): u.erase("extra")
	elif u.get("gear","")==n:
		u.erase("gear")
		# A Master Swordsman's next extra gear moves into its main slot.
		if not u.get("extra", []).is_empty():
			u.gear = u.extra.pop_front()
			if u.extra.is_empty(): u.erase("extra")
	else: return false
	error = ""
	return true

func toggle_miracle(at: int) -> bool:
	var card: Dictionary = cards[player.miracles[at]]
	for k in ["arm","tr","rec"]:
		if not card.has(k): continue
		if ready.has(at):
			if used(k)>limit(k)-int(card[k]): return fail("Return its tokens or Drifters to the bench first.")
			ready.erase(at)
		else: ready.append(at)
		error=""
		return true
	return false

func spent_miracles() -> Array:
	var spent := []
	for k in ["arm","tr","rec"]:
		var need := used(k)-base_limit(k)
		if need<=0: continue
		# Keep the fewest cards for each total, then use the smallest covering total.
		var amounts := {0:[]}
		for at in ready:
			var grant := int(cards[player.miracles[at]].get(k,0))
			if grant==0: continue
			var before := amounts.duplicate(true)
			for total in before:
				var next: int = total+grant
				var picks: Array = before[total]+[at]
				if not amounts.has(next) or amounts[next].size()>picks.size(): amounts[next]=picks
		var totals := amounts.keys()
		totals.sort()
		for total in totals:
			if total>=need:
				spent.append_array(amounts[total])
				break
	for u in deck:
		if cards[u.name].has("bat"):
			for at in player.miracles.size():
				if player.miracles[at]==u.name and not spent.has(at):
					spent.append(at)
					break
	spent.sort()
	spent.reverse()
	return spent

func lock_error() -> String:
	if role!="":
		for n in hand:
			if n!="Drifter" and cards[n].group=="units" and count_name(n)==0:
				return "Include every assigned %s unit." % role
	return ""
