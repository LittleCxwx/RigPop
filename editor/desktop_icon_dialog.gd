extends ConfirmationDialog

signal export_selected(image: Image)

const Canvas = preload("res://editor/pixel_canvas.gd")
const Icons = preload("res://editor/icons.gd")
const APP_ICON = preload("res://assets/rigpop-icon.png")
const IconImport = preload("res://services/icon_import.gd")
const ThemeKit = preload("res://editor/theme.gd")
var canvas: Control
var preview := TextureRect.new()
var feedback := Label.new()

func _ready() -> void:
	title = "桌宠 EXE 图标"
	ok_button_text = "使用自定义图标"
	cancel_button_text = "取消"
	add_button("使用 RigPop 图标", true, "default")
	custom_action.connect(func(action: StringName) -> void:
		if action == &"default":
			hide()
			export_selected.emit(null)
			queue_free())
	confirmed.connect(func() -> void:
		hide()
		export_selected.emit(canvas.image)
		queue_free())
	canceled.connect(queue_free)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	add_child(content)
	var toolbar := HBoxContainer.new()
	content.add_child(toolbar)
	var tools := ButtonGroup.new()
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(42, 26)
	picker.color = Color("8d40bf")
	picker.tooltip_text = "画笔颜色"
	for kind in ["pencil", "eraser", "fill"]:
		var button := Button.new()
		button.icon = Icons.get_icon(kind, 17)
		button.tooltip_text = {"pencil": "画笔", "eraser": "橡皮擦", "fill": "填充"}[kind]
		button.toggle_mode = true
		button.button_group = tools
		button.button_pressed = kind == "pencil"
		button.pressed.connect(func() -> void: canvas.tool = kind)
		toolbar.add_child(button)
	toolbar.add_child(picker)
	ThemeKit.style_color_picker(picker.get_picker())
	picker.color_changed.connect(func(color: Color) -> void: canvas.color = color)
	var import_button := Button.new()
	import_button.icon = Icons.get_icon("open", 17)
	import_button.tooltip_text = "导入图标"
	import_button.pressed.connect(choose_icon)
	toolbar.add_child(import_button)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)
	var reset := Button.new()
	reset.icon = Icons.get_icon("trash", 16)
	reset.tooltip_text = "清空图标画布"
	reset.pressed.connect(clear)
	toolbar.add_child(reset)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	content.add_child(body)
	canvas = Canvas.new()
	canvas.custom_minimum_size = Vector2(336, 336)
	canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	canvas.color = picker.color
	canvas.image_changed.connect(update_preview)
	body.add_child(canvas)
	preview.custom_minimum_size = Vector2(64, 64)
	preview.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	body.add_child(preview)
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.custom_minimum_size.y = 34
	content.add_child(feedback)
	clear()

func clear() -> void:
	canvas.set_image(Image.create_empty(32, 32, false, Image.FORMAT_RGBA8))
	feedback.text = ""
	update_preview()

func choose_icon() -> void:
	var dialog := FileDialog.new()
	dialog.title = "选择图标图片"
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp,*.ico ; 图标图片"])
	dialog.use_native_dialog = true
	dialog.file_selected.connect(func(path: String) -> void:
		import_icon(path)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.65)

func import_icon(path: String) -> void:
	var result := IconImport.read(path)
	if not result.error.is_empty():
		feedback.add_theme_color_override("font_color", ThemeKit.SIGNAL)
		feedback.text = result.error
	else:
		canvas.set_image(result.image)
		feedback.add_theme_color_override("font_color", ThemeKit.INK_2)
		feedback.text = "%s×%s → %s×%s" % [result.original.x, result.original.y, result.fitted.x, result.fitted.y]
		update_preview()

func update_preview() -> void:
	var has_art: bool = canvas.image.get_used_rect().has_area()
	preview.texture = canvas.texture if has_art else APP_ICON
	get_ok_button().disabled = not has_art
