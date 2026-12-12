extends ConfirmationDialog

const Kit = preload("res://editor/theme.gd")
const Character = preload("res://core/character.gd")

var app: Control
var part_id := ""
var content := TextEdit.new()
var kind := OptionButton.new()
var alignment := OptionButton.new()
var font_size := SpinBox.new()
var weight := CheckBox.new()
var ink := ColorPickerButton.new()
var fill := ColorPickerButton.new()
var scope := OptionButton.new()
var start := SpinBox.new()
var finish := SpinBox.new()
var preview := SubViewport.new()
var artwork := Node2D.new()
var display := TextureRect.new()
var message := Label.new()
var lines := PackedStringArray()
var font: Font
var padding := 0
var line_height := 0
var body_size := Vector2i.ZERO
var busy := false
var overwrite_confirmed := false

func setup(editor: Control, part: Dictionary) -> void:
	app = editor
	part_id = part.get("id", "")
	var data: Dictionary = part.get("text_layer", {})
	title = "新建文字图层" if part_id.is_empty() else "编辑文字图层"
	ok_button_text = "创建图层" if part_id.is_empty() else "应用"
	cancel_button_text = "取消"
	dialog_hide_on_ok = false
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 420
	col.add_theme_constant_override("separation", 10)
	add_child(col)
	preview.transparent_bg = true
	preview.disable_3d = true
	preview.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(preview)
	preview.add_child(artwork)
	artwork.draw.connect(draw_text)
	var background := PanelContainer.new()
	background.add_theme_stylebox_override("panel", Kit.flat(Color("545766"), 5, Color.TRANSPARENT, 12, 12))
	col.add_child(background)
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.custom_minimum_size.y = 106
	background.add_child(display)
	content.text = str(data.get("text", "你好！"))
	content.custom_minimum_size.y = 76
	content.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	content.placeholder_text = "输入文字"
	content.text_changed.connect(refresh)
	col.add_child(content)
	var style := HBoxContainer.new()
	col.add_child(style)
	for entry in ["纯文字", "对话气泡", "思考气泡"]: kind.add_item(entry)
	kind.select(clampi(int(data.get("kind", 1)), 0, 2))
	kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style.add_child(kind)
	for entry in ["左对齐", "居中", "右对齐"]: alignment.add_item(entry)
	alignment.select(clampi(int(data.get("alignment", 1)), 0, 2))
	style.add_child(alignment)
	font_size.min_value = 8
	font_size.max_value = 128
	font_size.value = data.get("size", 14)
	font_size.suffix = "px"
	font_size.tooltip_text = "字号"
	style.add_child(font_size)
	weight.text = "粗体"
	weight.button_pressed = data.get("bold", false) == true
	style.add_child(weight)
	var colors := HBoxContainer.new()
	col.add_child(colors)
	for picker in [ink, fill]:
		var primary: bool = picker == ink
		colors.add_child(app.controls.label("文字" if primary else "气泡"))
		picker.custom_minimum_size.y = 30
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.color = Color.from_string(str(data.get("ink" if primary else "fill", "252635" if primary else "fffaf1")), Color.WHITE)
		colors.add_child(picker)
		Kit.style_color_picker(picker.get_picker())
		picker.color_changed.connect(func(_c: Color) -> void: refresh())
	for choice in [kind, alignment, scope]:
		choice.item_selected.connect(func(_i: int) -> void: refresh())
	weight.toggled.connect(func(_on: bool) -> void: refresh())
	font_size.value_changed.connect(func(_v: float) -> void: refresh())
	var range_row := HBoxContainer.new()
	col.add_child(range_row)
	range_row.visible = part_id.is_empty()
	for entry in ["全部动作", "仅当前动作", "当前动作的帧段"]: scope.add_item(entry)
	scope.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	range_row.add_child(scope)
	var count := int(app.timeline.clip.get("frames", 1))
	for field in [start, finish]:
		field.min_value = 1
		field.max_value = count
		field.prefix = "从" if field == start else "至"
		field.suffix = "帧"
		field.value = app.frame + 1 if field == start else count
		field.value_changed.connect(func(_v: float) -> void: refresh())
		range_row.add_child(field)
	col.add_child(message)
	message.add_theme_color_override("font_color", Kit.MUTED)
	confirmed.connect(submit)
	canceled.connect(queue_free)
	refresh()

func refresh() -> void:
	fill.disabled = kind.selected == 0
	start.visible = scope.selected == 2
	finish.visible = start.visible
	var px := int(font_size.value)
	font = Kit.font(700 if weight.button_pressed else 500)
	lines = content.text.split("\n")
	padding = 2 if kind.selected == 0 else maxi(4, ceili(px * 0.45))
	line_height = ceili(font.get_height(px))
	var width := 0
	for line in lines:
		width = maxi(width, ceili(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x))
	body_size = Vector2i(width, line_height * lines.size()) + Vector2i.ONE * (padding * 2)
	var extent := body_size + Vector2i(0, padding * (2 if kind.selected == 2 else 1) if kind.selected else 0)
	var problem := ""
	if content.text.strip_edges().is_empty(): problem = "请输入文字"
	elif extent.x > 2048 or extent.y > 2048: problem = "文字超过 2048 px，请换行或减小字号"
	elif start.visible and start.value > finish.value: problem = "起始帧不能大于结束帧"
	message.text = problem if not problem.is_empty() else "%d × %d px" % [extent.x, extent.y]
	display.visible = problem.is_empty()
	get_ok_button().disabled = busy or not problem.is_empty()
	if not problem.is_empty(): return
	preview.size = extent
	display.texture = preview.get_texture()
	artwork.queue_redraw()
	preview.render_target_update_mode = SubViewport.UPDATE_ONCE

