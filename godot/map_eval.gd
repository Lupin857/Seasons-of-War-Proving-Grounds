extends RefCounted
# Estimated chance that a seat wins the match from a position, used where the
# rival's search stops looking ahead. The weights in map_eval.json are fitted
# from simulated games (tools/map_fit_eval.gd), not set by hand.

const NAMES := ["need", "race", "strength", "future", "tier", "tokens", "first"]
static var _weights := []

static func weights() -> Array:
	if _weights.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://map_eval.json"))
		for name in NAMES: _weights.append(float(parsed.weights.get(name, 0.0)))
	return _weights

# Differences between the seat and the other side: positive favors the seat.
static func features(rules, seat: int) -> Array:
	var left := minf(_rounds_left(rules, seat), _rounds_left(rules, 1 - seat))
	var mine := _side(rules, seat, left)
	var theirs := _side(rules, 1 - seat, left)
	var result := []
	for index in mine.size(): result.append(mine[index] - theirs[index])
	var first_next: int = rules.first if rules.phase != "score" else 1 - rules.first
	result.append(1.0 if first_next == seat else -1.0)
	return result

# Rounds until a seat reaches the target at its current scoring rate (1 to 8).
static func _rounds_left(rules, seat: int) -> float:
	var rate := 0.0
	for location in rules.fields.size():
		if rules.control(location) == seat: rate += float(rules.fields[location].vp)
	return clampf(maxf(0.0, float(rules.target - rules.scores[seat]) - _pending(rules, rate)) / maxf(rate, 0.5), 1.0, 8.0)

# Mid-round, the fields a side holds now score at round end, as the rules do.
# At the score phase this round's points are already counted.
static func _pending(rules, rate: float) -> float:
	return 0.0 if rules.phase == "score" else rate

# left: rounds the match is expected to last; water a side can expect by then
# is what it holds plus its round income and two Produce orders per round.
static func _side(rules, seat: int, left: float) -> Array:
	var player: Dictionary = rules.players[seat]
	var rate := 0.0
	for location in rules.fields.size():
		if rules.control(location) == seat: rate += float(rules.fields[location].vp)
	var need := maxf(0.0, float(rules.target - rules.scores[seat]) - _pending(rules, rate))
	var strength := 0.0
	var units: Array = player.units + player.recover
	for unit in units: strength += rules.strength(unit)
	var produce: float = 1.0 + player.support.count("Moisture Harvester") + 2.0 * player.support.count("Wind Farm")
	if rules.control(0) == seat: produce += 1.0
	var income := 3.0
	for unit in player.units:
		if unit.name == "Sellsword": income -= 1.0
	var future: float = float(player.water) + (maxf(0.0, income) + 2.0 * produce) * left
	# Need and race enter with flipped sign: less still to score is better.
	return [-need, -minf(10.0, need / maxf(rate, 0.5)), strength, future,
		float(player.unlocked_tier), float(player.arm + player.sh)]

static func value(rules, seat: int) -> float:
	if rules.winner >= 0: return 1.0 if rules.winner == seat else 0.0
	var f := features(rules, seat)
	var w := weights()
	var total := 0.0
	for index in f.size(): total += w[index] * f[index]
	return 1.0 / (1.0 + exp(-total))
