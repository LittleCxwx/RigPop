extends RefCounted

const Character = preload("res://core/character.gd")
const Store = preload("res://services/project_store.gd")
const Icons = preload("res://editor/icons.gd")
const ThemeKit = preload("res://editor/theme.gd")

const INK := Color("88dece")
const BACKGROUND := Color("253937")

var app: Control
var selected := ""

func _init(editor: Control) -> void:
	app = editor

func items() -> Array:
	return app.doc.model.get("references", [])

func find(id: String) -> Dictionary:
	if id.is_empty(): return {}
	for reference in items():
		if reference.id == id: return reference
	return {}

func select(id: String) -> void:
	app.flush_field()
	selected = id
	app.selected = ""
	app.mask_part = ""
	app.stage.selected_ids = PackedStringArray()
	if app.mode != 1: app.set_mode(1)
	else:
		app.update_canvas()
		app.rebuild_inspector()
	app.rebuild_tree()

func append_rows(root: TreeItem) -> void:
	for reference in items():
		var row: TreeItem = app.tree.create_item(root)
		row.set_text(0, "参考 · " + str(reference.name))
		row.set_icon(0, Icons.get_icon("image", 14, INK))
		row.set_metadata(0, reference.id)
		row.set_meta("reference", true)
		row.set_tooltip_text(0, "参考图层 · %s" % reference.name)
		row.set_custom_bg_color(0, BACKGROUND)
		row.set_custom_color(0, INK if reference.visible else ThemeKit.MUTED)
		row.add_button(0, Icons.get_icon("eye" if reference.visible else "eye_off", 14, INK if reference.visible else ThemeKit.MUTED),
			0, false, "隐藏参考图" if reference.visible else "显示参考图")
		if reference.id == selected: row.select(0)

func choose_file() -> void:
	app.file_purpose = "reference"
	app.file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	app.file_dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 参考图片"])
	app.file_dialog.title = "导入参考图片"
	app.file_dialog.popup_centered()

func import_file(path: String) -> void:
	if items().size() >= 16:
		app.notify("每个工程最多可添加 16 张参考图", true)
		return
	var image := Image.load_from_file(path)
	if image == null or image.is_empty() or image.get_width() > 4096 or image.get_height() > 4096:
		app.notify("参考图片无法读取或尺寸超过 4096 像素", true)
		return
	image.convert(Image.FORMAT_RGBA8)
	var encoded := image.save_png_to_buffer()
	if encoded.is_empty():
		app.notify("无法保存参考图片", true)
		return
	var id := Character.uid("reference")
	var asset := "assets/%s.png" % id
	var reference := {"id": id, "name": path.get_file().get_basename(), "asset": asset,
		"visible": true, "opacity": 0.65}
	fit(reference, Vector2(image.get_size()))
	app.edit("导入参考图片", func() -> void:
		app.doc.reference_art[asset] = Store.reference_asset(image, encoded)
		if not app.doc.model.has("references"): app.doc.model.references = []
		app.doc.model.references.append(reference))
	select(id)
	app.notify("已导入参考图 · %d × %d px" % [image.get_width(), image.get_height()])

func fit(reference: Dictionary, dimensions: Vector2) -> void:
	var bounds: Rect2 = app.stage.bounds
	var part := Character.find_part(app.doc.model, app.selected)
	if not part.is_empty():
		var image: Image = app.doc.images.get(app.current_asset(part))
		if image != null and part.get("kind", "part") != "joint":
			var clip := Character.find_action(app.doc.model, app.action_id)
			var poses := Character.transforms(app.doc.model, clip, app.frame)
			var pivot := Character.image_pivot(part, Character.pose(clip, part.id, app.frame))
			bounds = poses.get(part.id, Transform2D.IDENTITY) * Rect2(-pivot, Vector2(image.get_size()))
	if not bounds.has_area(): bounds = Rect2(-32, -32, 64, 64)
	var extent := dimensions * minf(bounds.size.x / dimensions.x, bounds.size.y / dimensions.y)
	var position := bounds.get_center() - extent * 0.5
	reference.position = [position.x, position.y]
	reference.width = clampf(extent.x, 0.001, 32768.0)

func toggle_visibility(id: String) -> void:
	var reference := find(id)
	if reference.is_empty(): return
	app.edit("切换参考图可见性", func() -> void: reference.visible = not reference.visible)
	app.rebuild_tree()

func remove(id: String) -> void:
	var reference := find(id)
	if reference.is_empty(): return
	app.edit("移除参考图", func() -> void:
		items().erase(reference)
		if items().all(func(other: Dictionary) -> bool: return other.asset != reference.asset):
			app.doc.reference_art.erase(reference.asset)
		if items().is_empty(): app.doc.model.erase("references"))
	app.refresh_all()

func show_menu(id: String, at: Vector2) -> void:
	var reference := find(id)
	var menu := PopupMenu.new()
	menu.theme = app.theme
	menu.add_item("参考图属性", 0)
	menu.add_item("隐藏参考图" if reference.visible else "显示参考图", 1)
	menu.add_item("移除参考图", 2)
	menu.id_pressed.connect(func(choice: int) -> void:
		if choice == 0: select.call_deferred(id)
		elif choice == 1: toggle_visibility.call_deferred(id)
		else: remove.call_deferred(id))
	menu.popup_hide.connect(menu.queue_free)
	app.add_child(menu)
	menu.position = Vector2i(at)
	menu.popup()

func inspector(reference: Dictionary) -> void:
	var panel: VBoxContainer = app.inspector
	app.controls.heading(panel, "参考图层")
	app.controls.name_field(panel, reference.name, func(value: String) -> void:
		app.edit("重命名参考图", func() -> void: reference.name = value)
		app.rebuild_tree())
	var texture: Texture2D = app.doc.reference_art[reference.asset].texture
	panel.add_child(app.controls.label("源图  %d × %d px" % [texture.get_width(), texture.get_height()], 13, ThemeKit.MUTED))
	for axis in 2:
		app.controls.number_field(panel, ["位置 X / px", "位置 Y / px"][axis], reference.position[axis], -32768, 32768, 0.1,
			func(value: float) -> void: app.edit("移动参考图", func() -> void: reference.position[axis] = value))
	app.controls.number_field(panel, "显示宽度 / px", reference.width, 0.001, 32768, 0.001,
		func(value: float) -> void: app.edit("缩放参考图", func() -> void: reference.width = value))
	app.controls.number_field(panel, "不透明度 / %", float(reference.opacity) * 100.0, 0, 100, 1,
		func(value: float) -> void: app.edit("调整参考图不透明度", func() -> void: reference.opacity = value / 100.0))
	app.controls.action_row(panel, "移除参考图", "trash", remove.bind(reference.id))
