extends ConfirmationDialog

signal applied(effects: Array)

const States = preload("res://core/desktop_states.gd")
const Effects = preload("res://runtime/shared/pixel_effects.gd")
const Controls = preload("res://editor/effect_controls.gd")
const Icons = preload("res://editor/icons.gd")
const ThemeKit = preload("res://editor/theme.gd")
var model: Dictionary
var textures: Dictionary
var entries: Array
var list := ItemList.new()
var editor_area := VBoxContainer.new()
var error := Label.new()
var add_button_control: Button
var remove_button: Button
var index := -1

func setup(data: Dictionary, art: Dictionary = {}) -> void:
	model = data
	textures = art
	entries = States.effects(model)
	title = "桌宠特效快捷键"
	ok_button_text = "应用"
	cancel_button_text = "取消"
	dialog_hide_on_ok = false
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	add_child(content)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(body)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 148
	body.add_child(sidebar)
	var toolbar := HBoxContainer.new()
	sidebar.add_child(toolbar)
	add_button_control = tool_button("new", "添加特效")
	remove_button = tool_button("trash", "删除当前特效")
	toolbar.add_child(add_button_control)
	toolbar.add_child(remove_button)
	add_button_control.pressed.connect(func() -> void:
		entries.append({"name": Effects.NAMES.spark, "key": "", "preset": "spark", "part": "", "size": 1.0})
		select_entry(entries.size() - 1))
	remove_button.pressed.connect(func() -> void:
		entries.remove_at(index)
		select_entry(mini(index, entries.size() - 1)))
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_stylebox_override("panel", ThemeKit.flat(ThemeKit.PAPER, 3, ThemeKit.LINE, 6, 7))
	list.add_theme_stylebox_override("selected", ThemeKit.flat(ThemeKit.SELECT, 3))
	list.add_theme_stylebox_override("selected_focus", ThemeKit.flat(ThemeKit.SELECT, 3, ThemeKit.LINE_2))
	list.add_theme_color_override("font_selected_color", ThemeKit.INK)
	list.add_theme_constant_override("v_separation", 8)
	list.item_selected.connect(select_entry)
	sidebar.add_child(list)
	editor_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(editor_area)
	error.add_theme_color_override("font_color", ThemeKit.SIGNAL)
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(error)
	confirmed.connect(save)
	canceled.connect(queue_free)
	select_entry(0 if not entries.is_empty() else -1)

func select_entry(selected: int) -> void:
	index = selected
	refresh_list()
	for child in editor_area.get_children():
		editor_area.remove_child(child)
		child.queue_free()
	if index < 0:
		var empty := Label.new()
		empty.text = "暂无特效"
		editor_area.add_child(empty)
		return
	var record: Dictionary = entries[index]
	var row := HBoxContainer.new()
	var caption := Label.new()
	caption.text = "触发键"
	row.add_child(caption)
	var key := LineEdit.new()
	key.text = record.key
	key.max_length = 22
	key.custom_minimum_size.x = 84
	key.text_changed.connect(func(value: String) -> void:
		record.key = value
		refresh_list())
	row.add_child(key)
	editor_area.add_child(row)
	var controls := Controls.new()
	controls.setup(model, textures, record)
	controls.preset_changed.connect(refresh_list)
	editor_area.add_child(controls)

func refresh_list() -> void:
	list.clear()
	for entry in entries:
		var key := str(entry.key).strip_edges()
		var prefix := key + "   " if not key.is_empty() else ""
		list.add_item(prefix + str(Effects.NAMES.get(entry.preset, entry.name)))
	if index >= 0: list.select(index)
	add_button_control.disabled = entries.size() >= 24
	remove_button.disabled = index < 0

func tool_button(icon_name: String, hint: String) -> Button:
	var button := Button.new()
	button.icon = Icons.get_icon(icon_name, 16)
	button.tooltip_text = hint
	return button

func save() -> void:
	error.text = States.key_error(States.read(model) + entries, model.bindings)
	if not error.text.is_empty(): return
	applied.emit(entries.duplicate(true))
	hide()
	queue_free()
