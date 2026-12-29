extends SceneTree


func _initialize() -> void:
	var font: FontFile = load("res://assets/RayLiminalSansSC.otf")
	var missing := {}
	for character in FileAccess.get_file_as_string("res://locale/zh_CN.po"):
		if character > " " and not font.has_char(character.unicode_at(0)):
			missing[character] = true
	print("Bundled font covers the Chinese interface: ", "passed" if missing.is_empty() else missing.keys())
	quit(0 if missing.is_empty() else 1)
