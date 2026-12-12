extends RefCounted

const Icons = preload("res://editor/icons.gd")
const ScrubSpinBox = preload("res://editor/scrub_spin_box.gd")

# 编辑器面板、输入面与选中态。桌宠系统设置使用下方独立的桌面色板。
static var light := false
static var PAPER: Color:
	get: return Color("f7f8fa") if light else Color("292a2e")
static var PAPER_2: Color:
	get: return Color("e9ebf1") if light else Color("37383e")
static var SURFACE: Color:
	get: return Color("ffffff") if light else Color("202125")
static var INK: Color:
	get: return Color("1b2030") if light else Color("f5f5f8")
static var INK_2: Color:
	get: return Color("414657") if light else Icons.ICON_INK
static var MUTED: Color:
	get: return Color("61687b") if light else Icons.ICON_MUTED
static var FAINT: Color:
	get: return Color("9298a7") if light else Color("797c87")
static var LINE: Color:
	get: return Color("dfe2eb") if light else Color("3b3d44")
static var LINE_2: Color:
	get: return Color("b7bdcb") if light else Color("555762")
static var SELECT: Color:
	get: return Color("e6defa") if light else Color("494062")
static var HIGHLIGHT: Color:
	get: return Color("653eb8") if light else Color("c6adff")
const PRIMARY := Color("7851c6")
const PRIMARY_HOVER := Color("8860d5")
const PRIMARY_DOWN := Color("633eac")
static var SIGNAL: Color:
	get: return Color("b24322") if light else Color("ff9376")
static var SIGNAL_DEEP: Color:
	get: return Color("993919") if light else Color("ec8065")
static var WARNING: Color:
	get: return Color("955813") if light else Color("f6c778")

static var CANVAS: Color:
	get: return Color("c5cad4") if light else Color("18191c")
static var CANVAS_CHECK: Color:
	get: return Color("ccd1db") if light else Color("1d1e22")
static var CANVAS_LINE: Color:
	get: return Color("adb4c2") if light else Color("303136")
static var CANVAS_ANCHOR: Color:
	get: return Color("4a5061") if light else Color("9899a6")
const PAINT_BACKGROUND := Color("777777")
const PHYSICS_SECTION_COLORS := [Color("6ae0f1"), Color("ffbf73"), Color("e898ff"), Color("8ee1ab")]

const DESKTOP_BACKGROUND := Color("f3f3f3")
const DESKTOP_SURFACE := Color("ffffff")
const DESKTOP_TEXT := Color("1f1f1f")
const DESKTOP_SECONDARY := Color("505050")
const DESKTOP_BORDER := Color("dedede")
const DESKTOP_ACCENT := Color("005fb8")
const DESKTOP_SELECTION := Color("dcecff")

# --- 兼容旧命名 ---------------------------------------------------------
static var TEXT: Color:
	get: return INK_2
static var TEXT_SECONDARY: Color:
	get: return MUTED
static var ACCENT: Color:
	get: return SIGNAL
const ACCENT_HOVER := Color("c1573c")
static var ACCENT_PRESSED: Color:
	get: return SIGNAL_DEEP
static var BG_BASE: Color:
	get: return PAPER
static var BG_ELEVATED: Color:
	get: return SURFACE
static var BG_PANEL: Color:
	get: return PAPER
static var BG_CANVAS: Color:
	get: return CANVAS
static var BORDER_SUBTLE: Color:
	get: return LINE
static var BORDER_DEFAULT: Color:
	get: return LINE
static var BORDER_STRONG: Color:
	get: return LINE_2
static var BORDER_FOCUS: Color:
	get: return INK
static var SELECTION_BG: Color:
	get: return SELECT
static var HOVER_BG: Color:
	get: return PAPER_2
static var STATE_ERROR: Color:
	get: return SIGNAL
static var STATE_WARNING: Color:
	get: return WARNING
const STATE_SUCCESS := Color("88dcbb")

