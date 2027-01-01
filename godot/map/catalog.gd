extends RefCounted

const LegacyShop = preload("res://shop_rules.gd")
const Config = preload("res://map/config.gd")
const State = preload("res://map/game_state.gd")

static func load_cards(state: State, deal_fields: bool) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map_catalog.json"))
	state.order_art = data.orders
	var old_shop := LegacyShop.new()
	old_shop._load_catalog()
	state.combat = old_shop.cards.duplicate(true)
	for card in data.cards:
		state.cards[card.name] = card
		if card.kind in ["unit", "gear"]:
			var spec: Dictionary = state.combat.get(card.name, {}).duplicate()
			spec.merge({"group": "units" if card.kind == "unit" else "buildings", "name": card.name}, true)
			if card.kind == "unit": spec.p = [int(card.power)]
			else:
				spec.gear = true
				spec.lv = [int(card.power)]
			state.combat[card.name] = spec
	for name in ["arm", "sh"]:
		state.combat[name] = state.combat.get(name, {}).merged({"name": name, "group": "tokens",
			"map_art": state.cards["Might" if name == "arm" else "Shield"].art})
	for name in state.cards:
		if state.combat.has(name):
			state.combat[name].map_art = state.cards[name].art
			state.combat[name].text = state.cards[name].text

	for spec in state.combat.values():
		if spec.has("map_art"): spec.v = [1]
	for name in ["Ambusher", "Warden"]: state.combat[name].v = [2]
	for name in ["Scrap Cannon", "Sand Sailor"]: state.combat[name].v = [3]
	state.market.setup(state.cards, state.rng)
	# Draw after shuffling the market so existing seeds retain their unit offers.
	# The layout lab and prepared rules tests need stable battlefield identities.
	var fields := {}
	for field in data.fields: fields[field.name] = field
	if deal_fields:
		var deck := fields.values()
		for slot in Config.FIXTURE_FIELDS.size():
			state.board.fields.append(deck.pop_at(state.rng.randi_range(0, deck.size() - 1)))
	else:
		for title in Config.FIXTURE_FIELDS: state.board.fields.append(fields[title])

static func inspection_glossary(state: State) -> Dictionary:
	var glossary: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://inspect_keywords.json"))
	glossary.entries["c:Field"].text = state.cards["Moisture Harvester"].text
	glossary.entries["c:Recruit"].text = "A 1-Power token. Defeated Drifters are removed permanently."
	glossary.entries["Income"].text = "Start with 2 Water. Unspent Water carries over without automatic round income. Produce, sales and card effects can grant Water."
	glossary.entries["City"].name = "Holdings"
	glossary.entries["City"].text = "Supports and spare Gear are kept at your base. You can hold up to five supports."
	glossary.entries["Token"].text = "A card or marker granted by an effect. Drifter tokens occupy a normal unit slot."
	glossary.entries["Mobilize"].text = "Move units along one marked route. Both bases connect to the outer battlefields. Entering an enemy battlefield starts a fight."
	glossary.entries["Shop"].text = "Draw two units twice from any cost decks. Buy up to two units and one Support, Gear or Harvester. A Shop at a lost forward position falls back to base with one buy."
	glossary.entries["Produce"] = {"name": "Produce", "text": "Resolve your Produce effects, including cards at base and any battlefield you control that grants water."}
	glossary.entries["On My Death"] = {"name": "On My Defeat", "text": "Triggers when this unit is defeated in battle."}
	for title in state.cards:
		var terms := []
		var wording: String = state.cards[title].text
		for key in glossary.entries:
			if key.begins_with("c:") or key in ["Level", "Training", "City"]: continue
			if wording.contains(key) and key not in terms: terms.append(key)
		glossary.cards[title] = terms
	return glossary

static func strongest(state: State, units: Array, limit := Config.CAP) -> Array:
	var ranked := units.duplicate()
	ranked.sort_custom(func(a, b): return strength(state, a) > strength(state, b))
	return ranked.slice(0, limit)

static func strength(state: State, unit: Dictionary) -> int:
	return int(state.cards[unit.name].power) + preload("res://map/equipment.gd").bonus(unit, state.combat)
