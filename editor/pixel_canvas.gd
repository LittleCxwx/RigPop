extends Control

const ThemeKit = preload("res://editor/theme.gd")
const SelectionShape = preload("res://editor/selection_shape.gd")
const PaintBoard = preload("res://editor/paint_board.gd")

signal stroke_started
signal stroke_finished
signal image_changed
signal color_picked(color: Color)
signal tool_shortcut(tool_name: String)
signal zoom_changed

var image: Image
var texture: ImageTexture
var tool := "pencil"
var color := Color("1d8569")
var brush_size := 1
var drawing := false
var changed := false
var last := Vector2i(-1, -1)
var zoom := 10.0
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
var board: PaintBoard
var overlay: Node2D
var board_document := 0
var board_layer := ""
var board_center := Vector2.ZERO
var board_rest_bounds := Rect2()
var auto_fit := true

func _ready() -> void:
	clip_contents = true
	mouse_default_cursor_shape = CURSOR_CROSS
	resized.connect(func() -> void:
		if board != null and auto_fit: fit_board()
		queue_redraw())

func set_image(img: Image, preserve_selection: bool = false) -> void:
	if not preserve_selection or img == null or image == null or img.get_size() != image.get_size():
		clear_selection()
		moving_selection = false
		move_source = null
		move_background = null
		move_delta = Vector2i.ZERO
	image = img
	if board == null: pan = Vector2.ZERO
	texture = ImageTexture.create_from_image(img) if img != null else null
	queue_redraw()

func set_board(document: int, model: Dictionary, textures: Dictionary, bounds: Rect2,
		action: String, frame: int, part: Dictionary, img: Image, keep_selection: bool) -> void:
	if board == null:
		board = PaintBoard.new()
		add_child(board)
		overlay = Node2D.new()
		add_child(overlay)
		overlay.draw.connect(draw_overlay.bind(overlay))
	var layer := str(part.get("id", ""))
	if image != img or layer != board_layer or document != board_document:
		set_image(img, keep_selection and layer == board_layer and document == board_document)
	board_layer = layer
	board.setup(model, textures, action, frame, part, img, bounds)
	var refit := document != board_document or (bounds != board_rest_bounds and auto_fit and pan.is_zero_approx())
	board_rest_bounds = bounds
	if document != board_document:
		board_document = document
	if refit and not drawing and not moving_selection: fit_board()
	queue_redraw()

func fit_board() -> void:
	if board == null: return
	auto_fit = true
	board_center = board.paint_bounds.get_center()
	pan = Vector2.ZERO
	var available := size - Vector2(36, 36)
	var extent := board.paint_bounds.size.max(Vector2.ONE)
	var fit := minf(available.x / extent.x, available.y / extent.y)
	zoom = clampf(floorf(fit) if fit >= 1.0 else fit, 0.01, 12.0)
	zoom_changed.emit()
	queue_redraw()

func board_origin() -> Vector2:
	return (size * 0.5 - board_center * zoom).floor() + pan

func zoom_at(point: Vector2, amount: int) -> void:
	var start := board_origin() if board != null else origin()
	var anchor := (point - start) / zoom
	if board != null and (zoom < 1.0 or (zoom == 1.0 and amount < 0)):
		zoom = clampf(zoom * (1.25 if amount > 0 else 0.8), 0.01, 1.0)
	else:
		zoom = clampf(zoom + amount, 1.0, 32.0)
	auto_fit = false
	start = board_origin() if board != null else origin()
	pan += point - start - anchor * zoom
	zoom_changed.emit()
	queue_redraw()

func layer_to_screen(point: Vector2) -> Vector2:
	if board == null: return origin() + point * zoom
	return board_origin() + board.layer_to_board(point) * zoom

func screen_to_layer(point: Vector2) -> Vector2:
	if board == null: return (point - origin()) / zoom
	return board.board_to_layer((point - board_origin()) / zoom)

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
	selection_shape.clear()
	var extent := Rect2i(Vector2i.ZERO, image.get_size())
	var shape := empty_selection()
	var dragged := polygon_bounds(polygon).size
	if dragged.x < 2.0 and dragged.y < 2.0:
		var point := screen_to_layer(screen_point)
		if point.is_finite() and extent.has_point(Vector2i(point.floor())):
			shape.set_pixelv(Vector2i(point.floor()), Color.WHITE)
	else:
		var start := board_origin() if board != null else origin()
		for i in polygon.size(): polygon[i] = (polygon[i] - start) / zoom
		var regions: Array[PackedVector2Array] = board.layer_selection(polygon) if board != null else [polygon]
		for region in regions:
			fill_lasso(shape, region, polygon_bounds(region), extent)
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

func polygon_bounds(polygon: PackedVector2Array) -> Rect2:
	var area := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon: area = area.expand(point)
	return area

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
	var point := screen_to_layer(position)
	if not point.is_finite(): return
	var delta := Vector2i((point - move_origin).round())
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
	if board != null:
		board.position = board_origin()
		board.scale = Vector2.ONE * zoom
		draw_checker(Rect2(board.position + board.paint_bounds.position * zoom, board.paint_bounds.size * zoom))
		overlay.queue_redraw()
		return
	if image == null: return
	var paper := Rect2(origin(), Vector2(image.get_size()) * zoom)
	draw_checker(paper)
	draw_texture_rect(texture, paper, false)
	draw_overlay(self)