# 字重阶梯：正文与控件 500、标题 600、分区小标题 600 + 字距。
# 层级主要靠字号与颜色区分，字重只做两级，避免整屏都是粗体。
const W_BODY := 500
const W_LABEL := 500
const W_TITLE := 600

static var _fonts := {}

static func font(weight: int = W_BODY, spacing: int = 0) -> FontVariation:
	var key := weight * 100 + spacing
	if not _fonts.has(key):
		var f := FontVariation.new()
		f.base_font = load("res://assets/NotoSansSC-VF.ttf")
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): float(weight)}
		f.spacing_glyph = spacing
		_fonts[key] = f
	return _fonts[key]

# --- StyleBox 工厂 ------------------------------------------------------

static func flat(color: Color, radius: int = 3, border: Color = Color.TRANSPARENT,
		pad_h: float = 0, pad_v: float = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.anti_aliasing = true
	if border.a > 0.0:
		s.set_border_width_all(1)
		s.border_color = border
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	return s

## 兼容旧调用：`box(底色, 圆角, 边框, 内边距)`。
static func box(color: Color, radius: int = 3, border: Color = Color.TRANSPARENT, padding: int = 10) -> StyleBoxFlat:
	var s := flat(color, radius, border, padding, roundi(padding * 0.6))
	return s

static func colors() -> Array:
	return [PAPER, PAPER_2, SURFACE, INK, INK_2, MUTED, FAINT, LINE, LINE_2, SELECT, HIGHLIGHT, SIGNAL, SIGNAL_DEEP, WARNING, CANVAS, CANVAS_CHECK, CANVAS_LINE, CANVAS_ANCHOR]

static func make() -> Theme:
	var t := Theme.new()
	t.default_font = font(W_BODY)
	t.default_font_size = 13

	for type in ["Label", "Button", "LineEdit", "Tree", "ItemList", "SpinBox",
			"CheckBox", "OptionButton", "PopupMenu", "MenuButton", "LinkButton"]:
		t.set_color("font_color", type, INK_2)
	t.set_color("font_color", "Label", INK_2)

	# --- 按钮：默认无边框，悬停给一层薄底色 -----------------------------
	t.set_font("font", "Button", font(W_LABEL))
	t.set_font_size("font_size", "Button", 13)
	t.set_color("font_color", "Button", INK_2)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_focus_color", "Button", INK)
	t.set_color("font_hover_pressed_color", "Button", INK)
	t.set_color("font_disabled_color", "Button", FAINT)
	t.set_stylebox("normal", "Button", flat(Color.TRANSPARENT, 3, Color.TRANSPARENT, 10, 5))
	t.set_stylebox("hover", "Button", flat(PAPER_2, 3, Color.TRANSPARENT, 10, 5))
	t.set_stylebox("pressed", "Button", flat(SELECT, 3, Color.TRANSPARENT, 10, 5))
	t.set_stylebox("disabled", "Button", flat(Color.TRANSPARENT, 3, Color.TRANSPARENT, 10, 5))
	t.set_stylebox("hover_pressed", "Button", flat(SELECT, 3, LINE_2, 10, 5))
	t.set_stylebox("focus", "Button", flat(Color.TRANSPARENT, 4, HIGHLIGHT))
	t.set_type_variation("ToolButton", "Button")
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var fill := Color.TRANSPARENT
		if state == "hover": fill = PAPER_2
		if "pressed" in state: fill = SELECT
		t.set_stylebox(state, "ToolButton", flat(fill, 4, Color.TRANSPARENT, 4, 3))
	t.set_stylebox("slider", "HSlider", flat(SURFACE, 2, LINE_2, 2, 2))
	for state in ["grabber_area", "grabber_area_highlight"]:
		t.set_stylebox(state, "HSlider", flat(HIGHLIGHT, 2, Color.TRANSPARENT, 2, 2))
	t.set_icon("grabber", "HSlider", Icons.get_icon("dot", 15, HIGHLIGHT))
	t.set_icon("grabber_highlight", "HSlider", Icons.get_icon("dot", 15, INK))

	# --- 输入框 ---------------------------------------------------------
	for type in ["LineEdit", "OptionButton", "SpinBox"]:
		t.set_font("font", type, font(W_BODY))
		t.set_font_size("font_size", type, 13)
		t.set_color("font_color", type, INK)
		t.set_color("font_placeholder_color", type, MUTED)
		t.set_color("font_uneditable_color", type, MUTED)
		t.set_color("caret_color", type, INK)
		t.set_color("selection_color", type, SELECT)
		t.set_stylebox("normal", type, flat(SURFACE, 3, LINE, 8, 4))
		t.set_stylebox("focus", type, flat(Color.TRANSPARENT, 3, HIGHLIGHT, 8, 4))
		t.set_stylebox("read_only", type, flat(PAPER_2, 3, LINE, 8, 4))

	t.set_stylebox("hover", "OptionButton", flat(SURFACE, 3, LINE_2, 8, 4))
	t.set_stylebox("pressed", "OptionButton", flat(PAPER_2, 3, LINE_2, 8, 4))
	t.set_stylebox("disabled", "OptionButton", flat(PAPER_2, 3, LINE, 8, 4))
	t.set_color("font_focus_color", "OptionButton", INK)
	t.set_color("font_hover_color", "OptionButton", INK)
	t.set_color("font_pressed_color", "OptionButton", INK)
	t.set_icon("arrow", "OptionButton", Icons.chevron_down(MUTED))
	t.set_constant("arrow_margin", "OptionButton", 7)
	t.set_icon("updown", "SpinBox", Icons.updown())

	# --- 复选框 ---------------------------------------------------------
	t.set_icon("checked", "CheckBox", Icons.check_box(true))
	t.set_icon("unchecked", "CheckBox", Icons.check_box(false))
	t.set_icon("checked_disabled", "CheckBox", Icons.check_box(true, true))
	t.set_icon("unchecked_disabled", "CheckBox", Icons.check_box(false, true))
	t.set_constant("h_separation", "CheckBox", 8)
	t.set_color("font_color", "CheckBox", INK_2)
	t.set_stylebox("normal", "CheckBox", flat(Color.TRANSPARENT, 3, Color.TRANSPARENT, 0, 3))
	t.set_stylebox("hover", "CheckBox", flat(Color.TRANSPARENT, 3, Color.TRANSPARENT, 0, 3))
	t.set_stylebox("pressed", "CheckBox", flat(Color.TRANSPARENT, 3, Color.TRANSPARENT, 0, 3))

	# --- 面板 -----------------------------------------------------------
	t.set_stylebox("panel", "PanelContainer", flat(PAPER))
	t.set_stylebox("panel", "Panel", flat(PAPER))

	# --- 树（部件层级） -------------------------------------------------
	t.set_stylebox("bg", "Tree", flat(Color.TRANSPARENT))
	t.set_stylebox("panel", "Tree", flat(Color.TRANSPARENT))
	t.set_stylebox("focus", "Tree", flat(Color.TRANSPARENT))
	# 选中条不加内边距：否则文字会在选中瞬间横向跳动。
	t.set_stylebox("hovered", "Tree", flat(PAPER_2, 3))
	for state in ["hovered_selected", "hovered_selected_focus", "selected"]:
		t.set_stylebox(state, "Tree", flat(SELECT, 3))
	t.set_stylebox("selected_focus", "Tree", flat(SELECT, 3))
	t.set_color("font_color", "Tree", INK_2)
	t.set_color("font_selected_color", "Tree", INK)
	t.set_color("guide_color", "Tree", LINE)
	t.set_color("children_hl_line_color", "Tree", HIGHLIGHT)
	t.set_color("parent_hl_line_color", "Tree", HIGHLIGHT)
	t.set_icon("arrow", "Tree", Icons.get_icon("chevron_down", 12, MUTED))
	t.set_icon("arrow_collapsed", "Tree", Icons.get_icon("chevron_right", 12, MUTED))
	t.set_color("relationship_line_color", "Tree", LINE)
	t.set_color("drop_position_color", "Tree", SIGNAL)
	t.set_constant("v_separation", "Tree", 7)
	t.set_constant("h_separation", "Tree", 6)
	t.set_constant("item_margin", "Tree", 0)
	t.set_font("font", "Tree", font(W_BODY))
	t.set_font_size("font_size", "Tree", 13)

	# --- 滚动条：细、无轨道 ---------------------------------------------
	for type in ["VScrollBar", "HScrollBar"]:
		var scroll := flat(Color.TRANSPARENT, 0, Color.TRANSPARENT, 3, 3)
		t.set_stylebox("scroll", type, scroll)
		t.set_stylebox("grabber", type, flat(LINE_2, 3))
		t.set_stylebox("grabber_highlight", type, flat(FAINT, 3))
		t.set_stylebox("grabber_pressed", type, flat(MUTED, 3))
		t.set_constant("minimum_grab_thickness", type, 16)

	# --- 弹层 -----------------------------------------------------------
	t.set_stylebox("panel", "PopupPanel", flat(SURFACE, 4, LINE_2, 8, 8))
	# ColorPicker uses TabContainer styles for its RGB / HSV mode buttons.
	t.set_stylebox("tab_unselected", "TabContainer", flat(PAPER_2, 3, Color.TRANSPARENT, 10, 5))
	t.set_stylebox("tab_selected", "TabContainer", flat(SELECT, 3, LINE_2, 10, 5))
	t.set_stylebox("tab_hovered", "TabContainer", flat(PAPER_2, 3, LINE_2, 10, 5))
	t.set_stylebox("tab_disabled", "TabContainer", flat(PAPER, 3, Color.TRANSPARENT, 10, 5))
	t.set_stylebox("panel", "PopupMenu", flat(SURFACE, 4, LINE_2, 5, 5))
	t.set_stylebox("hover", "PopupMenu", flat(SELECT, 3, Color.TRANSPARENT, 6, 4))
	t.set_color("font_color", "PopupMenu", INK_2)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_color("font_separator_color", "PopupMenu", MUTED)
	t.set_stylebox("separator", "PopupMenu", flat(LINE, 0, Color.TRANSPARENT, 0.5, 0.5))
	t.set_constant("v_separation", "PopupMenu", 6)
	t.set_constant("item_start_padding", "PopupMenu", 8)
	t.set_constant("item_end_padding", "PopupMenu", 8)

	var chrome := flat(PAPER, 7, LINE_2)
	chrome.set_expand_margin_all(1)
	chrome.expand_margin_top = 38
	chrome.shadow_color = Color(0, 0, 0, 0.32)
	chrome.shadow_size = 14
	chrome.shadow_offset = Vector2(0, 6)
	t.set_stylebox("embedded_border", "Window", chrome)
	t.set_stylebox("embedded_unfocused_border", "Window", chrome)
	t.set_color("title_color", "Window", INK)
	t.set_font("title_font", "Window", font(W_TITLE))
	t.set_font_size("title_font_size", "Window", 14)
	t.set_constant("title_height", "Window", 38)
	t.set_constant("close_h_offset", "Window", 32)
	t.set_constant("close_v_offset", "Window", 27)
	t.set_icon("close", "Window", Icons.get_icon("close", 18, INK_2))
	t.set_icon("close_pressed", "Window", Icons.get_icon("close", 18, SIGNAL))
	t.set_stylebox("panel", "AcceptDialog", flat(PAPER, 0, Color.TRANSPARENT, 18, 14))
	for type in ["TextEdit", "ItemList"]:
		t.set_stylebox("normal" if type == "TextEdit" else "panel", type, flat(SURFACE, 4, LINE_2, 8, 6))
		t.set_stylebox("focus", type, flat(Color.TRANSPARENT, 4, HIGHLIGHT))
		t.set_color("font_color", type, INK)
		t.set_color("caret_color", type, INK)
		t.set_color("font_placeholder_color", type, MUTED)
		t.set_color("selection_color", type, SELECT)
	t.set_constant("margin_left", "AcceptDialog", 18)
	t.set_constant("margin_right", "AcceptDialog", 18)
	t.set_constant("margin_top", "AcceptDialog", 10)
	t.set_constant("margin_bottom", "AcceptDialog", 12)
	t.set_constant("buttons_separation", "AcceptDialog", 8)
	t.set_font("font", "AcceptDialog", font(W_BODY))
	t.set_font_size("font_size", "AcceptDialog", 13)
	t.set_color("font_color", "AcceptDialog", INK_2)

	t.set_stylebox("panel", "TooltipPanel", flat(SURFACE, 3, LINE_2, 7, 5))
	t.set_font("font", "TooltipLabel", font(W_BODY))
	t.set_font_size("font_size", "TooltipLabel", 12)
	t.set_color("font_color", "TooltipLabel", INK_2)

	# --- 分隔与间距 -----------------------------------------------------
	t.set_stylebox("separator", "HSeparator", flat(LINE, 0, Color.TRANSPARENT, 0.5, 0.5))
	t.set_constant("separation", "HSeparator", 1)
	t.set_stylebox("separator", "VSeparator", flat(LINE, 0, Color.TRANSPARENT, 0.5, 0.5))
	t.set_constant("separation", "VSeparator", 0)

	t.set_constant("separation", "HBoxContainer", 8)
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HFlowContainer", 6)

	return t

static func desktop_settings() -> Theme:
	var t := make()
	var foreground := DESKTOP_TEXT
	var muted := DESKTOP_SECONDARY
	var border := DESKTOP_BORDER
	var surface := DESKTOP_SURFACE
	var selection := DESKTOP_SELECTION
	var hover := Color("ebebeb")
	var pressed := Color("e3e3e3")
	var focus := flat(Color.TRANSPARENT, 4, DESKTOP_ACCENT)
	var frame := flat(surface, 4, Color("cccccc"), 10, 6)
	var ui_font := SystemFont.new()
	ui_font.font_names = PackedStringArray(["Segoe UI", "Microsoft YaHei UI"])
	ui_font.fallbacks = [font(400)]
	t.default_font = ui_font
	t.default_font_size = 14
	var window_frame := flat(DESKTOP_BACKGROUND, 6, Color("bdbdbd"))
	window_frame.set_expand_margin_all(1)
	window_frame.expand_margin_top = 32
	window_frame.shadow_color = Color(0.0, 0.0, 0.0, 0.15)
	window_frame.shadow_size = 8
	window_frame.shadow_offset = Vector2(0, 3)
	t.set_stylebox("embedded_border", "Window", window_frame)
	t.set_stylebox("embedded_unfocused_border", "Window", window_frame)
	t.set_color("title_color", "Window", foreground)
	t.set_constant("title_height", "Window", 32)
	t.set_constant("close_h_offset", "Window", 34)
	t.set_icon("close", "Window", Icons.get_icon("close", 20, foreground))
	t.set_icon("close_pressed", "Window", Icons.get_icon("close", 20, Color("a4262c")))
	for type in ["AcceptDialog", "Button", "CheckBox", "CheckButton", "Label", "LineEdit", "OptionButton", "TextEdit", "ItemList", "PopupMenu", "TooltipLabel"]:
		t.set_font("font", type, ui_font)
		t.set_font_size("font_size", type, 14)
		for state in ["font_color", "font_focus_color", "font_hover_color", "font_hovered_color", "font_pressed_color", "font_hover_pressed_color", "font_hovered_selected_color", "font_selected_color"]:
			t.set_color(state, type, foreground)
		t.set_color("font_disabled_color", type, muted)
		t.set_color("font_uneditable_color", type, muted)
		t.set_color("font_placeholder_color", type, muted)
	for type in ["LineEdit", "TextEdit"]:
		t.set_color("selection_color", type, selection)
		t.set_color("caret_color", type, foreground)
		t.set_stylebox("normal", type, frame)
		t.set_stylebox("focus", type, focus)
		t.set_stylebox("read_only", type, flat(DESKTOP_BACKGROUND, 4, border, 10, 6))
	for type in ["Button", "OptionButton", "CheckBox", "CheckButton"]:
		var check: bool = type in ["CheckBox", "CheckButton"]
		t.set_stylebox("normal", type, flat(Color.TRANSPARENT, 4, Color.TRANSPARENT, 3, 5) if check else frame)
		t.set_stylebox("hover", type, flat(hover, 4, Color.TRANSPARENT if check else border, 3 if check else 10, 6))
		t.set_stylebox("pressed", type, t.get_stylebox("normal", type) if check else flat(pressed, 4, border, 10, 6))
		t.set_stylebox("hover_pressed", type, t.get_stylebox("hover" if check else "pressed", type))
		t.set_stylebox("disabled", type, flat(DESKTOP_BACKGROUND, 4, Color.TRANSPARENT if check else border, 3 if check else 10, 6))
		t.set_stylebox("focus", type, focus)
	t.set_icon("arrow", "OptionButton", Icons.chevron_down(muted, 15))
	t.set_constant("arrow_margin", "OptionButton", 10)
	t.set_icon("checked", "CheckBox", Icons.check_box(true, false, true))
	t.set_icon("unchecked", "CheckBox", Icons.check_box(false, false, true))
	t.set_icon("checked_disabled", "CheckBox", Icons.check_box(true, true, true))
	t.set_icon("unchecked_disabled", "CheckBox", Icons.check_box(false, true, true))
	t.set_stylebox("panel", "ItemList", flat(surface, 6, border, 6, 5))
	t.set_stylebox("focus", "ItemList", flat(Color.TRANSPARENT, 6, border))
	t.set_stylebox("hovered", "ItemList", flat(hover, 4))
	for style in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		t.set_stylebox(style, "ItemList", flat(selection, 4))
	t.set_stylebox("cursor", "ItemList", focus)
	t.set_stylebox("cursor_unfocused", "ItemList", flat(Color.TRANSPARENT))
	t.set_constant("v_separation", "ItemList", 14)
	t.set_stylebox("panel", "PopupMenu", flat(surface, 6, border, 5, 5))
	t.set_stylebox("hover", "PopupMenu", flat(selection, 4))
	t.set_stylebox("separator", "PopupMenu", flat(border))
	t.set_color("font_accelerator_color", "PopupMenu", muted)
	t.set_color("font_separator_color", "PopupMenu", muted)
	t.set_stylebox("panel", "TooltipPanel", flat(surface, 4, border, 8, 6))
	t.set_stylebox("panel", "AcceptDialog", flat(DESKTOP_BACKGROUND, 0, Color.TRANSPARENT, 18, 14))
	t.set_stylebox("separator", "HSeparator", flat(border))
	t.set_stylebox("separator", "VSeparator", flat(border))
	for type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("grabber", type, flat(Color("c5c5c5"), 3))
		t.set_stylebox("grabber_highlight", type, flat(Color("a4a4a4"), 3))
		t.set_stylebox("grabber_pressed", type, flat(Color("878787"), 3))
	t.set_type_variation("DesktopApplyButton", "Button")
	var primary_colors := {"normal": DESKTOP_ACCENT, "hover": Color("0056a5"), "pressed": Color("004b91")}
	for state in primary_colors:
		var fill: Color = primary_colors[state]
		t.set_stylebox(state, "DesktopApplyButton", flat(fill, 4, fill, 14, 6))
	t.set_stylebox("focus", "DesktopApplyButton", flat(Color.TRANSPARENT, 4, Color("80b8ef")))
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(state, "DesktopApplyButton", DESKTOP_SURFACE)
	return t

static func make_separator() -> StyleBoxFlat:
	return flat(LINE)

static func style_color_picker(node: Node) -> void:
	if node is SpinBox and node.get_script() == null:
		node.set_script(ScrubSpinBox)
		node.enable_scrub()
	if node is Button:
		for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
			node.add_theme_color_override("icon_" + state + "_color", INK_2)
		node.add_theme_color_override("icon_disabled_color", FAINT)
	for child in node.get_children(true): style_color_picker(child)
