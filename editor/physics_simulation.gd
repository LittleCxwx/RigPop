extends ConfirmationDialog

signal applied(part: Dictionary)

const Bending = preload("res://core/accessory_glue.gd")
const ThemeKit = preload("res://editor/theme.gd")
const View = preload("res://runtime/shared/character_view.gd")
const ScrubSpinBox = preload("res://editor/scrub_spin_box.gd")
const SECTION_COLORS := ThemeKit.PHYSICS_SECTION_COLORS
const CHAIN_WIDTH := 158.0

var draft: Dictionary
var canvas := Control.new()
var art := Control.new()
var view := View.new()
var auto_swing := CheckBox.new()
var displacement := Vector2.ZERO
var grabbing := false
var grab_at := Vector2.ZERO
var grab_offset := Vector2.ZERO
var phase := 0.0
var amplitude := 18.0
var frequency := 0.8
var art_bounds := Rect2(-16, -24, 32, 48)
var offsets := PackedFloat32Array()

func setup(model: Dictionary, textures: Dictionary, part: Dictionary, action_id: String, frame: int) -> void:
	draft = part
	title = "物理模拟 · " + str(part.name)
	ok_button_text = "应用"
	cancel_button_text = "取消"
	dialog_hide_on_ok = false
	view.model = model
	view.textures = textures
	view.action_id = action_id
	view.frame = frame
	view.show_effects = false
	art_bounds = view.pixel_bounds(view.pose_transforms()).grow(3.0)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	add_child(content)
	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 12)
	content.add_child(toolbar)
	auto_swing.text = "自动摆动"
	auto_swing.button_pressed = true
	auto_swing.toggled.connect(func(active: bool) -> void:
		if active:
			phase = 0.0
			displacement = Vector2.ZERO)
	toolbar.add_child(auto_swing)
	var reset := Button.new()
	reset.text = "复位"
	reset.pressed.connect(reset_simulation)
	toolbar.add_child(reset)
	toolbar.add_child(caption("试摆幅度 / px"))
	toolbar.add_child(number(amplitude, 0.0, 80.0, 1.0, func(value: float) -> void: amplitude = value))
	toolbar.add_child(caption("频率 / Hz"))
	toolbar.add_child(number(frequency, 0.1, 3.0, 0.1, func(value: float) -> void: frequency = value))

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(body)
	canvas.custom_minimum_size = Vector2(335, 300)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.clip_contents = true
	canvas.mouse_default_cursor_shape = Control.CURSOR_DRAG
	canvas.tooltip_text = "按住左侧摆链区域拖动，可手动施加位移。"
	canvas.draw.connect(draw_chain)
	canvas.gui_input.connect(drive_chain)
	canvas.resized.connect(fit_art)
	body.add_child(canvas)

	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(art)
	art.add_child(view)
	var settings := ScrollContainer.new()
	settings.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	settings.custom_minimum_size.x = 306
	body.add_child(settings)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 10)
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings.add_child(fields)
	build_sections(fields)
	fields.add_child(HSeparator.new())
	fields.add_child(caption("部件物理", true))
	build_spring_fields(fields)

	confirmed.connect(func() -> void:
		applied.emit(draft)
		queue_free())
	canceled.connect(queue_free)

func build_sections(parent: VBoxContainer) -> void:
	var table := GridContainer.new()
	table.columns = 3
	table.add_theme_constant_override("h_separation", 8)
	table.add_theme_constant_override("v_separation", 5)
	parent.add_child(table)
	var header := caption("分段", true)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.add_child(header)
	table.add_child(caption("响应 / %", true))
	table.add_child(caption("限幅 / °", true))
	var sections: Array = draft.spring.sections
	for index in sections.size():
		var segment: Dictionary = sections[index]
		var label_text := "第 %d 段" % (index + 1)
		if index == 0: label_text += " · 根部"
		elif index == sections.size() - 1: label_text += " · 末端"
		var label := caption(label_text)
		var color: Color = SECTION_COLORS[index % SECTION_COLORS.size()]
		label.add_theme_color_override("font_color", ThemeKit.INK.lerp(color.darkened(0.55), 0.48))
		table.add_child(label)
		var response := number(float(segment.get("motion_weight", 1.0)) * 100.0, 0.0, 100.0, 1.0,
			func(value: float) -> void: set_parameter(segment, "motion_weight", value * 0.01, 1.0))
		response.tooltip_text = "该段相对于上游增加的物理偏转。"
		table.add_child(response)
		table.add_child(number(float(segment.get("motion_limit", 90.0)), 0.0, 90.0, 1.0,
			func(value: float) -> void: set_parameter(segment, "motion_limit", value, 90.0)))

func build_spring_fields(parent: VBoxContainer) -> void:
	var table := GridContainer.new()
	table.columns = 2
	table.add_theme_constant_override("v_separation", 5)
	parent.add_child(table)
	var spring: Dictionary = draft.spring
	for entry in [["整体力度 / %", "weight", 100.0, 0.0, 100.0, 0.01],
			["最大摆幅 / °", "limit", 28.0, 1.0, 90.0, 1.0],
			["刚度", "stiffness", 48.0, 8.0, 180.0, 1.0],
			["阻尼", "damping", 8.0, 1.0, 40.0, 1.0],
			["末端延迟 / %", "lag", 55.0, 0.0, 100.0, 0.01],
			["旋转响应 / %", "angular_weight", 100.0, 0.0, 100.0, 0.01]]:
		var name := caption(entry[0])
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		table.add_child(name)
		var key: String = entry[1]
		var scale: float = entry[5]
		var default: float = float(entry[2]) * scale
		var value := float(spring.get(key, default)) / scale
		table.add_child(number(value, entry[3], entry[4], 1.0,
			func(changed: float) -> void: set_parameter(spring, key, changed * scale, default)))

