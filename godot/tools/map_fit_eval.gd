extends SceneTree
# Fits map_eval.json: a logistic model of "this seat wins" from end-of-round
# positions written by map_sim.gd --features. Holds out every fifth row to
# report accuracy and log loss.
#
#   godot --headless --script tools/map_fit_eval.gd -- rows.jsonl [more.jsonl ...]

const Eval = preload("res://map_eval.gd")

func _init() -> void:
	var rows := []
	for path in OS.get_cmdline_user_args():
		var file := FileAccess.open(path, FileAccess.READ)
		while not file.eof_reached():
			var line := file.get_line()
			if line.is_empty(): continue
			var row = JSON.parse_string(line)
			rows.append([row.f.map(func(x): return float(x)), 1.0 if row.won else 0.0])
	var train := []
	var test := []
	# Rows come in mirrored pairs; keep each pair on the same side of the split.
	for index in rows.size(): (test if (index / 2) % 5 == 0 else train).append(rows[index])
	var n: int = Eval.NAMES.size()
	var scale := []
	for j in n:
		var total := 0.0
		for row in train: total += row[0][j] * row[0][j]
		scale.append(maxf(1e-6, sqrt(total / maxf(1.0, train.size()))))
	var w := []
	w.resize(n)
	w.fill(0.0)
	var rate := 0.5
	for epoch in 400:
		var grad := []
		grad.resize(n)
		grad.fill(0.0)
		for row in train:
			var p := _p(w, row[0], scale)
			for j in n: grad[j] += (p - row[1]) * row[0][j] / scale[j]
		for j in n: w[j] -= rate * (grad[j] / train.size() + 0.001 * w[j])
	var weights := {}
	for j in n: weights[Eval.NAMES[j]] = snappedf(w[j] / scale[j], 0.0001)
	var report := _score(w, test, scale)
	var file := FileAccess.open("res://map_eval.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"note": "Fitted by tools/map_fit_eval.gd from %d positions (holdout accuracy %.3f, log loss %.3f)." % [train.size(), report.accuracy, report.loss],
		"weights": weights}, "  ") + "\n")
	print(JSON.stringify({"train": train.size(), "test": test.size(), "accuracy": report.accuracy, "loss": report.loss, "weights": weights}))
	quit()

func _p(w: Array, f: Array, scale: Array) -> float:
	var total := 0.0
	for j in f.size(): total += w[j] * f[j] / scale[j]
	return 1.0 / (1.0 + exp(-total))

func _score(w: Array, rows: Array, scale: Array) -> Dictionary:
	var right := 0
	var loss := 0.0
	for row in rows:
		var p := clampf(_p(w, row[0], scale), 1e-6, 1.0 - 1e-6)
		if (p > 0.5) == (row[1] > 0.5): right += 1
		loss -= row[1] * log(p) + (1.0 - row[1]) * log(1.0 - p)
	return {"accuracy": float(right) / maxf(1.0, rows.size()), "loss": loss / maxf(1.0, rows.size())}
