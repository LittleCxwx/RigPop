extends SceneTree
func _init() -> void:
	print("has find_keycode_from_string ", OS.has_method("find_keycode_from_string"))
	print("img get_used_rect ", ClassDB.class_has_method("Image", "get_used_rect"))
	quit()