func draw_checker(paper: Rect2) -> void:
	var start := paper.position
	var dimensions := Vector2i((paper.size / zoom).ceil())
	var cell := maxi(1, int(ceil(12.0 / zoom)))
	var first := Vector2i(((-start / zoom / cell).floor() * cell).max(Vector2.ZERO))
	var end := Vector2i((((size - start) / zoom / cell).ceil() * cell).min(Vector2(dimensions)))

	for y in range(first.y, end.y, cell):
		for x in range(first.x, end.x, cell):
			var checker_color := ThemeKit.CANVAS_CHECK if (x / cell + y / cell) % 2 == 0 else ThemeKit.CANVAS_LINE
			draw_rect(Rect2(start + Vector2(x, y) * zoom, Vector2(mini(cell, dimensions.x - x), mini(cell, dimensions.y - y)) * zoom), checker_color)

func draw_overlay(output: CanvasItem) -> void:
	if image == null: return
	var dimensions := Vector2(image.get_size())
	var warped := board != null and not board.triangles.is_empty()
	if zoom >= 8 and not warped:
		var grid_color := Color(1, 1, 1, 0.06)
		for x in image.get_width() + 1:
			output.draw_line(layer_to_screen(Vector2(x, 0)), layer_to_screen(Vector2(x, dimensions.y)), grid_color)
		for y in image.get_height() + 1:
			output.draw_line(layer_to_screen(Vector2(0, y)), layer_to_screen(Vector2(dimensions.x, y)), grid_color)

	var border := PackedVector2Array([Vector2.ZERO, Vector2(dimensions.x, 0), dimensions, Vector2(0, dimensions.y)])
	draw_layer_outline(output, border, Vector2.ZERO, false)
	for outline in selection_edges:
		draw_layer_outline(output, outline, move_delta, true)
	if selection_shape.active: draw_selection_edges(output, selection_shape.polygon())

func draw_layer_outline(output: CanvasItem, outline: PackedVector2Array, offset: Vector2, dashed: bool) -> void:
	var screen := PackedVector2Array()
	var warped := board != null and not board.triangles.is_empty()
	var extent := Vector2(image.get_size())
	for i in outline.size():
		var a := (outline[i] + offset).clamp(Vector2.ZERO, extent)
		var b := (outline[(i + 1) % outline.size()] + offset).clamp(Vector2.ZERO, extent)
		var steps := clampi(ceili(a.distance_to(b) / 4.0), 1, 128) if warped else 1
		for j in steps:
			var point := layer_to_screen(a.lerp(b, float(j) / steps))
			if point.is_finite(): screen.append(point)
	if screen.size() < 2: return
	if dashed:
		draw_selection_edges(output, screen)
	else:
		screen.append(screen[0])
		output.draw_polyline(screen, Color(ThemeKit.PAPER, 0.6))

func draw_selection_edges(output: CanvasItem, outline: PackedVector2Array) -> void:
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		output.draw_line(a, b, Color("221c39"), 2.5)
		output.draw_dashed_line(a, b, Color("ded2ff"), 1.2, 4.0)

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
	if image == null and board == null: return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed and not drawing: pan_button = MOUSE_BUTTON_MIDDLE
			elif not event.pressed and pan_button == MOUSE_BUTTON_MIDDLE: pan_button = 0
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if not drawing and not moving_selection and not selection_shape.active:
				zoom_at(event.position, 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed and pan_button == MOUSE_BUTTON_LEFT:
				pan_button = 0
				accept_event()
			elif event.pressed:
				if tool == "hand" or space_down or Input.is_physical_key_pressed(KEY_SPACE):
					pan_button = MOUSE_BUTTON_LEFT
					accept_event()
					return
				if image == null: return
				if tool in ["marquee", "lasso"]:
					selection_shape.start(event.position, tool == "lasso")
					selection_add = event.shift_pressed
					selection_subtract = event.alt_pressed
					queue_redraw()
					return
				var uv := screen_to_layer(event.position)
				if not uv.is_finite(): return
				var pos := Vector2i(uv.floor())
				if not inside(pos):
					return
				if tool == "move":
					if selection_mask != null and contains_selection(pos):
						moving_selection = true
						move_origin = uv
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
					paint_brush(pos)
				if changed: refresh()
			elif selection_shape.active:
				finish_selection(event.position)
			elif moving_selection:
				finish_selection_move()
			elif drawing:
				drawing = false
				if changed: stroke_finished.emit()
	if event is InputEventMouseMotion and pan_button:
		auto_fit = false
		pan += event.relative
		queue_redraw()
	elif event is InputEventMouseMotion and selection_shape.active:
		selection_shape.extend(event.position)
		queue_redraw()
	elif event is InputEventMouseMotion and moving_selection:
		move_selected_pixels(event.position)
	if event is InputEventMouseMotion and drawing and tool != "fill":
		var uv := screen_to_layer(event.position)
		if not uv.is_finite():
			last = Vector2i(-1, -1)
			return
		var pos := Vector2i(uv.floor())
		if event.shift_pressed:
			var delta := pos - stroke_start
			if straight_axis < 0 and delta != Vector2i.ZERO:
				straight_axis = 0 if absi(delta.x) >= absi(delta.y) else 1
			if straight_axis >= 0: pos[1 - straight_axis] = stroke_start[1 - straight_axis]
		if inside(pos):
			if not inside(last): last = pos
			var steps := maxi(absi(pos.x - last.x), absi(pos.y - last.y))
			for step in range(steps + 1):
				paint_brush(Vector2i(Vector2(last).lerp(Vector2(pos), float(step) / maxi(1, steps)).round()))
			last = pos
			if changed: refresh()
		else:
			last = Vector2i(-1, -1)

func inside(pos: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, image.get_size()).has_point(pos)

func paint_brush(pos: Vector2i) -> void:
	var start := pos - Vector2i.ONE * floori((brush_size - 1) * 0.5)
	var footprint := Rect2i(start, Vector2i.ONE * brush_size).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	for y in range(footprint.position.y, footprint.end.y):
		for x in range(footprint.position.x, footprint.end.x):
			paint(Vector2i(x, y))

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
