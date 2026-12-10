extends ConfirmationDialog

const LayerStyle = preload("res://core/layer_style.gd")
const ThemeKit = preload("res://editor/theme.gd")

func setup(app: Control, part: Dictionary) -> void:
	title = "图层样式 · " + str(part.name)
	theme = app.theme
	ok_button_text = "关闭"
	get_cancel_button().hide()
	var style: Dictionary = part.get("appearance", {}).duplicate(true)
	var shadow: Dictionary = style.get("shadow", {}).duplicate(true)
	var preview := func() -> void:
		style.shadow = shadow
		if LayerStyle.active(style) or shadow.has("x") or shadow.has("y") or shadow.has("radius") or shadow.has("color"):
			part.appearance = style
		else: part.erase("appearance")
		app.update_canvas(true)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	add_child(col)
	var name_field := LineEdit.new()
	name_field.custom_minimum_size.x = 158
	name_field.text = str(part.name)
	pair(app, col, "图层名称", name_field)
	name_field.text_submitted.connect(func(_value: String) -> void: name_field.release_focus())
	add_option(app, col, "混合模式", LayerStyle.BLENDS, str(style.get("blend", "normal")), func(key: String) -> void:
		style.blend = key
		preview.call())
	add_option(app, col, "颜色滤镜", LayerStyle.FILTERS, str(style.get("filter", "none")), func(key: String) -> void:
		style.filter = key
		preview.call())
	var opacity: SpinBox = app.controls.number_field(col, "不透明度 / %", float(style.get("opacity", 1.0)) * 100, 0, 100, 1,
		func(value: float) -> void:
			style.opacity = value / 100.0
			preview.call())
	var shadow_fields := VBoxContainer.new()
	var enabled: CheckBox = app.controls.check_field(col, "投影", bool(shadow.get("enabled", false)), func(value: bool) -> void:
		shadow.enabled = value
		preview.call())
	col.add_child(shadow_fields)
	var x: SpinBox = app.controls.number_field(shadow_fields, "偏移 X / px", shadow.get("x", 3), -128, 128, 1,
		func(value: float) -> void:
			shadow.x = value
			preview.call())
	var y: SpinBox = app.controls.number_field(shadow_fields, "偏移 Y / px", shadow.get("y", 3), -128, 128, 1,
		func(value: float) -> void:
			shadow.y = value
			preview.call())
	var radius: SpinBox = app.controls.number_field(shadow_fields, "柔化半径 / px", shadow.get("radius", 0), 0, 32, 1,
		func(value: float) -> void:
			shadow.radius = value
			preview.call())
	var color := ColorPickerButton.new()
	color.color = Color(shadow.get("color", "00000080"))
	color.custom_minimum_size.y = 28
	pair(app, shadow_fields, "投影颜色", color)
	ThemeKit.style_color_picker(color.get_picker())
	color.color_changed.connect(func(value: Color) -> void:
		shadow.color = value.to_html()
		preview.call())
	var toggle_shadow := func(use_shadow: bool) -> void:
		for field in [x, y, radius]: field.editable = use_shadow
		color.disabled = not use_shadow
		shadow_fields.modulate = Color.WHITE if use_shadow else Color(1, 1, 1, 0.5)
	enabled.toggled.connect(toggle_shadow)
	toggle_shadow.call(enabled.button_pressed)
	for field in [opacity, x, y, radius]:
		field.live_scrub = true
	app.begin_change()
	visibility_changed.connect(func() -> void:
		if visible: return
		for field in [opacity, x, y, radius]:
			field.apply()
		var new_name := name_field.text.strip_edges()
		if not new_name.is_empty(): part.name = new_name
		app.commit_change("修改图层属性")
		app.rebuild_tree()
		app.rebuild_inspector()
		queue_free())

func add_option(app: Control, parent: Node, label: String, entries: Dictionary, selected: String, change: Callable) -> void:
	var picker := OptionButton.new()
	picker.custom_minimum_size.x = 158
	for key in entries:
		picker.add_item(entries[key])
		picker.set_item_metadata(picker.item_count - 1, key)
		if key == selected: picker.select(picker.item_count - 1)
	picker.item_selected.connect(func(index: int) -> void: change.call(str(picker.get_item_metadata(index))))
	pair(app, parent, label, picker)

func pair(app: Control, parent: Node, label: String, field: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var caption: Label = app.controls.label(label)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	row.add_child(field)