func set_parameter(settings: Dictionary, key: String, value: float, default: float) -> void:
	if is_equal_approx(value, default): settings.erase(key)
	else: settings[key] = value

func number(value: float, minimum: float, maximum: float, step: float, changed: Callable) -> SpinBox:
	var field := ScrubSpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = step
	field.value = value
	field.custom_minimum_size = Vector2(70, 28)
	field.value_changed.connect(changed)
	return field

func caption(value: String, strong: bool = false) -> Label:
	var label := Label.new()
	label.text = value
	if strong: label.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_TITLE))
	return label

func fit_art() -> void:
	art.position = Vector2(CHAIN_WIDTH + 1.0, 0)
	art.size = Vector2(maxf(0.0, canvas.size.x - art.position.x), canvas.size.y)
	var available := art.size - Vector2(34, 92)
	var scale := clampf(minf(available.x / art_bounds.size.x, available.y / art_bounds.size.y), 0.1, 7.0)
	if scale >= 1.0: scale = floorf(scale)
	view.scale = Vector2.ONE * scale
	view.position = (Vector2(art.size.x * 0.5, art.size.y * 0.53) - art_bounds.get_center() * scale).round()
	canvas.queue_redraw()

func reset_simulation() -> void:
	phase = 0.0
	displacement = Vector2.ZERO
	view.secondary.reset()
	offsets.clear()
	canvas.queue_redraw()

func _process(delta: float) -> void:
	if is_visible(): simulate(delta)

func simulate(delta: float) -> void:
	if auto_swing.button_pressed:
		phase = fposmod(phase + delta * frequency * TAU, TAU)
		displacement = Vector2(sin(phase) * amplitude, 0)
	elif not grabbing and not displacement.is_zero_approx():
		displacement = displacement.lerp(Vector2.ZERO, 1.0 - exp(-6.0 * delta))
	view.refresh_motion(delta, displacement)
	var sections: Array = draft.spring.sections
	var headings: PackedFloat32Array = view.secondary.chain_angles.get(draft.id, PackedFloat32Array())
	var swing := float(view.secondary.angles.get(draft.id, 0.0))
	offsets = Bending.section_motion(sections, headings, swing, sections.size())
	canvas.queue_redraw()

func drive_chain(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and event.position.x < CHAIN_WIDTH:
			grabbing = true
			grab_at = event.position
			grab_offset = displacement
			auto_swing.set_pressed_no_signal(false)
			canvas.accept_event()
		elif not event.pressed and grabbing:
			grabbing = false
			canvas.accept_event()
	elif event is InputEventMouseMotion and grabbing:
		displacement = (grab_offset + (event.position - grab_at) * 0.6).limit_length(120.0)
		canvas.accept_event()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT: grabbing = false

func draw_chain() -> void:
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), ThemeKit.CANVAS)
	canvas.draw_line(Vector2(CHAIN_WIDTH, 0), Vector2(CHAIN_WIDTH, canvas.size.y), ThemeKit.CANVAS_LINE)
	var font := ThemeKit.font()
	canvas.draw_string(font, Vector2(12, 24), "垂摆链", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ThemeKit.PAPER)
	canvas.draw_string(font, Vector2(CHAIN_WIDTH + 13.0, 24), "角色预览", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ThemeKit.PAPER)
	var length := maxf(1.0, canvas.size.y - 104.0)
	var root := Vector2(CHAIN_WIDTH * 0.5 + clampf(displacement.x * 0.85, -42.0, 42.0), 61.0)
	canvas.draw_dashed_line(Vector2(root.x, 66), Vector2(root.x, 66 + length), ThemeKit.CANVAS_ANCHOR, 1.0, 5.0)
	var point := root
	var heading := 0.0
	var previous := 0.0
	for index in draft.spring.sections.size():
		var section: Dictionary = draft.spring.sections[index]
		var end := float(section.end)
		var span := (end - previous) * length
		var angle := deg_to_rad(offsets[index]) if index < offsets.size() else 0.0
		var next := point + Vector2.DOWN.rotated((heading + angle) * 0.5) * span
		var color: Color = SECTION_COLORS[index % SECTION_COLORS.size()]
		canvas.draw_line(point, next, color, 3.0, true)
		canvas.draw_circle(point, 4.5, ThemeKit.CANVAS)
		canvas.draw_arc(point, 4.0, 0.0, TAU, 16, color, 1.5, true)
		point = next
		heading = angle
		previous = end
	canvas.draw_circle(point, 3.8, ThemeKit.PAPER, true, -1.0, true)
	canvas.draw_line(root - Vector2(11, 6), root + Vector2(11, -6), ThemeKit.CANVAS_ANCHOR, 2.0, true)
