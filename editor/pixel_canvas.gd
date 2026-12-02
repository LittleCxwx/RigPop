extends Control

const ThemeKit = preload("res://editor/theme.gd")
const SelectionShape = preload("res://editor/selection_shape.gd")

signal stroke_started
signal stroke_finished
signal image_changed
signal color_picked(color: Color)
signal tool_shortcut(tool_name: String)

var image: Image
var texture: ImageTexture
var tool := "pencil"
var color := Color("1d8569")
var drawing := false
var changed := false
var last := Vector2i(-1, -1)
var zoom := 10
var pan := Vector2.ZERO
var pan_button := 0
var space_down := false
var stroke_start := Vector2i.ZERO
var straight_axis := -1
var selection_shape := SelectionShape.new()
var selection_add := false
var selection_subtract := false
var selection_mask: Image
var selection_edges: Array[PackedVector2Array] = []
var moving_selection := false
var move_origin := Vector2.ZERO
var move_delta := Vector2i.ZERO
var move_source: Image
var move_background: Image

func _ready() -> void:
	clip_contents = true
	mouse_default_cursor_shape = CURSOR_CROSS

func set_image(img: Image, preserve_selection: bool = false) -> void:
	if not preserve_selection or img == null or image == null or img.get_size() != image.get_size():
		clear_selection()
		moving_selection = false
		move_source = null
		move_background = null
		move_delta = Vector2i.ZERO
	image = img
	pan = Vector2.ZERO
	texture = ImageTexture.create_from_image(img) if img != null else null
	queue_redraw()

func set_tool(value: String) -> void:
	tool = value
	mouse_default_cursor_shape = CURSOR_DRAG if tool == "hand" else CURSOR_CROSS
	tool_shortcut.emit(tool)
	queue_redraw()

func clear_selection() -> void:
	selection_shape.clear()
	selection_mask = null
	selection_edges.clear()
	queue_redraw()

func contains_selection(pos: Vector2i) -> bool:
	return selection_mask == null or selection_mask.get_pixelv(pos).a > 0.0

func set_selection(mask: Image) -> void:
	if not mask.get_used_rect().has_area():
		clear_selection()
		return
	selection_mask = mask
	var bits := BitMap.new()
	bits.create_from_image_alpha(mask)
	selection_edges = bits.opaque_to_polygons(mask.get_used_rect(), 0.1)
	queue_redraw()

func empty_selection() -> Image:
	return Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_LA8)

func finish_selection(screen_point: Vector2) -> void:
	selection_shape.extend(screen_point)
	var polygon := selection_shape.polygon()
	var freehand := selection_shape.lasso
	selection_shape.clear()
	var offset := origin()
	var area := Rect2((polygon[0] - offset) / zoom, Vector2.ZERO)
	for i in polygon.size():
		polygon[i] = (polygon[i] - offset) / zoom
		area = area.expand(polygon[i])
	var extent := Rect2i(Vector2i.ZERO, image.get_size())
	var shape := empty_selection()
	if area.size.x * zoom < 2.0 and area.size.y * zoom < 2.0:
		var cell := Vector2i(((screen_point - offset) / zoom).floor())
		if extent.has_point(cell): shape.set_pixelv(cell, Color.WHITE)
	elif freehand:
		fill_lasso(shape, polygon, area, extent)
	else:
		var lo := Vector2i((area.position - Vector2(0.5, 0.5)).ceil())
		var hi := Vector2i((area.end - Vector2(0.5, 0.5)).ceil())
		shape.fill_rect(Rect2i(lo, hi - lo).intersection(extent), Color.WHITE)
	if not selection_add and not selection_subtract:
		set_selection(shape)
		return
	var result := empty_selection()
	var bounds := shape.get_used_rect()
	if selection_add and selection_subtract:
		if selection_mask != null: result.blit_rect_mask(selection_mask, shape, bounds, bounds.position)
	else:
		if selection_mask != null: result.copy_from(selection_mask)
		var source := shape if selection_add else empty_selection()
		result.blit_rect_mask(source, shape, bounds, bounds.position)
	set_selection(result)

func fill_lasso(mask: Image, polygon: PackedVector2Array, area: Rect2, extent: Rect2i) -> void:
	var first := clampi(ceili(area.position.y - 0.5), 0, extent.size.y)
	var last_row := clampi(ceili(area.end.y - 0.5), 0, extent.size.y)
	for y in range(first, last_row):
		var scan := y + 0.5
		var crossings := PackedFloat32Array()
		for i in polygon.size():
			var a := polygon[i]
			var b := polygon[(i + 1) % polygon.size()]
			if (a.y > scan) == (b.y > scan): continue
			crossings.append(lerpf(a.x, b.x, (scan - a.y) / (b.y - a.y)))
		crossings.sort()
		for i in range(0, crossings.size() - 1, 2):
			var left := clampi(ceili(crossings[i] - 0.5), 0, extent.size.x)
			var right := clampi(ceili(crossings[i + 1] - 0.5), 0, extent.size.x)
			if right > left: mask.fill_rect(Rect2i(left, y, right - left, 1), Color.WHITE)

