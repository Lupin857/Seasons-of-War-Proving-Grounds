extends SceneTree

func _init():
	var dir = OS.get_cmdline_user_args()[0]
	for art in ["43", "28", "produce", "mobilize", "shop"]:
		var img = Image.load_from_file("res://art/map/" + art + ".webp")
		if img == null or img.save_png(dir + "/" + art + ".png") != OK:
			quit(1)
			return
	quit()
