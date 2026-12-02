extends ConfirmationDialog

signal saved(settings: Dictionary)

const Profiles = preload("res://core/desktop_profiles.gd")
const Icons = preload("res://editor/icons.gd")
const ThemeKit = preload("res://editor/theme.gd")

var model: Dictionary
var settings: Dictionary
var selected := 0
var list := ItemList.new()
var details := VBoxContainer.new()
var error := Label.new()
var add_button := Button.new()
var remove_button := Button.new()

func setup(data: Dictionary) -> void:
	model = data
	settings = Profiles.read(model)
	if settings.items.is_empty(): settings.items.append(Profiles.profile("normal", Profiles.hands_for(model)))
	selected = settings.active
	title = "桌宠配置"
	ok_button_text = "应用"
	cancel_button_text = "取消"
	dialog_hide_on_ok = false
	var content := VBoxContainer.new()
	add_child(content)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(columns)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 180
	columns.add_child(sidebar)
	var controls := HBoxContainer.new()
	sidebar.add_child(controls)
	add_button.icon = Icons.get_icon("new", 16)
	add_button.tooltip_text = "添加配置"
	controls.add_child(add_button)
	add_button.pressed.connect(func() -> void:
		settings.items.append(Profiles.profile("masked", Profiles.hands_for(model)))
		select(settings.items.size() - 1))
	remove_button.icon = Icons.get_icon("trash", 16)
	remove_button.tooltip_text = "移除配置"
	controls.add_child(remove_button)
	remove_button.pressed.connect(func() -> void:
		if settings.items.size() <= 1: return
		settings.items.remove_at(selected)
		if settings.active > selected: settings.active -= 1
		settings.active = mini(settings.active, settings.items.size() - 1)
		select(mini(selected, settings.items.size() - 1)))
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_stylebox_override("panel", ThemeKit.flat(ThemeKit.PAPER, 3, ThemeKit.LINE, 6, 7))
	list.add_theme_stylebox_override("selected", ThemeKit.flat(ThemeKit.SELECT, 3))
	list.add_theme_stylebox_override("selected_focus", ThemeKit.flat(ThemeKit.SELECT, 3, ThemeKit.LINE_2))
	list.add_theme_color_override("font_selected_color", ThemeKit.INK)
	list.add_theme_constant_override("v_separation", 8)
	sidebar.add_child(list)
	list.item_selected.connect(select)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(details)
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error.add_theme_color_override("font_color", Color("c04d66"))
	content.add_child(error)
	confirmed.connect(apply_settings)
	canceled.connect(queue_free)
	select(selected)

func select(index: int) -> void:
	selected = index
	refresh_list()
	for child in details.get_children():
		details.remove_child(child)
		child.queue_free()
	var item: Dictionary = settings.items[selected]
	var type := OptionButton.new()
	for kind in Profiles.LABELS:
		type.add_item(Profiles.LABELS[kind])
		var option := type.item_count - 1
		type.set_item_metadata(option, kind)
		if item.kind == kind: type.select(option)
	row("配置类型", type)
	var name := LineEdit.new()
	name.text = item.name
	name.max_length = 36
	row("名称", name)
	name.text_changed.connect(func(value: String) -> void:
		item.name = value
		refresh_list())
	type.item_selected.connect(func(option: int) -> void:
		if item.name == Profiles.LABELS[item.kind]: item.name = type.get_item_text(option)
		item.kind = type.get_item_metadata(option)
		if item.kind == "wasd" or (item.kind == "custom" and not item.has("key_draft")):
			item.keys = Profiles.profile(item.kind).keys
		select(selected))
	var default := CheckButton.new()
	default.text = "启动时使用"
	default.button_pressed = settings.active == selected
	default.disabled = default.button_pressed
	details.add_child(default)
	default.pressed.connect(func() -> void:
		settings.active = selected
		select(selected))
	if item.kind == "normal": return
	for side in 2:
		var hand := OptionButton.new()
		hand.fit_to_longest_item = false
		hand.add_item("选择手部")
		hand.set_item_metadata(0, "")
		for part in model.parts:
			if Profiles.chain(model, part.id).is_empty(): continue
			hand.add_item(part.name)
			var at := hand.item_count - 1
			hand.set_item_metadata(at, part.id)
			if item.hands[side] == part.id: hand.select(at)
		row("左手" if side == 0 else "右手", hand)
		hand.item_selected.connect(func(at: int) -> void: item.hands[side] = hand.get_item_metadata(at))
	if item.kind == "custom":
		var keys := TextEdit.new()
		keys.custom_minimum_size.y = 90
		keys.add_theme_stylebox_override("normal", ThemeKit.flat(ThemeKit.SURFACE, 3, ThemeKit.LINE_2, 8, 6))
		keys.add_theme_stylebox_override("focus", ThemeKit.flat(Color.TRANSPARENT, 3, ThemeKit.INK_2))
		keys.add_theme_color_override("font_color", ThemeKit.INK)
		keys.add_theme_color_override("caret_color", ThemeKit.INK)
		keys.add_theme_color_override("selection_color", ThemeKit.SELECT)
		keys.placeholder_text = "W\nA S D"
		keys.tooltip_text = "每行对应一排，使用空格分隔键名。最多四排，每排六键。"
		var rows := PackedStringArray()
		for keys_row in item.keys: rows.append(" ".join(PackedStringArray(keys_row)))
		keys.text = str(item.get("key_draft", "\n".join(rows)))
		item.key_draft = keys.text
		keys.text_changed.connect(func() -> void: item.key_draft = keys.text)
		row("键位布局", keys)

func row(title_text: String, control: Control) -> void:
	var entry := HBoxContainer.new()
	var caption := Label.new()
	caption.text = title_text
	caption.custom_minimum_size.x = 76
	entry.add_child(caption)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.add_child(control)
	details.add_child(entry)

func refresh_list() -> void:
	list.clear()
	for item in settings.items: list.add_item(item.name if not item.name.is_empty() else Profiles.LABELS[item.kind])
	list.select(selected)
	add_button.disabled = settings.items.size() >= Profiles.LIMIT
	remove_button.disabled = settings.items.size() <= 1

func apply_settings() -> void:
	var cleaned := settings.duplicate(true)
	for item in cleaned.items:
		if item.name.strip_edges().is_empty(): item.name = Profiles.LABELS[item.kind]
		if item.kind != "normal":
			var left := Profiles.chain(model, item.hands[0])
			var right := Profiles.chain(model, item.hands[1])
			if left.is_empty() or right.is_empty() or left[0] == right[0]:
				error.text = "「%s」需要绑定两条独立的手臂。" % item.name
				return
		if item.kind == "custom" and item.has("key_draft"):
			var parsed := Profiles.parse_keys(item.key_draft)
			if not parsed.error.is_empty():
				error.text = "「%s」%s" % [item.name, parsed.error]
				return
			item.keys = parsed.rows
		item.erase("key_draft")
	saved.emit(cleaned)
	hide()
	queue_free()
