extends SceneTree

# All printed cards on the 3D board use the same mip-filtered shader.
# Check import settings in headless CI and the actual texture on a GPU.
func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map_catalog.json"))
	var prints := ["res://art/oasis-back.webp"]
	for file in DirAccess.get_files_at("res://art/map/prints"):
		if file.ends_with(".png"): prints.append("res://art/map/prints/" + file)
	prints.append_array(data.orders.values())
	for card in data.cards + data.fields: prints.append(card.art)
	var failures := 0
	for path in prints:
		var settings := ConfigFile.new()
		if settings.load(path + ".import") != OK or not settings.get_value("params", "mipmaps/generate", false):
			printerr("FAIL: Mipmaps disabled on ", path)
			failures += 1
		elif DisplayServer.get_name() != "headless":
			var texture := load(path) as Texture2D
			if not texture or not texture.get_image().has_mipmaps():
				printerr("FAIL: Missing mip chain on ", path)
				failures += 1
	if failures == 0: print("PASS: mipmaps for %d Map prints including %d battlefields" % [prints.size(), data.fields.size()])
	quit(1 if failures else 0)
