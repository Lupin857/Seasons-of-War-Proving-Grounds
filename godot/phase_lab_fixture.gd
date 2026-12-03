extends RefCounted

const Rules = preload("res://shop_rules.gd")
const Draft = preload("res://mobilize_draft.gd")
const GEAR := ["Lance","Battle Axe","Heirloom Blade","War Horn"]
const SUPPORTS := ["Smithy","Dowser's Bathhouse","Training Yard","Drifter Camp","Pack Beasts"]

static func build(seed: int, roster_size: int, equipment: bool) -> Dictionary:
	var rules := Rules.new()
	rules.setup(false,false,seed)
	rules.g.turn = 0
	rules.g.first = 0
	var random := RandomNumberGenerator.new()
	random.seed = seed
	var units: Array = rules.cards.keys().filter(func(name):
		return rules.cards[name].group=="units" and not rules.cards[name].get("token",false))
	units.sort()
	var drafts: Array[Draft] = []
	for player in rules.g.players:
		var pool := units.duplicate()
		var lineup := []
		for i in mini(roster_size,pool.size()):
			var name: String = pool.pop_at(random.randi_range(0,pool.size()-1))
			player.owned[name] = 1
			player.history.append(name)
			if i<mini(5,roster_size-1): lineup.append(name)
		if equipment:
			for name in SUPPORTS:
				var count := random.randi_range(1,2)
				player.owned[name] = count
				player.caravan[name] = count
			for name in GEAR:
				player.owned[name] = 1
				player.history.append(name)
		else:
			player.owned["Moisture Harvester"] = 1
			player.caravan["Moisture Harvester"] = 1
		var draft := Draft.new()
		draft.configure(rules.cards,player,"",{"deck":[]})
		for name in lineup: draft.add(name,draft.deck.size())
		if equipment and not draft.deck.is_empty():
			for index in mini(3,draft.deck.size()):
				var gear: String = GEAR[(random.randi_range(0,GEAR.size()-1)+index)%GEAR.size()]
				draft.attach(gear,index)
				draft.attach(["arm","sh","tr"][index],index)
		draft.error = ""
		drafts.append(draft)
	return {"rules":rules,"drafts":drafts}
