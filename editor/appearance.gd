extends RefCounted

const Kit = preload("res://editor/theme.gd")
const Icons = preload("res://editor/icons.gd")

var app: Control
var toggle: Button
var path: String

func setup(editor: Control) -> void:
	app = editor
	path = app.data_root.path_join("appearance.cfg")
	var config := ConfigFile.new()
	if config.load(path) == OK:
		Kit.light = config.get_value("editor", "light", false) == true
	Icons.light = Kit.light
	app.theme = Kit.make()

func refresh_icon() -> void:
	toggle.icon = Icons.get_icon("moon" if Kit.light else "sun", 17)
	toggle.tooltip_text = "切换到深色模式" if Kit.light else "切换到浅色模式"

func switch_theme(save := true) -> void:
	var before := Kit.colors()
	Kit.light = not Kit.light
	Icons.light = Kit.light
	var after := Kit.colors()
	var colors := {}
	for i in before.size(): colors[before[i]] = after[i]
	app.theme = Kit.make()
	app.controls.theme = app.theme
	retint(app, colors)
	app.layer_panel.thumbnails.clear()
	app.rebuild_tree()
	app.rebuild_inspector()
	app.update_canvas()
	refresh_icon()
	if save:
		var config := ConfigFile.new()
		config.set_value("editor", "light", Kit.light)
		if config.save(path) != OK: app.notify("外观设置未能保存", true)

# 工具栏的局部样式不随 Theme 资源自动更新。跳过画布和素材控件。
func retint(node: Node, colors: Dictionary) -> void:
	if node == app.stage_stack or node == app.inspector or node is ColorPickerButton: return
	if node is Control:
		for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			if node.has_theme_color_override(key):
				var original: Color = node.get_theme_color(key)
				if colors.has(original): node.add_theme_color_override(key, colors[original])
		for key in ["normal", "panel", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			if not node.has_theme_stylebox_override(key): continue
			var style = node.get_theme_stylebox(key)
			if style is StyleBoxFlat:
				style.bg_color = colors.get(style.bg_color, style.bg_color)
				style.border_color = colors.get(style.border_color, style.border_color)
		if node is Button and node.icon != null:
			var id: Variant = Icons.cache.find_key(node.icon)
			if id is String:
				var fields: PackedStringArray = id.split("|")
				if fields.size() == 3 and Icons.PATHS.has(fields[0]):
					var ink := Color(fields[2])
					node.icon = Icons.get_icon(fields[0], int(fields[1]), colors.get(ink, ink))
		node.queue_redraw()
	for child in node.get_children(): retint(child, colors)

func style_dialog(dialog: AcceptDialog) -> void:
	if dialog == app.file_dialog: return
	if dialog.get_ok_button().text == "OK": dialog.ok_button_text = "确定"
	if dialog is ConfirmationDialog:
		if dialog.get_cancel_button().text == "Cancel": dialog.cancel_button_text = "取消"
		app.controls.style_outline(dialog.get_cancel_button())
		dialog.get_cancel_button().custom_minimum_size = Vector2(80, 32)
	app.controls.style_primary(dialog.get_ok_button())
	dialog.get_ok_button().custom_minimum_size = Vector2(80, 32)
