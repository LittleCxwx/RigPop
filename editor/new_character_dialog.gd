extends ConfirmationDialog

signal create_requested(kind: String, character_name: String, canvas_size: Vector2i)
signal psd_requested

const ThemeKit = preload("res://editor/theme.gd")
const Icons = preload("res://editor/icons.gd")
const DEFAULT_SIZE := Vector2i(64, 64)
const MAX_SIZE := 4096
const SIZES: Array[Vector2i] = [
	Vector2i(32, 32), DEFAULT_SIZE, Vector2i(128, 128), Vector2i(256, 256),
	Vector2i(512, 512), Vector2i(1920, 1080), Vector2i(3840, 2160),
]

var title_field: LineEdit
var source: OptionButton
var size_fields: VBoxContainer
var preset: OptionButton
var width_field: SpinBox
var height_field: SpinBox

func setup(controls: RefCounted, templates: Dictionary) -> void:
	title = "新建角色"
	ok_button_text = "创建"
	cancel_button_text = "取消"
	dialog_hide_on_ok = false
	var frame := ThemeKit.flat(ThemeKit.PAPER, 5, ThemeKit.LINE_2)
	frame.set_expand_margin_all(1)
	frame.expand_margin_top = 30
	frame.shadow_color = Color(0, 0, 0, 0.16)
	frame.shadow_size = 8
	add_theme_stylebox_override("embedded_border", frame)
	add_theme_stylebox_override("embedded_unfocused_border", frame)
	add_theme_color_override("title_color", ThemeKit.INK)
	add_theme_constant_override("title_height", 30)
	add_theme_icon_override("close", Icons.get_icon("close", 16, ThemeKit.INK_2))
	add_theme_icon_override("close_pressed", Icons.get_icon("close", 16, ThemeKit.SIGNAL))

	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	var name_row := field_row(col, controls.label("角色名称"))
	title_field = LineEdit.new()
	title_field.placeholder_text = "输入角色名称"
	title_field.custom_minimum_size.y = 30
	title_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(title_field)

	var source_row := field_row(col, controls.label("起始内容"))
	source = OptionButton.new()
	source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	source.add_item("空白画布")
	source.set_item_metadata(0, "empty")
	for kind in templates:
		source.add_item(templates[kind])
		source.set_item_metadata(source.item_count - 1, kind)
	source.add_item("火柴人桌宠 · 自选输入设备")
	source.set_item_metadata(source.item_count - 1, "desktop")
	source_row.add_child(source)

	size_fields = VBoxContainer.new()
	size_fields.add_theme_constant_override("separation", 8)
	col.add_child(size_fields)
	var preset_row := field_row(size_fields, controls.label("画布预设"))
	preset = OptionButton.new()
	preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preset.add_item("自定义")
	for extent in SIZES:
		preset.add_item("%d × %d px" % [extent.x, extent.y])
	preset_row.add_child(preset)
	width_field = controls.number_field(size_fields, "宽度 / px", DEFAULT_SIZE.x, 1, MAX_SIZE, 1, update_preset)
	height_field = controls.number_field(size_fields, "高度 / px", DEFAULT_SIZE.y, 1, MAX_SIZE, 1, update_preset)
	update_preset(0)

	title_field.text_changed.connect(func(value: String) -> void:
		get_ok_button().disabled = value.strip_edges().is_empty())
	get_ok_button().disabled = true
	register_text_enter(title_field)
	source.item_selected.connect(func(index: int) -> void: size_fields.visible = index == 0)
	preset.item_selected.connect(func(index: int) -> void:
		if index == 0: return
		var extent := SIZES[index - 1]
		width_field.value = extent.x
		height_field.value = extent.y)
	confirmed.connect(submit)
	canceled.connect(queue_free)
	controls.style_primary(get_ok_button())
	controls.style_outline(get_cancel_button())
	add_button("从 PSD 新建…", true, "psd")
	custom_action.connect(func(_action: StringName) -> void:
		hide()
		queue_free()
		psd_requested.emit())

func field_row(parent: Node, caption: Label) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	caption.custom_minimum_size.x = 94
	row.add_child(caption)
	parent.add_child(row)
	return row

func update_preset(_value: float) -> void:
	preset.select(SIZES.find(canvas_size()) + 1)

func canvas_size() -> Vector2i:
	return Vector2i(int(width_field.value), int(height_field.value))

func submit() -> void:
	var character_name := title_field.text.strip_edges()
	if character_name.is_empty(): return
	var kind := str(source.get_selected_metadata())
	if kind == "empty":
		width_field.apply()
		height_field.apply()
	var extent := canvas_size() if kind == "empty" else Vector2i.ZERO
	hide()
	queue_free()
	create_requested.emit(kind, character_name, extent)
