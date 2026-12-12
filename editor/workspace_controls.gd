extends RefCounted

const ThemeKit = preload("res://editor/theme.gd")
const Icons = preload("res://editor/icons.gd")
const ScrubSpinBox = preload("res://editor/scrub_spin_box.gd")

var theme: Theme
var before_action: Callable

func _init(workspace_theme: Theme, flush_pending_field: Callable) -> void:
	theme = workspace_theme
	before_action = flush_pending_field

func label(text: String, font_size: int = 13, color: Color = ThemeKit.INK_2) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	resize_label(l)
	return l

## 开了省略号的 Label 最小宽度只有 1 px，改完文本必须同步最小宽度，
## 否则它会被容器压成一条竖线（顶栏文档名踩过这个坑）。

func resize_label(l: Label, cap: float = 240.0) -> void:
	var size: int = l.get_theme_font_size("font_size")
	if size <= 0: size = 13
	var f: Font = theme.default_font
	if l.has_theme_font_override("font") and l.get_theme_font("font") != null:
		f = l.get_theme_font("font")
	l.custom_minimum_size.x = minf(cap, f.get_string_size(
			l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 8)

func heading(parent: Node, text: String) -> Label:
	var l := label(text, 13, ThemeKit.INK)
	l.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_TITLE))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 0
	l.tooltip_text = text
	parent.add_child(l)
	return l

func button(parent: Node, text: String, callback: Callable, icon: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 30
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_LABEL))
	if not icon.is_empty():
		b.icon = Icons.get_icon(icon, 17)
	b.pressed.connect(func() -> void:
		before_action.call()
		callback.call())
	parent.add_child(b)
	return b

func tool_button(parent: Node, icon: String, tip: String, callback: Callable) -> Button:
	var b := button(parent, "", callback, icon)
	b.theme_type_variation = "ToolButton"
	b.custom_minimum_size = Vector2(28, 28)
	b.tooltip_text = tip
	return b

## 统一主操作与对话框确认键。

func primary_button(parent: Node, text: String, callback: Callable) -> Button:
	var b := button(parent, text, callback)
	style_primary(b)
	return b

## 把任意按钮改成实心主按钮的样子（对话框确认键复用同一套皮肤）。

func style_primary(b: Button) -> void:
	var ink_text := Color("f6f3fb")
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, ink_text)
	b.add_theme_stylebox_override("normal", ThemeKit.flat(ThemeKit.PRIMARY, 5, Color.TRANSPARENT, 13, 5))
	b.add_theme_stylebox_override("hover", ThemeKit.flat(ThemeKit.PRIMARY_HOVER, 5, Color.TRANSPARENT, 13, 5))
	b.add_theme_stylebox_override("pressed", ThemeKit.flat(ThemeKit.PRIMARY_DOWN, 5, Color.TRANSPARENT, 13, 5))
	b.add_theme_stylebox_override("disabled", ThemeKit.flat(ThemeKit.LINE_2, 3, Color.TRANSPARENT, 13, 5))

## 对话框与列表里的描边按钮：有明确边界，避免在纸色底上糊成一片。

func outline_button(parent: Node, text: String, callback: Callable, icon: String = "") -> Button:
	var b := button(parent, text, callback, icon)
	b.custom_minimum_size.y = 32
	style_outline(b)
	return b

## 把任意按钮改成描边按钮的样子。

func style_outline(b: Button) -> void:
	b.add_theme_stylebox_override("normal", ThemeKit.flat(ThemeKit.SURFACE, 3, ThemeKit.LINE, 11, 5))
	b.add_theme_stylebox_override("hover", ThemeKit.flat(ThemeKit.SURFACE, 3, ThemeKit.LINE_2, 11, 5))
	b.add_theme_stylebox_override("pressed", ThemeKit.flat(ThemeKit.PAPER_2, 3, ThemeKit.LINE_2, 11, 5))

## 侧栏里的"行为行"：左对齐、带图标，看起来像可点的列表项而不是按钮。

func action_row(parent: Node, text: String, icon: String, callback: Callable) -> Button:
	var b := button(parent, text, callback, icon)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 30
	return b

## 顶栏模式页签：无边框，选中态只留一条 1.5 号的底线。

func tab_button(parent: Node, text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 38)
	b.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_BODY))
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", ThemeKit.MUTED)
	b.add_theme_color_override("font_hover_color", ThemeKit.INK_2)
	b.add_theme_color_override("font_pressed_color", ThemeKit.INK)
	b.add_theme_color_override("font_hover_pressed_color", ThemeKit.INK)
	b.add_theme_stylebox_override("normal", tab_box(Color.TRANSPARENT))
	b.add_theme_stylebox_override("hover", tab_box(ThemeKit.LINE_2))
	b.add_theme_stylebox_override("pressed", tab_box(ThemeKit.HIGHLIGHT))
	b.add_theme_stylebox_override("hover_pressed", tab_box(ThemeKit.HIGHLIGHT))
	b.pressed.connect(func() -> void:
		before_action.call()
		callback.call())
	parent.add_child(b)
	return b

func tab_box(line: Color) -> StyleBoxFlat:
	var s := ThemeKit.flat(ThemeKit.SELECT if line == ThemeKit.HIGHLIGHT else Color.TRANSPARENT, 0, Color.TRANSPARENT, 8, 0)
	s.border_width_bottom = 2
	s.border_color = line
	return s

func expand(parent: Node) -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(c)
	return c

func gap(parent: Node, height: int = 10) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = height
	parent.add_child(c)
	return c

func margin(parent: Node, amount: int = 12) -> MarginContainer:
	return inset(parent, amount, amount, amount, amount)

func inset(parent: Node, left: int, right: int, top: int, bottom: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", left)
	m.add_theme_constant_override("margin_right", right)
	m.add_theme_constant_override("margin_top", top)
	m.add_theme_constant_override("margin_bottom", bottom)
	parent.add_child(m)
	return m

## 1 px 竖线，用来分组而不加边框。

func rule_v(height: int = 16) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(1, height)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", ThemeKit.flat(ThemeKit.LINE))
	return p

## 未保存小圆点：状态只用一个点表示，不写进标题。

func mark_dot(size: int = 5, color: Color = ThemeKit.SIGNAL) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(size, size)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", ThemeKit.flat(color, int(size / 2.0)))
	return p

func name_field(parent: Node, value: String, callback: Callable) -> void:
	var field := LineEdit.new()
	field.text = value
	field.custom_minimum_size.y = 28
	field.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_BODY))
	field.focus_exited.connect(func() -> void:
		var text := field.text.strip_edges()
		if not text.is_empty() and text != value: callback.call(text))
	field.text_submitted.connect(func(_text: String) -> void: field.release_focus())
	parent.add_child(field)

func number_field(parent: Node, title: String, value: float, minimum: float, maximum: float, step: float, callback: Callable) -> SpinBox:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var l := label(title, 13, ThemeKit.INK_2)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 0
	row.add_child(l)
	var spin := ScrubSpinBox.new()
	spin.live_scrub = false
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.value = value
	spin.custom_minimum_size = Vector2(96, 26)
	spin.get_line_edit().add_theme_font_override("font", ThemeKit.font(ThemeKit.W_BODY))
	spin.value_changed.connect(callback)
	row.add_child(spin)
	return spin

func check_field(parent: Node, title: String, value: bool, callback: Callable) -> CheckBox:
	var check := CheckBox.new()
	check.text = title
	check.button_pressed = value
	check.custom_minimum_size.y = 26
	check.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_BODY))
	check.toggled.connect(callback)
	parent.add_child(check)
	return check
