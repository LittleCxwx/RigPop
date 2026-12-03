extends HBoxContainer

signal preset_changed

const Effects = preload("res://runtime/shared/pixel_effects.gd")
const Preview = preload("res://editor/effect_preview.gd")
const ScrubSpinBox = preload("res://editor/scrub_spin_box.gd")
const ThemeKit = preload("res://editor/theme.gd")

var cue: Dictionary
var canvas := Preview.new()
var fields := GridContainer.new()

func setup(model: Dictionary, textures: Dictionary, effect: Dictionary, clip: String = "idle", frame: float = 0.0) -> void:
	cue = effect
	add_theme_constant_override("separation", 14)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.setup(model, textures, cue, clip, frame)
	canvas.custom_minimum_size = Vector2(248, 265)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(canvas)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.x = 242
	add_child(scroll)
	fields.columns = 2
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_theme_constant_override("v_separation", 6)
	fields.add_theme_constant_override("h_separation", 8)
	scroll.add_child(fields)
	var style := choices("特效", Effects.NAMES, str(cue.preset))
	var placement := choices("位置", {"anchor": "跟随挂点", "fixed": "固定坐标"}, str(cue.get("placement", "anchor")))
	var part_names := {"": "角色原点"}
	for part in model.get("parts", []): part_names[part.id] = part.name
	var anchor := choices("挂点", part_names, str(cue.get("part", "")))
	anchor.disabled = cue.get("placement", "anchor") == "fixed"
	var coords: Array = cue.get("offset", [0, 0])
	var x := number("X / px", coords[0], -Effects.MAX_OFFSET, Effects.MAX_OFFSET, 1)
	var y := number("Y / px", coords[1], -Effects.MAX_OFFSET, Effects.MAX_OFFSET, 1)
	x.tooltip_text = "以选定挂点或角色原点为基准，向右为正。"
	y.tooltip_text = "以选定挂点或角色原点为基准，向下为正。"
	var pattern := choices("形态", Effects.PATTERNS, str(cue.get("pattern", "preset")))
	var size := number("大小", cue.get("size", 1.0), 0.5, 3.0, 0.05)
	var spread := number("扩散", cue.get("spread", 1.0), 0, 3, 0.05)
	var density := number("密度", cue.get("density", Effects.COUNTS.get(cue.preset, 1)), 1, Effects.MAX_COUNT, 1)
	var tint := ColorPickerButton.new()
	tint.custom_minimum_size.y = 28
	tint.color = Color.from_string(str(cue.get("color", "")), Color(Effects.COLORS.get(cue.preset, "ffffff")))
	field("颜色", tint)
	ThemeKit.style_color_picker(tint.get_picker())
	style.item_selected.connect(func(index: int) -> void:
		cue.preset = style.get_item_metadata(index)
		cue.name = Effects.NAMES[cue.preset]
		if not cue.has("density"): density.set_value_no_signal(Effects.COUNTS[cue.preset])
		if str(cue.get("color", "")).is_empty(): tint.color = Color(Effects.COLORS[cue.preset])
		canvas.refit()
		preset_changed.emit())
	placement.item_selected.connect(func(index: int) -> void:
		var transforms := canvas.pose_transforms
		var old := Effects.origin(cue, transforms, false)
		cue.placement = placement.get_item_metadata(index)
		anchor.disabled = cue.placement == "fixed"
		cue.offset = [0, 0]
		var adjusted := (old - Effects.origin(cue, transforms, false)).round().clamp(Vector2.ONE * -Effects.MAX_OFFSET, Vector2.ONE * Effects.MAX_OFFSET)
		apply_position(adjusted, x, y)
		canvas.refit())
	anchor.item_selected.connect(func(index: int) -> void:
		cue.part = anchor.get_item_metadata(index)
		canvas.refit())
	pattern.item_selected.connect(func(index: int) -> void:
		cue.pattern = pattern.get_item_metadata(index)
		canvas.refit())
	x.value_changed.connect(func(value: float) -> void:
		cue.offset = [value, y.value]
		canvas.refit())
	y.value_changed.connect(func(value: float) -> void:
		cue.offset = [x.value, value]
		canvas.refit())
	size.value_changed.connect(func(value: float) -> void:
		cue.size = value
		canvas.refit())
	spread.value_changed.connect(func(value: float) -> void:
		cue.spread = value
		canvas.refit())
	density.value_changed.connect(func(value: float) -> void:
		cue.density = int(value)
		canvas.refit())
	tint.color_changed.connect(func(value: Color) -> void: cue.color = value.to_html())
	canvas.moved.connect(func(point: Vector2) -> void: apply_position(point, x, y))

func apply_position(point: Vector2, x: SpinBox, y: SpinBox) -> void:
	cue.offset = [point.x, point.y]
	x.set_value_no_signal(point.x)
	y.set_value_no_signal(point.y)

func choices(title: String, entries: Dictionary, current: String) -> OptionButton:
	var picker := OptionButton.new()
	picker.fit_to_longest_item = false
	for id in entries:
		picker.add_item(entries[id])
		picker.set_item_metadata(picker.item_count - 1, id)
		if id == current: picker.select(picker.item_count - 1)
	field(title, picker)
	return picker

func number(title: String, value: float, lower: float, upper: float, step: float) -> SpinBox:
	var spin := ScrubSpinBox.new()
	spin.min_value = lower
	spin.max_value = upper
	spin.step = step
	spin.value = value
	field(title, spin)
	return spin

func field(title: String, value: Control) -> void:
	var label := Label.new()
	label.text = title
	label.custom_minimum_size.x = 59
	fields.add_child(label)
	value.custom_minimum_size.x = 132
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(value)