func move_selected_pixels(position: Vector2) -> void:
	var delta := Vector2i(((position - move_origin) / zoom).round())
	if move_delta == delta: return
	move_delta = delta
	if move_source == null:
		stroke_started.emit()
		move_source = image.duplicate()
		move_background = image.duplicate()
		var bounds := selection_mask.get_used_rect()
		var transparent := Image.create_empty(image.get_width(), image.get_height(), false, image.get_format())
		move_background.blit_rect_mask(transparent, selection_mask, bounds, bounds.position)
	if move_delta == Vector2i.ZERO:
		image.copy_from(move_source)
	else:
		image.copy_from(move_background)
		var bounds := selection_mask.get_used_rect()
		image.blend_rect_mask(move_source, selection_mask, bounds, bounds.position + move_delta)
	refresh()

func finish_selection_move() -> void:
	if not moving_selection: return
	moving_selection = false
	if move_source == null: return
	var translated := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_LA8)
	var bounds := selection_mask.get_used_rect()
	translated.blit_rect(selection_mask, bounds, bounds.position + move_delta)
	set_selection(translated)
	move_source = null
	move_background = null
	move_delta = Vector2i.ZERO
	stroke_finished.emit()

func origin() -> Vector2:
	return ((size - Vector2(image.get_size()) * zoom) / 2).floor() + pan if image != null else Vector2.ZERO

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), ThemeKit.CANVAS)

	if image == null:
		return

	var start := origin()
	var cell := maxi(1, int(ceil(12.0 / zoom)))
	var first := Vector2i(((-start / zoom / cell).floor() * cell).max(Vector2.ZERO))
	var end := Vector2i((((size - start) / zoom / cell).ceil() * cell).min(Vector2(image.get_size())))

	for y in range(first.y, end.y, cell):
		for x in range(first.x, end.x, cell):
			var checker_color := ThemeKit.CANVAS_CHECK if (x / cell + y / cell) % 2 == 0 else ThemeKit.CANVAS_LINE
			draw_rect(Rect2(start + Vector2(x, y) * zoom, Vector2(mini(cell, image.get_width() - x), mini(cell, image.get_height() - y)) * zoom), checker_color)

	draw_texture_rect(texture, Rect2(start, Vector2(image.get_size()) * zoom), false)

	if zoom >= 8:
		var grid_color := Color(1, 1, 1, 0.06)
		for x in image.get_width() + 1:
			draw_line(start + Vector2(x * zoom, 0), start + Vector2(x * zoom, image.get_height() * zoom), grid_color, 1.0)
		for y in image.get_height() + 1:
			draw_line(start + Vector2(0, y * zoom), start + Vector2(image.get_width() * zoom, y * zoom), grid_color, 1.0)

	# 画布边界：一条纸色细线，说明"图到这里为止"，不再加彩色描边。
	draw_rect(Rect2(start, Vector2(image.get_size()) * zoom), Color(ThemeKit.PAPER, 0.6), false, 1.0)
	for outline in selection_edges:
		var screen := PackedVector2Array()
		for point in outline: screen.append(start + (point + Vector2(move_delta)) * zoom)
		draw_selection_edges(screen)
	if selection_shape.active: draw_selection_edges(selection_shape.polygon())

func draw_selection_edges(outline: PackedVector2Array) -> void:
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		draw_line(a, b, Color("221c39"), 2.5)
		draw_dashed_line(a, b, Color("ded2ff"), 1.2, 4.0)

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not is_visible_in_tree(): return
	if event.keycode == KEY_SPACE and not event.pressed: space_down = false
	var focus := get_viewport().gui_get_focus_owner()
	if get_viewport().gui_get_hovered_control() != self or focus is LineEdit or focus is TextEdit:
		return
	if event.pressed and not event.echo and event.ctrl_pressed and event.keycode == KEY_D:
		if moving_selection or drawing: return
		clear_selection()
		get_viewport().set_input_as_handled()
		return
	if event.ctrl_pressed or event.alt_pressed: return
	if event.keycode == KEY_SPACE:
		space_down = event.pressed
		mouse_default_cursor_shape = CURSOR_DRAG if space_down or pan_button or tool == "hand" else CURSOR_CROSS
		get_viewport().set_input_as_handled()
	elif event.pressed and not event.echo:
		var shortcut: String = {KEY_B: "pencil", KEY_E: "eraser", KEY_G: "fill", KEY_I: "picker",
			KEY_M: "marquee", KEY_L: "lasso", KEY_V: "move", KEY_H: "hand"}.get(event.keycode, "")
		if not shortcut.is_empty(): set_tool(shortcut)
		elif event.keycode == KEY_ESCAPE and selection_shape.active:
			selection_shape.clear()
			queue_redraw()
		else: return
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_WINDOW_FOCUS_OUT: return
	space_down = false
	pan_button = 0
	mouse_default_cursor_shape = CURSOR_DRAG if tool == "hand" else CURSOR_CROSS
	selection_shape.clear()
	finish_selection_move()
	if drawing:
		drawing = false
		if changed: stroke_finished.emit()

