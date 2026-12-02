extends Window

signal applied(states: Array)

const DesktopStates = preload("res://core/desktop_states.gd")
const Character = preload("res://core/character.gd")
const Icons = preload("res://editor/icons.gd")
const ThemeKit = preload("res://editor/theme.gd")
const WINDOW_SIZE := Vector2i(736, 516)

var model: Dictionary
var states: Array
var current := 0
var state_list := ItemList.new()
var fields := VBoxContainer.new()
var remove_state := Button.new()
var error := Label.new()

func setup(data: Dictionary) -> void:
	hide()
	model = data
	states = DesktopStates.read(model)
	title = "桌宠状态与动作"
	min_size = Vector2i(636, 390)
	var background := PanelContainer.new()
	background.add_theme_stylebox_override("panel", ThemeKit.flat(ThemeKit.DESKTOP_BACKGROUND, 0, Color.TRANSPARENT, 18, 14))
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	background.add_child(content)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	content.add_child(body)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 170
	sidebar.add_theme_constant_override("separation", 10)
	body.add_child(sidebar)
	var tools := HBoxContainer.new()
	sidebar.add_child(tools)
	var title_label := heading("状态")
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_child(title_label)
	var add_state := icon_button("new", "新增状态")
	tools.add_child(add_state)
	remove_state.icon = Icons.get_icon("trash", 16)
	remove_state.tooltip_text = "删除状态"
	remove_state.custom_minimum_size = Vector2(30, 30)
	tools.add_child(remove_state)
	state_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	state_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sidebar.add_child(state_list)
	body.add_child(VSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_theme_constant_override("separation", 12)
	scroll.add_child(fields)
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error.add_theme_color_override("font_color", Color("a4262c"))
	error.hide()
	content.add_child(error)
	content.add_child(HSeparator.new())
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(footer)
	var commit := Button.new()
	commit.text = "应用"
	commit.custom_minimum_size = Vector2(88, 32)
	commit.theme_type_variation = &"DesktopApplyButton"
	commit.pressed.connect(save)
	footer.add_child(commit)
	var cancel := Button.new()
	cancel.text = "取消"
	cancel.custom_minimum_size = Vector2(88, 32)
	cancel.pressed.connect(queue_free)
	footer.add_child(cancel)
	state_list.item_selected.connect(func(index: int) -> void:
		current = index
		show_fields())
	add_state.pressed.connect(func() -> void:
		if states.size() >= DesktopStates.MAX_STATES: return
		states.append(DesktopStates.state("新状态"))
		current = states.size() - 1
		refresh_states()
		show_fields()
		add_state.disabled = states.size() >= DesktopStates.MAX_STATES)
	remove_state.pressed.connect(func() -> void:
		if states.size() <= 1: return
		states.remove_at(current)
		current = mini(current, states.size() - 1)
		refresh_states()
		show_fields()
		add_state.disabled = false)
	close_requested.connect(queue_free)
	refresh_states()
	show_fields()
	add_state.disabled = states.size() >= DesktopStates.MAX_STATES

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		set_input_as_handled()
		queue_free()

func refresh_states() -> void:
	state_list.clear()
	for i in states.size():
		var suffix := "  ·  启动" if i == 0 else ""
		var key := str(states[i].key).strip_edges()
		var prefix := key + "   " if not key.is_empty() else ""
		state_list.add_item(prefix + str(states[i].name) + suffix)
		state_list.set_item_tooltip_enabled(i, str(states[i].name).length() > 9)
	state_list.select(current)
	remove_state.disabled = states.size() <= 1

func show_fields() -> void:
	for child in fields.get_children():
		fields.remove_child(child)
		child.queue_free()
	var state: Dictionary = states[current]
	show_error("")
	fields.add_child(heading("基本信息"))
	var identity := HBoxContainer.new()
	identity.add_theme_constant_override("separation", 12)
	fields.add_child(identity)
	var name_entry := LineEdit.new()
	name_entry.text = state.name
	name_entry.max_length = 30
	name_entry.text_changed.connect(func(value: String) -> void:
		state.name = value
		refresh_states())
	labeled_input(identity, "状态名称", name_entry, true)
	var key_entry := LineEdit.new()
	key_entry.text = state.key
	key_entry.max_length = 24
	key_entry.placeholder_text = "未设置"
	key_entry.tooltip_text = "留空可取消切换键"
	key_entry.text_changed.connect(func(value: String) -> void:
		state.key = value
		refresh_states())
	key_entry.custom_minimum_size.x = 112
	labeled_input(identity, "切换键", key_entry)
	var pose := action_picker("沿用当前动作", state.clip)
	pose.item_selected.connect(func(index: int) -> void: state.clip = pose.get_item_metadata(index))
	field("状态姿势", pose)
	fields.add_child(state_check("叠加到待机、移动和动作上", state, "overlay"))
	fields.add_child(HSeparator.new())
	fields.add_child(heading("动作行为"))
	var options := GridContainer.new()
	options.columns = 2
	options.add_theme_constant_override("h_separation", 14)
	options.add_theme_constant_override("v_separation", 2)
	fields.add_child(options)
	options.add_child(state_check("禁止移动与漫游", state, "lock_movement"))
	options.add_child(state_check("禁止跳跃", state, "lock_jump"))
	options.add_child(state_check("允许特效快捷键", state, "allow_effects"))
	options.add_child(state_check("允许键盘与数位板互动", state, "allow_interaction"))
	var restricted := CheckBox.new()
	restricted.text = "限制可用动作"
	restricted.button_pressed = not state.disabled_actions.is_empty()
	fields.add_child(restricted)
	var choices := GridContainer.new()
	choices.columns = 2
	choices.add_theme_constant_override("h_separation", 12)
	choices.visible = restricted.button_pressed
	fields.add_child(choices)
	var action_buttons: Array[CheckBox] = []
	for clip in model.actions:
		var allowed := CheckBox.new()
		allowed.text = str(clip.name)
		allowed.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		allowed.tooltip_text = allowed.text
		allowed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		allowed.button_pressed = not clip.id in state.disabled_actions
		allowed.toggled.connect(func(value: bool) -> void:
			if value: state.disabled_actions.erase(clip.id)
			elif not clip.id in state.disabled_actions: state.disabled_actions.append(clip.id))
		choices.add_child(allowed)
		action_buttons.append(allowed)
	restricted.toggled.connect(func(value: bool) -> void:
		choices.visible = value
		if not value:
			state.disabled_actions.clear()
			for button in action_buttons: button.set_pressed_no_signal(true))
	fields.add_child(HSeparator.new())
	var header := HBoxContainer.new()
	fields.add_child(header)
	var caption := heading("动作替换")
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(caption)
	var add := icon_button("new", "添加动作替换")
	add.text = "添加替换"
	header.add_child(add)
	var mappings := VBoxContainer.new()
	fields.add_child(mappings)
	for action in state.variants:
		add_mapping(mappings, state, str(action), str(state.variants[action]))
	add.disabled = model.actions.size() < 2
	add.pressed.connect(func() -> void: add_mapping(mappings, state))

func add_mapping(parent: VBoxContainer, state: Dictionary, original: String = "", replacement: String = "") -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var source := action_picker("原动作", original)
	var target := action_picker("替换成", replacement)
	row.add_child(source)
	row.add_child(label("→"))
	row.add_child(target)
	var remove := icon_button("trash", "删除这条替换")
	row.add_child(remove)
	var current_key := [original]
	var changed := func(_index: int) -> void:
		var from := str(source.get_selected_metadata())
		var to := str(target.get_selected_metadata())
		if not from.is_empty() and from != current_key[0] and state.variants.has(from):
			show_error("这个原动作已经有一条替换。")
			select_action(source, str(current_key[0]))
			return
		show_error("")
		state.variants.erase(current_key[0])
		current_key[0] = ""
		if not from.is_empty() and not to.is_empty() and from != to:
			state.variants[from] = to
			current_key[0] = from
	source.item_selected.connect(changed)
	target.item_selected.connect(changed)
	remove.pressed.connect(func() -> void:
		state.variants.erase(current_key[0])
		row.queue_free())

func action_picker(empty_label: String, action_id: String) -> OptionButton:
	var picker := OptionButton.new()
	picker.custom_minimum_size.y = 32
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.fit_to_longest_item = false
	picker.add_item(empty_label)
	picker.set_item_metadata(0, "")
	for clip in model.actions:
		picker.add_item(str(clip.name))
		picker.set_item_metadata(picker.item_count - 1, clip.id)
	select_action(picker, action_id)
	return picker

func select_action(picker: OptionButton, action_id: String) -> void:
	picker.select(0)
	for i in range(1, picker.item_count):
		if picker.get_item_metadata(i) == action_id:
			picker.select(i)
			return

func field(text: String, value: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	fields.add_child(row)
	var caption := label(text)
	caption.custom_minimum_size.x = 76
	row.add_child(caption)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(value)

func icon_button(icon_id: String, hint: String) -> Button:
	var button := Button.new()
	button.icon = Icons.get_icon(icon_id, 16)
	button.tooltip_text = hint
	button.custom_minimum_size = Vector2(30, 30)
	return button

func label(text: String) -> Label:
	var result := Label.new()
	result.text = text
	return result

func heading(text: String) -> Label:
	var result := label(text)
	result.add_theme_font_override("font", ThemeKit.font(600))
	result.add_theme_font_size_override("font_size", 15)
	return result

func labeled_input(parent: HBoxContainer, title_text: String, control: Control, expand: bool = false) -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	if expand: column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	var caption := label(title_text)
	caption.add_theme_color_override("font_color", ThemeKit.DESKTOP_SECONDARY)
	column.add_child(caption)
	control.custom_minimum_size.y = 32
	column.add_child(control)

func state_check(text: String, state: Dictionary, key: String) -> CheckBox:
	var check := CheckBox.new()
	check.text = text
	check.button_pressed = bool(state[key])
	check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	check.toggled.connect(func(value: bool) -> void: state[key] = value)
	return check

func show_error(message: String) -> void:
	error.text = message
	error.visible = not message.is_empty()

func save() -> void:
	for state in states:
		state.name = str(state.name).strip_edges()
		if str(state.name).is_empty():
			show_error("请填写每个状态的名称。")
			return
		variants_cleanup(state)
	show_error(DesktopStates.key_error(states + DesktopStates.effects(model), model.bindings))
	if not error.text.is_empty(): return
	applied.emit(states.duplicate(true))
	hide()
	queue_free()

func variants_cleanup(state: Dictionary) -> void:
	if Character.find_action(model, state.clip).is_empty(): state.clip = ""
	for action in state.variants.keys():
		if Character.find_action(model, str(action)).is_empty() or Character.find_action(model, str(state.variants[action])).is_empty():
			state.variants.erase(action)
