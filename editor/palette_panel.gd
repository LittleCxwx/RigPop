extends RefCounted

const PaletteLibrary = preload("res://services/palette_library.gd")
const ThemeKit = preload("res://editor/theme.gd")

var app: Control
var selected := -1
var document := 0
var custom_name := ""

func _init(editor: Control) -> void:
	app = editor

func active_colors() -> Array:
	var colors: Array = app.doc.model.palette
	# 旧模板的默认色样仅在显示时替换，打开旧工程不产生脏标记。
	if colors in [
		["263642", "f3f5ef", "8ecfbe", "4a9f91", "f18b80", "bcca82", "e8bd78", "9296b0"],
		["303447", "f5f1ea", "d9d4e3", "f1b4a8", "9779ce", "655493", "b6cfc9", "e5b777"],
		["262536", "f0ad67", "cf7851", "ffe2a7", "ec826c", "8aead0", "ffe17f", "535c72"]]:
		return PaletteLibrary.PRESETS["Sweetie 16"]
	return colors

func build(parent: VBoxContainer) -> void:
	var id: int = app.doc.get_instance_id()
	var colors: Array = active_colors()
	if document != id:
		document = id
		selected = -1
		custom_name = ""
	if selected >= colors.size(): selected = -1
	var custom := PaletteLibrary.load_custom(app.data_root)
	build_picker(parent, colors, custom)

	var swatches := HFlowContainer.new()
	swatches.add_theme_constant_override("h_separation", 4)
	swatches.add_theme_constant_override("v_separation", 4)
	parent.add_child(swatches)
	for i in colors.size():
		var hex: String = colors[i]
		var color := Color(hex)
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(24, 24)
		swatch.focus_mode = Control.FOCUS_NONE
		swatch.tooltip_text = "#" + hex.to_upper() + " · 左键主色 / 右键副色"
		var border := ThemeKit.INK if i == selected else ThemeKit.LINE_2
		var normal := ThemeKit.flat(color, 3, border)
		if i == selected: normal.set_border_width_all(2)
		swatch.add_theme_stylebox_override("normal", normal)
		swatch.add_theme_stylebox_override("hover", ThemeKit.flat(color, 3, ThemeKit.INK))
		swatch.pressed.connect(func() -> void:
			selected = i
			app.pixel.color = color
			app.rebuild_inspector.call_deferred())
		swatch.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				app.pixel.secondary_color = color
				app.inspector_panel.sync_paint_colors()
				swatch.accept_event())
		swatches.add_child(swatch)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	parent.add_child(actions)
	var add: Button = app.controls.tool_button(actions, "new", "加入当前颜色", add_color)
	var replace: Button = app.controls.tool_button(actions, "pencil", "用当前颜色替换选中色样", replace_selected)
	var remove: Button = app.controls.tool_button(actions, "trash", "删除选中色样", remove_selected)
	var save: Button = app.controls.button(actions, "保存色板", show_save, "save")
	save.tooltip_text = "保存为可在其他工程复用的本机自定义色板。"
	save.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save.disabled = colors.is_empty()
	replace.disabled = selected < 0
	remove.disabled = selected < 0
	add.disabled = colors.size() >= 256

