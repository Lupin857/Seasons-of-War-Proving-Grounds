extends RefCounted

# Remember paths, leaving the dropped files untouched.
const SETTINGS := "user://map_lab_surfaces.cfg"
var paper: Texture2D = preload("res://art/map/table/parchment-warm.png")
var wood: Texture2D = preload("res://art/map/table/walnut.png")
var cloth: Texture2D = preload("res://art/map/table/blue-mat.png")
var rival_cloth: Texture2D = preload("res://art/map/table/red-mat.png")
var paths := ConfigFile.new()

func restore() -> void:
	if paths.load(SETTINGS) != OK: return
	for key in ["paper", "wood", "cloth", "rival_cloth"]:
		var path: String = paths.get_value("table", key, "")
		if path and FileAccess.file_exists(path): _read(path)

func accept(files: PackedStringArray) -> PackedStringArray:
	var loaded := PackedStringArray()
	for path in files:
		var key := _read(path)
		if key.is_empty(): continue
		paths.set_value("table", key, path)
		loaded.append(key)
	if not loaded.is_empty(): paths.save(SETTINGS)
	return loaded

func _read(path: String) -> String:
	if path.get_extension().to_lower() not in ["webp", "png", "jpg", "jpeg"]: return ""
	var source := Image.load_from_file(path)
	if not source or source.is_empty(): return ""
	var ratio := float(source.get_width()) / source.get_height()
	var key := ""
	if ratio >= 3.0:
		var center := source.get_pixel(source.get_width() / 2, source.get_height() / 2)
		key = "rival_cloth" if center.r > center.b else "cloth"
	elif ratio >= 1.45 and ratio <= 1.95: key = "paper"
	elif absf(ratio - 1.0) < 0.1: key = "wood"
	else: return ""
	source.generate_mipmaps()
	set(key, ImageTexture.create_from_image(source))
	return key