func _gui_input(event: InputEvent) -> void:
	if image == null:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed and not drawing: pan_button = MOUSE_BUTTON_MIDDLE
			elif not event.pressed and pan_button == MOUSE_BUTTON_MIDDLE: pan_button = 0
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var anchor: Vector2 = (event.position - origin()) / zoom
			zoom = clampi(zoom + (1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1), 1, 32)
			pan += event.position - origin() - anchor * zoom
			queue_redraw()
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed and pan_button == MOUSE_BUTTON_LEFT:
				pan_button = 0
				accept_event()
			elif event.pressed:
				if tool == "hand" or space_down or Input.is_physical_key_pressed(KEY_SPACE):
					pan_button = MOUSE_BUTTON_LEFT
					accept_event()
					return
				if tool in ["marquee", "lasso"]:
					selection_shape.start(event.position, tool == "lasso")
					selection_add = event.shift_pressed
					selection_subtract = event.alt_pressed
					queue_redraw()
					return
				var pos := Vector2i(((event.position - origin()) / zoom).floor())
				if not inside(pos):
					return
				if tool == "move":
					if selection_mask != null and contains_selection(pos):
						moving_selection = true
						move_origin = event.position
					return
				if tool == "picker" or event.alt_pressed:
					var picked := image.get_pixelv(pos)
					color = picked
					color_picked.emit(picked)
					return
				drawing = true
				changed = false
				last = pos
				stroke_start = pos
				straight_axis = -1
				if tool == "fill":
					flood(pos)
				else:
					paint(pos)
				if changed: refresh()
			elif selection_shape.active:
				finish_selection(event.position)
			elif moving_selection:
				finish_selection_move()
			elif drawing:
				drawing = false
				if changed: stroke_finished.emit()
	if event is InputEventMouseMotion and pan_button:
		pan += event.relative
		queue_redraw()
	elif event is InputEventMouseMotion and selection_shape.active:
		selection_shape.extend(event.position)
		queue_redraw()
	elif event is InputEventMouseMotion and moving_selection:
		move_selected_pixels(event.position)
	if event is InputEventMouseMotion and drawing and tool != "fill":
		var pos := Vector2i(((event.position - origin()) / zoom).floor())
		if event.shift_pressed:
			var delta := pos - stroke_start
			if straight_axis < 0 and delta != Vector2i.ZERO:
				straight_axis = 0 if absi(delta.x) >= absi(delta.y) else 1
			if straight_axis >= 0: pos[1 - straight_axis] = stroke_start[1 - straight_axis]
		if inside(pos):
			var steps := maxi(absi(pos.x - last.x), absi(pos.y - last.y))
			for step in range(steps + 1):
				paint(Vector2i(Vector2(last).lerp(Vector2(pos), float(step) / maxi(1, steps)).round()))
			last = pos
			if changed: refresh()

func inside(pos: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, image.get_size()).has_point(pos)

func paint(pos: Vector2i) -> void:
	if not contains_selection(pos): return
	var ink := Color.TRANSPARENT if tool == "eraser" else color
	if image.get_pixelv(pos) != ink:
		if not changed: stroke_started.emit()
		image.set_pixelv(pos, ink)
		changed = true

func flood(pos: Vector2i) -> void:
	if not contains_selection(pos): return
	var target := image.get_pixelv(pos)
	if target.is_equal_approx(color):
		return
	stroke_started.emit()
	var pending: Array[Vector2i] = [pos]
	while not pending.is_empty():
		var p: Vector2i = pending.pop_back()
		if not inside(p) or not contains_selection(p) or not image.get_pixelv(p).is_equal_approx(target):
			continue
		image.set_pixelv(p, color)
		for offset in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			pending.append(p + offset)
	changed = true

func refresh() -> void:
	texture.update(image)
	image_changed.emit()
	queue_redraw()