func build_picker(parent: Node, colors: Array, custom: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.fit_to_longest_item = false
	picker.name = "SwatchLibrary"
	picker.clip_text = true
	picker.tooltip_text = "切换工程的色样。已绘制的像素保留原色。"
	row.add_child(picker)
	var active := -1
	picker.add_separator("像素与复古")
	for name in PaletteLibrary.PRESETS:
		if name == "基础 RGB / CMY": picker.add_separator("通用绘画")
		var palette: Array = PaletteLibrary.PRESETS[name]
		picker.add_item("%s · %d 色" % [name, palette.size()])
		picker.set_item_metadata(picker.item_count - 1, {"colors": palette})
		if colors == palette: active = picker.item_count - 1
	if not custom.is_empty():
		picker.add_separator("自定义")
		var names := custom.keys()
		names.sort()
		for name in names:
			var palette: Array = custom[name]
			picker.add_item("%s · %d 色" % [name, palette.size()])
			picker.set_item_metadata(picker.item_count - 1, {"colors": palette, "name": name})
			if colors == palette and (name == custom_name or active < 0): active = picker.item_count - 1
	picker.select(active)
	if active < 0: picker.text = "自定义 · %d 色" % colors.size()
	var entry: Variant = picker.get_selected_metadata()
	var active_name := str(entry.get("name", "")) if entry is Dictionary else ""
	var delete_palette: Button = app.controls.tool_button(row, "trash", "从本机库删除此自定义色板", confirm_remove_custom.bind(active_name))
	delete_palette.disabled = active_name.is_empty()
	picker.item_selected.connect(func(index: int) -> void:
		var choice: Dictionary = picker.get_item_metadata(index)
		custom_name = str(choice.get("name", ""))
		selected = 0
		app.pixel.color = Color(choice.colors[0])
		set_colors(choice.colors.duplicate(), "切换色板"))

func set_colors(colors: Array, action: String) -> void:
	app.edit(action, func() -> void: app.doc.model.palette = colors)
	app.rebuild_inspector.call_deferred()

func add_color() -> void:
	var colors: Array = active_colors().duplicate()
	var color: Color = app.pixel.color
	for i in colors.size():
		if Color(colors[i]) == color:
			selected = i
			app.rebuild_inspector.call_deferred()
			return
	if colors.size() >= 256: return
	selected = colors.size()
	colors.append(PaletteLibrary.hex(color))
	set_colors(colors, "添加色样")

func replace_selected() -> void:
	var colors: Array = active_colors().duplicate()
	colors[selected] = PaletteLibrary.hex(app.pixel.color)
	set_colors(colors, "替换色样")

func remove_selected() -> void:
	var colors: Array = active_colors().duplicate()
	colors.remove_at(selected)
	selected = -1
	set_colors(colors, "删除色样")

func show_save() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "保存自定义色板"
	dialog.theme = app.theme
	dialog.ok_button_text = "保存"
	dialog.cancel_button_text = "取消"
	dialog.dialog_hide_on_ok = false
	var name := LineEdit.new()
	name.placeholder_text = "色板名称"
	name.text = custom_name
	name.max_length = 48
	name.custom_minimum_size.x = 300
	dialog.add_child(name)
	dialog.register_text_enter(name)
	dialog.get_ok_button().disabled = name.text.strip_edges().is_empty()
	name.text_changed.connect(func(value: String) -> void: dialog.get_ok_button().disabled = value.strip_edges().is_empty())
	dialog.confirmed.connect(func() -> void:
		var title := name.text.strip_edges()
		if title.is_empty(): return
		var custom := PaletteLibrary.load_custom(app.data_root)
		custom[title] = active_colors().duplicate()
		if write_custom(custom):
			custom_name = title
			dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	app.add_child(dialog)
	dialog.popup_centered()
	name.grab_focus()
	name.select_all()

func confirm_remove_custom(name: String) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "删除自定义色板"
	dialog.dialog_text = "从本机色板库移除「%s」？" % name
	dialog.theme = app.theme
	dialog.ok_button_text = "删除"
	dialog.cancel_button_text = "取消"
	dialog.confirmed.connect(func() -> void:
		var custom := PaletteLibrary.load_custom(app.data_root)
		custom.erase(name)
		if write_custom(custom): custom_name = ""
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	app.add_child(dialog)
	dialog.popup_centered()

func write_custom(palettes: Dictionary) -> bool:
	var result := PaletteLibrary.save_custom(app.data_root, palettes)
	if result != OK:
		app.notify("无法写入本机色板库", true)
		return false
	app.rebuild_inspector.call_deferred()
	return true