func draw_text() -> void:
	if font == null: return
	if kind.selected:
		var bg := Kit.flat(fill.color, padding, Color("262635"), 1, 1)
		artwork.draw_style_box(bg, Rect2(Vector2.ZERO, body_size))
		var base := Vector2(body_size.x * 0.5, body_size.y - 2)
		if kind.selected == 1:
			var tail := PackedVector2Array([base - Vector2(padding, 0), base + Vector2(padding, 0), base + Vector2(-padding * 0.5, padding + 1)])
			artwork.draw_colored_polygon(tail, fill.color)
			artwork.draw_polyline(PackedVector2Array([tail[0], tail[2], tail[1]]), Color("262635"), 1)
		else:
			for i in 2:
				var center := base + Vector2(i * padding, 2 + padding * (0.55 + i))
				var radius := padding * (0.46 if i == 0 else 0.3)
				artwork.draw_circle(center, radius, Color("262635"))
				artwork.draw_circle(center, radius - 1, fill.color)
	for i in lines.size():
		var origin := Vector2(padding, padding + font.get_ascent(int(font_size.value)) + i * line_height)
		artwork.draw_string(font, origin, lines[i], alignment.selected, body_size.x - padding * 2, int(font_size.value), ink.color)

func submit() -> void:
	if busy: return
	if not part_id.is_empty() and not overwrite_confirmed:
		var part := Character.find_part(app.doc.model, part_id)
		var original: Image = app.doc.images.get(part.get("asset", ""))
		if original == null: return
		if hash(original.get_data()) != int(part.get("text_layer", {}).get("pixel_hash", -1)):
			var warning := ConfirmationDialog.new()
			warning.title = "替换文字底图"
			warning.dialog_text = "底图已修改或来源不明，重新排版将替换底图。"
			warning.ok_button_text = "替换底图"
			warning.cancel_button_text = "返回编辑"
			warning.confirmed.connect(func() -> void:
				overwrite_confirmed = true
				warning.queue_free()
				submit.call_deferred())
			warning.canceled.connect(warning.queue_free)
			add_child(warning)
			warning.popup_centered()
			return
	font_size.apply()
	start.apply()
	finish.apply()
	refresh()
	if get_ok_button().disabled: return
	busy = true
	get_ok_button().disabled = true
	await RenderingServer.frame_post_draw
	if not is_inside_tree() or not visible: return
	var image := preview.get_texture().get_image()
	if image == null or not image.get_used_rect().has_area():
		message.text = "未生成可见内容，请检查颜色与透明度"
		busy = false
		get_ok_button().disabled = false
		return
	image.convert(Image.FORMAT_RGBA8)
	# 透明视口使用预乘颜色，工程 PNG 存储直通透明度。
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			if c.a > 0 and c.a < 1: image.set_pixel(x, y, Color(c.r / c.a, c.g / c.a, c.b / c.a, c.a))
	var data := {"text": content.text, "size": int(font_size.value), "kind": kind.selected, "bold": weight.button_pressed,
		"alignment": alignment.selected, "ink": ink.color.to_html(), "fill": fill.color.to_html()}
	apply_art(image, data)
	hide()
	queue_free()

func apply_art(image: Image, data: Dictionary) -> void:
	var part := Character.find_part(app.doc.model, part_id)
	var fresh := part_id.is_empty()
	if not fresh and (part.is_empty() or part.get("locked", false)): return
	var anchor := Vector2(image.get_width() / 2, image.get_height())
	if fresh:
		var bounds: Rect2 = app.stage.bounds
		var pos := Vector2(bounds.get_center().x, bounds.position.y - 2).round() if bounds.has_area() else Vector2.ZERO
		part = Character.part(Character.uid("text"), "文字 · " + str(data.text).split("\n")[0].left(12), "", [pos.x, pos.y], [anchor.x, anchor.y], 0)
	app.edit("创建文字" if fresh else "编辑文字", func() -> void:
		if fresh:
			app.doc.model.parts.append(part)
			app.place_layer(part, {})
			if scope.selected > 0:
				for clip in app.doc.model.actions:
					if clip.id != app.action_id:
						Character.set_key(clip, part.id, 0, {"visible": false})
					elif scope.selected == 2:
						if start.value > 1: Character.set_key(clip, part.id, 0, {"visible": false})
						Character.set_key(clip, part.id, int(start.value) - 1, {"visible": true})
						if finish.value < clip.frames: Character.set_key(clip, part.id, int(finish.value), {"visible": false})
		else:
			var prior: Image = app.doc.images[part.asset]
			var delta := anchor - Vector2(prior.get_width() / 2, prior.get_height())
			part.pivot = [part.pivot[0] + delta.x, part.pivot[1] + delta.y]
		data.pixel_hash = hash(image.get_data())
		part.text_layer = data
		app.doc.images[part.asset] = image
		app.doc.textures[part.asset] = ImageTexture.create_from_image(image))
	if fresh and scope.selected == 2: app.seek(int(start.value) - 1)
	app.select_part(part.id)
	app.notify("文字图层已更新 · 可移动、编辑文字或添加关键帧")
