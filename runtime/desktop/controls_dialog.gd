extends ConfirmationDialog

signal applied(bindings: Array)

const Router = preload("res://core/input_router.gd")
const States = preload("res://core/desktop_states.gd")
const Icons = preload("res://editor/icons.gd")
const GESTURES := {"hold": "持续移动", "tap": "点按", "long": "长按", "double": "双击"}
const MOVEMENT := {"move_left": "向左移动", "move_right": "向右移动", "move_up": "向上移动", "move_down": "向下移动"}

var model: Dictionary
var bindings: Array
var commands: Dictionary
var rows := VBoxContainer.new()
var error := Label.new()

func setup(data: Dictionary) -> void:
	model = data
	bindings = model.bindings.duplicate(true)
	commands = MOVEMENT.duplicate()
	for clip in model.actions: commands[clip.id] = clip.name
	title = "桌宠按键控制"
	ok_button_text = "应用"
	cancel_button_text = "取消"
	dialog_hide_on_ok = false
	var content := VBoxContainer.new()
	add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var add := Button.new()
	add.icon = Icons.get_icon("new", 16)
	add.tooltip_text = "新增按键绑定"
	header.add_child(add)
	add.pressed.connect(func() -> void:
		bindings.append({"key": "", "gesture": "hold", "command": "move_left"})
		render())
	for text in ["按键", "触发方式", "动作"]:
		var caption := Label.new()
		caption.text = text
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(caption)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	scroll.add_child(rows)
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(error)
	canceled.connect(queue_free)
	confirmed.connect(save)
	render()

func render() -> void:
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	for binding in bindings:
		var row := HBoxContainer.new()
		rows.add_child(row)
		var key := LineEdit.new()
		key.text = binding.key
		key.placeholder_text = "键名"
		key.max_length = 24
		key.custom_minimum_size.x = 110
		key.text_changed.connect(func(value: String) -> void: binding.key = value)
		row.add_child(key)
		var gesture := picker(GESTURES, binding.gesture)
		row.add_child(gesture)
		gesture.item_selected.connect(func(i: int) -> void: binding.gesture = gesture.get_item_metadata(i))
		var command := picker(commands, binding.command)
		row.add_child(command)
		command.item_selected.connect(func(i: int) -> void:
			binding.command = command.get_item_metadata(i)
			binding.gesture = "hold" if binding.command in MOVEMENT else "tap"
			render.call_deferred())
		var remove := Button.new()
		remove.icon = Icons.get_icon("trash", 16)
		remove.tooltip_text = "删除绑定"
		remove.pressed.connect(func() -> void:
			bindings.erase(binding)
			render.call_deferred())
		row.add_child(remove)

func picker(items: Dictionary, value: String) -> OptionButton:
	var result := OptionButton.new()
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.fit_to_longest_item = false
	for id in items:
		result.add_item(items[id])
		result.set_item_metadata(result.item_count - 1, id)
		if id == value: result.select(result.item_count - 1)
	return result

func save() -> void:
	for binding in bindings:
		var name := str(binding.key).strip_edges()
		var code := OS.find_keycode_from_string(name)
		if code == KEY_ESCAPE or name in ["MouseLeft", "MouseRight", "MouseMiddle"]:
			error.text = "Esc 和鼠标按键用于桌宠窗口操作，请选择其他键。"
			return
		binding.key = OS.get_keycode_string(code) if code != KEY_NONE else name
		if not commands.has(binding.command):
			error.text = "请选择有效动作。"
			return
	error.text = Router.binding_error(bindings)
	if not error.text.is_empty(): return
	error.text = States.key_error(States.read(model) + States.effects(model), bindings)
	if not error.text.is_empty(): return
	applied.emit(bindings.duplicate(true))
	hide()
	queue_free()
