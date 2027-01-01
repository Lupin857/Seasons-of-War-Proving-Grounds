extends RefCounted

# One market per match. Only the active shopper sees the temporary hand.
const HARVESTER := "Moisture Harvester"
const ROW_SIZE := 4
const DRAW_SIZE := 2
const DRAW_COUNT := 2
var unit_decks := [[], [], []]
var stock := []
var gear_names := []
var row := []
var hand := []
var draws := 0
var unit_buys := 0
var market_buys := 0
var fallback := false
var workshop := false
var fence_count := 0
var fence_offers := []
var offer_source := ""
var pending_offers := []

func bonus_offer(source: String) -> void:
	pending_offers.append(source)
	_reveal_fence()

func setup(cards: Dictionary, rng: RandomNumberGenerator) -> void:
	for card in cards.values():
		if card.copies <= 0 or card.name == HARVESTER: continue
		if card.kind == "gear": gear_names.append(card.name)
		var deck: Array
		match card.kind:
			"unit":
				assert(int(card.cost) in [1, 2, 3], "Invalid recruitment cost on " + card.name)
				deck = unit_decks[int(card.cost) - 1]
			"support", "gear": deck = stock
			_: continue
		for copy in int(card.copies): deck.append(card.name)
	for deck in unit_decks + [stock]:
		for i in range(deck.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var saved = deck[i]
			deck[i] = deck[j]
			deck[j] = saved
	refill()

func public_cards() -> Array:
	return row + [HARVESTER]

func refill() -> void:
	while row.size() < ROW_SIZE and not stock.is_empty():
		row.append(stock.pop_front())

func rotate() -> void:
	stock.append_array(row)
	row.clear()
	refill()

func open(lost: bool, fences: int) -> void:
	draws = 0
	fallback = lost
	workshop = false
	unit_buys = 1 if lost else 2
	market_buys = 1
	fence_count = fences
	if ready(): _reveal_fence()

func open_workshop(count: int) -> void:
	workshop = true
	fallback = false
	draws = DRAW_COUNT
	unit_buys = 0
	market_buys = count

func can_sell() -> bool:
	return not workshop and fence_offers.is_empty()

func ready() -> bool:
	if draws >= DRAW_COUNT: return true
	for deck in unit_decks:
		if not deck.is_empty(): return false
	return true

func can_draw(cost: int) -> bool:
	if ready() or cost < 1 or cost > unit_decks.size(): return false
	var remaining: int = unit_decks[cost - 1].size()
	# Prefer complete pairs. Near exhaustion take the last available singles.
	return remaining >= DRAW_SIZE or (remaining > 0 and unit_decks.all(func(deck): return deck.size() < DRAW_SIZE))

func draw_pair(cost: int) -> bool:
	if not can_draw(cost): return false
	var deck: Array = unit_decks[cost - 1]
	for i in mini(DRAW_SIZE, deck.size()): hand.append(deck.pop_front())
	draws += 1
	if ready(): _reveal_fence()
	return true

func offers() -> Array:
	if not fence_offers.is_empty(): return fence_offers.duplicate()
	return hand + public_cards()

# Index a validated purchase without materializing the full offer array
# for every candidate. Harvester always occupies the slot after the live row.
func offer_at(index: int) -> String:
	if not fence_offers.is_empty(): return fence_offers[index]
	if index < hand.size(): return hand[index]
	var slot := index - hand.size()
	return HARVESTER if slot == row.size() else row[slot]

func allows(index: int) -> bool:
	if not ready() or index < 0: return false
	if not fence_offers.is_empty(): return index < fence_offers.size()
	if index < hand.size(): return unit_buys > 0
	return market_buys > 0 and index - hand.size() <= row.size()

func take(index: int, cards: Dictionary) -> void:
	if not fence_offers.is_empty():
		fence_offers.remove_at(index)
		finish_fence(cards)
		return
	if index < hand.size():
		hand.remove_at(index)
		unit_buys -= 1
	else:
		var slot := index - hand.size()
		if slot < row.size(): row.remove_at(slot)
		market_buys -= 1
	if fallback:
		unit_buys = 0
		market_buys = 0

# Snapshot the number of Fences at opening. No purchases interrupt the two draws.
func _reveal_fence() -> void:
	while fence_offers.is_empty() and (not pending_offers.is_empty() or fence_count > 0):
		offer_source = pending_offers.pop_front() if not pending_offers.is_empty() else "The Fence"
		if offer_source == "Scrap Dealer":
			var skipped := []
			while not stock.is_empty():
				var title: String = stock.pop_front()
				if title in gear_names:
					fence_offers.append(title)
					break
				skipped.append(title)
			stock.append_array(skipped)
			continue
		var decks := unit_decks.duplicate()
		if offer_source == "The Fence":
			fence_count -= 1
			decks.append(stock)
		for deck in decks:
			if not deck.is_empty(): fence_offers.append(deck.pop_front())


func _bottom(names: Array, cards: Dictionary) -> void:
	for name in names:
		var card: Dictionary = cards[name]
		if card.kind == "unit": unit_decks[int(card.cost) - 1].append(name)
		else: stock.append(name)
	names.clear()

func finish_fence(cards: Dictionary) -> void:
	offer_source = ""
	_bottom(fence_offers, cards)
	_reveal_fence()

func close(cards: Dictionary) -> void:
	offer_source = ""
	pending_offers.clear()
	fence_count = 0
	_bottom(fence_offers, cards)
	_bottom(hand, cards)
	draws = 0
	unit_buys = 0
	market_buys = 0
	workshop = false
	fallback = false
	refill()
