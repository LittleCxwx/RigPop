extends Control

const ThemeKit = preload("res://editor/theme.gd")
const SelectionShape = preload("res://editor/selection_shape.gd")
const PaintBoard = preload("res://editor/paint_board.gd")
const BrushTips = preload("res://editor/brush_tips.gd")
const CharacterView = preload("res://runtime/shared/character_view.gd")
const PixelTransform = preload("res://editor/pixel_transform.gd")
const Icons = preload("res://editor/icons.gd")

const BOARD_CHECKER_BASE := 8
const BOARD_CHECKER_MIN_VISIBLE_SIZE := 28.0

signal stroke_started
signal stroke_finished
signal image_changed
signal color_picked
signal brush_size_changed
signal tool_shortcut(tool_name: String)
signal zoom_changed
signal layer_move_started
signal layer_moved(offset: Vector2)
signal layer_move_finished
signal reference_scaled(width: float)
signal transform_changed
signal transform_applied(result: Dictionary)
signal transform_rejected

var image: Image
var texture: ImageTexture
var tool := "pencil"
var color := Color("1d8569")
var secondary_color := Color.WHITE
var brush_tip := "pixel"
var brush_size := 1
var smoothing := 0
var smudge_size := 9
var smudge_strength := 0.65
var mask_paint := false
var mask_primary := Color.BLACK
var mask_secondary := Color.WHITE
var shape_kind := 0
var shape_width := 1
var shape_end := Vector2i.ZERO
var paint_button := 0
var sample_all := true
var source_images := {}
var sampling_button := 0
var sampling_before := Color.WHITE
var sampling_point := Vector2.INF
var cursor_icon := ""
var free_transform: PixelTransform
var transform_can_expand := true
var symmetry_enabled := false
var symmetry_guides := true
var symmetry_axes := 1
var symmetry_angle := 90.0
var symmetry_center := Vector2.INF
var symmetry_radius := 0.0
var stroke_ink := Color.TRANSPARENT
var target_point := Vector2.INF
var filter_point := Vector2.INF
var stroke_pointer := Vector2.ZERO
var stroke_mapping_lost := false
var brush_angle := -0.72
var pen_pressure := 1.0
var pixel_perfect := false
var clean_stroke := false
var corner_points: Array[Vector2i] = []
var corner_previous := {}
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
var moving_layer := false
var layer_move_changed := false
var layer_move_origin := Vector2.ZERO
var layer_move_offset := Vector2.ZERO
var move_origin := Vector2.ZERO
var move_delta := Vector2i.ZERO
var move_source: Image
var move_background: Image
var board: PaintBoard
var reference_display: Node2D
var reference_rows: Array = []
var reference_art: Dictionary = {}
var active_reference: Dictionary = {}
var resize_reference_from := Vector2.ZERO
var ghosts: Array[Node2D] = []
var onion := false
var onion_previous := true
var onion_next := false
var onion_opacity := 0.35
var overlay: Node2D
var board_document := 0
var board_layer := ""
var board_center := Vector2.ZERO
var board_rest_bounds := Rect2()
var board_background := ThemeKit.PAINT_BACKGROUND:
	set(value):
		board_background = Color(value, 1.0)
		queue_redraw()
var auto_fit := true

func _ready() -> void:
	clip_contents = true
	mouse_default_cursor_shape = CURSOR_CROSS
	set_process(false)
	mouse_exited.connect(reset_cursor)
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
		reference_display = Node2D.new()
		reference_display.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(reference_display)
		reference_display.draw.connect(draw_references)
		for i in 2:
			var ghost := CharacterView.new()
			ghost.show_effects = false
			ghost.modulate = Color.WHITE
			ghost.hide()
			add_child(ghost)
			ghosts.append(ghost)
		board = PaintBoard.new()
		add_child(board)
		overlay = Node2D.new()
		add_child(overlay)
		overlay.draw.connect(draw_overlay.bind(overlay))
	var layer := str(part.get("id", ""))
	if image != img or layer != board_layer or document != board_document:
		cancel_transform()
		set_image(img, keep_selection and layer == board_layer and document == board_document)
	if board.action_id != action or board.frame != frame: cancel_transform()
	board_layer = layer
	board.setup(model, textures, action, frame, part, img, bounds)
	var refit := document != board_document or (bounds != board_rest_bounds and auto_fit and pan.is_zero_approx())
	board_rest_bounds = bounds
	if document != board_document:
		board_document = document
	if refit and not drawing and not moving_selection and not moving_layer: fit_board()
	queue_redraw()

func set_references(rows: Array, assets: Dictionary, current: Dictionary) -> void:
	reference_rows = rows
	reference_art = assets
	active_reference = current
	queue_redraw()

func reference_rect(row: Dictionary) -> Rect2:
	var texture: Texture2D = reference_art.get(row.asset, {}).get("texture")
	if texture == null: return Rect2()
	var width := float(row.width) * zoom
	var position := board_origin() + Vector2(float(row.position[0]), float(row.position[1])) * zoom
	return Rect2(position, Vector2(width, width * texture.get_height() / texture.get_width()))

func draw_references() -> void:
	for row in reference_rows:
		if not row.visible: continue
		var texture: Texture2D = reference_art.get(row.asset, {}).get("texture")
		if texture != null:
			reference_display.draw_texture_rect(texture, reference_rect(row), false, Color(Color.WHITE, row.opacity))

func update_onion(playing: bool) -> void:
	if board == null: return
	var clip := board.Character.find_action(board.model, board.action_id)
	for i in ghosts.size():
		var ghost: CharacterView = ghosts[i]
		var adjacent := int(board.frame) + (-1 if i == 0 else 1)
		ghost.visible = onion and not playing and (onion_previous if i == 0 else onion_next) \
			and adjacent >= 0 and adjacent < int(clip.get("frames", 0))
		if not ghost.visible: continue
		ghost.model = board.model
		ghost.textures = board.textures
		ghost.action_id = board.action_id
		ghost.frame = adjacent
		ghost.modulate = Color(Color("ffc1ab") if i == 0 else Color("a9dfff"), onion_opacity)
		ghost.queue_redraw()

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
	cancel_transform()
	if value != tool and drawing:
		if tool == "shape": commit_shape()
		finish_stroke()
	tool = value
	mouse_default_cursor_shape = CURSOR_DRAG if tool == "hand" else CURSOR_CROSS
	tool_shortcut.emit(tool)
	queue_redraw()

func active_brush_size() -> int:
	return smudge_size if tool == "smudge" else brush_size

func set_active_brush_size(value: int) -> void:
	if tool == "smudge": smudge_size = value
	else: brush_size = value

func get_paint_color(primary: bool) -> Color:
	if mask_paint: return mask_primary if primary else mask_secondary
	return color if primary else secondary_color

func set_paint_color(primary: bool, value: Color) -> void:
	if mask_paint:
		var gray := value.get_luminance()
		if primary: mask_primary = Color(gray, gray, gray)
		else: mask_secondary = Color(gray, gray, gray)
	elif primary: color = value
	else: secondary_color = value

func change_color_pair(reset: bool) -> void:
	var first := get_paint_color(true)
	set_paint_color(true, Color.BLACK if reset else get_paint_color(false))
	set_paint_color(false, Color.WHITE if reset else first)
	color_picked.emit()
	queue_redraw()

func clear_selection() -> void:
	selection_shape.clear()
	selection_mask = null
	selection_edges.clear()
	queue_redraw()

func contains_selection(pos: Vector2i) -> bool:
	return selection_mask == null or selection_mask.get_pixelv(pos).a > 0.0

func set_selection(mask: Image) -> void:
	var bounds := mask.get_used_rect()
	if not bounds.has_area():
		clear_selection()
		return
	selection_mask = mask
	var bits := BitMap.new()
	bits.create_from_image_alpha(mask)
	selection_edges = bits.opaque_to_polygons(bounds, 0.1)
	for i in selection_edges.size():
		var contour := selection_edges[i]
		for j in contour.size(): contour[j] += Vector2(bounds.position)
		selection_edges[i] = contour
	queue_redraw()

func empty_selection() -> Image:
	return Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_LA8)

func select_opaque() -> void:
	if image == null: return
	cancel_transform()
	var mask := image.duplicate() as Image
	mask.convert(Image.FORMAT_LA8)
	set_selection(mask)

func start_transform() -> void:
	if image == null or drawing or moving_selection or moving_layer or free_transform != null: return
	var candidate := PixelTransform.new()
	if not candidate.setup(image, selection_mask):
		transform_rejected.emit()
		return
	free_transform = candidate
	if board != null and not mask_paint:
		board.transform_layer = board_layer
		board.transform_background = candidate.background_texture
		board.queue_redraw()
	transform_changed.emit()
	queue_redraw()

func cancel_transform() -> void:
	if free_transform == null: return
	free_transform = null
	if board != null:
		board.transform_layer = ""
		board.transform_background = null
		board.queue_redraw()
	reset_cursor()
	transform_changed.emit()
	queue_redraw()

func apply_transform() -> void:
	if free_transform == null: return
	if free_transform.unchanged():
		cancel_transform()
		return
	var result := free_transform.rasterize(transform_can_expand and not mask_paint)
	if result.is_empty():
		transform_rejected.emit()
		return
	var had_selection := selection_mask != null
	cancel_transform()
	transform_applied.emit(result)
	if had_selection and image != null and image.get_size() == result.selection.get_size(): set_selection(result.selection)

func flip_transform(axis: int) -> void:
	if free_transform == null: return
	free_transform.size_factor[axis] *= -1.0
	queue_redraw()

func rotate_transform(degrees: float) -> void:
	if free_transform == null: return
	free_transform.rotation += deg_to_rad(degrees)
	queue_redraw()

func transform_view() -> Transform2D:
	if board == null: return Transform2D(0.0, Vector2.ONE * zoom, 0.0, origin())
	var view := Transform2D(0.0, Vector2.ONE * zoom, 0.0, board_origin())
	return view * board.layer_transform.scaled_local(board.edit_ratio)

func transform_handle(index: int, corners: PackedVector2Array) -> Vector2:
	var middle := (corners[0] + corners[2]) * 0.5
	return corners[index] + (corners[index] - middle).normalized() * 15.0

func transform_hit(point: Vector2) -> Vector2i:
	var corners := transform_view() * free_transform.corners()
	for index in 4:
		if point.distance_to(corners[index]) < 8.0: return Vector2i(1, index)
	for index in 4:
		if point.distance_to(transform_handle(index, corners)) < 8.0: return Vector2i(2, index)
	return Vector2i(3, 0) if Geometry2D.is_point_in_polygon(point, corners) else Vector2i.ZERO

func begin_transform_drag(point: Vector2) -> void:
	var hit := transform_hit(point)
	var draft := free_transform
	draft.drag = ["", "scale", "rotate", "move"][hit.x]
	draft.drag_pointer = transform_view().affine_inverse() * point
	draft.drag_center = draft.center
	draft.drag_rotation = draft.rotation
	draft.drag_size = draft.size_factor
	draft.drag_corner = draft.corners()[(hit.y + 2) % 4]
	draft.drag_handle = hit.y

func update_transform_drag(point: Vector2, constrain: bool) -> void:
	var draft := free_transform
	if draft.drag.is_empty(): return
	var position := transform_view().affine_inverse() * point
	match draft.drag:
		"move": draft.center = draft.drag_center + (position - draft.drag_pointer).round()
		"rotate":
			var delta := (draft.drag_pointer - draft.drag_center).angle_to(position - draft.drag_center)
			draft.rotation = draft.drag_rotation + delta
			if constrain: draft.rotation = snappedf(draft.rotation, PI / 12.0)
		"scale":
			var signs: Vector2 = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)][draft.drag_handle]
			var span := Vector2(draft.bounds.size) * signs
			var edited := (position - draft.drag_pointer).rotated(-draft.rotation) / span + draft.drag_size
			if constrain:
				var factors := edited / draft.drag_size
				var dominant := factors.x if absf(factors.x - 1.0) > absf(factors.y - 1.0) else factors.y
				edited = draft.drag_size * dominant
			for axis in 2:
				var minimum := 1.0 / float(draft.bounds.size[axis])
				edited[axis] = clampf(absf(edited[axis]), minimum, 4096.0 * minimum) * (1.0 if edited[axis] >= 0 else -1.0)
			draft.size_factor = edited
			draft.center = draft.drag_corner + (span * edited * 0.5).rotated(draft.rotation)
	queue_redraw()

func reset_cursor() -> void:
	set_cursor_icon("")

func set_cursor_icon(icon: String) -> void:
	if cursor_icon == icon: return
	cursor_icon = icon
	Input.set_custom_mouse_cursor(null if icon.is_empty() else Icons.get_icon(icon, 20, Color("1f1830")), Input.CURSOR_CROSS,
		Vector2(3, 16) if icon == "picker" else Vector2(10, 10))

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

func move_layer_to(position: Vector2) -> void:
	var offset := (position - layer_move_origin) / zoom
	if active_reference.is_empty(): offset = offset.round()
	if offset == layer_move_offset: return
	if not moving_layer: return
	if not layer_move_changed:
		auto_fit = false
		layer_move_changed = true
		layer_move_started.emit()
	var delta := offset - layer_move_offset
	layer_move_offset = offset
	if resize_reference_from != Vector2.ZERO:
		var ratio := 1.0 + (offset * zoom).dot(resize_reference_from) / resize_reference_from.length_squared()
		reference_scaled.emit(resize_reference_from.x / zoom * ratio)
	else:
		layer_moved.emit(delta)

func finish_layer_move() -> void:
	if not moving_layer: return
	moving_layer = false
	resize_reference_from = Vector2.ZERO
	if layer_move_changed: layer_move_finished.emit()
	layer_move_changed = false

func origin() -> Vector2:
	return ((size - Vector2(image.get_size()) * zoom) / 2).floor() + pan if image != null else Vector2.ZERO

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), board_background if board != null else ThemeKit.CANVAS)
	if board != null:
		board.position = board_origin()
		board.scale = Vector2.ONE * zoom
		for ghost in ghosts:
			ghost.position = board.position
			ghost.scale = board.scale
		draw_checker(Rect2(board.position + board.paint_bounds.position * zoom, board.paint_bounds.size * zoom))
		reference_display.queue_redraw()
		overlay.queue_redraw()
		return
	if image == null: return
	var paper := Rect2(origin(), Vector2(image.get_size()) * zoom)
	draw_checker(paper)
	draw_texture_rect(texture, paper, false)
	draw_overlay(self)

func draw_checker(paper: Rect2) -> void:
	var visible := paper.intersection(Rect2(Vector2.ZERO, size))
	if not visible.has_area(): return

	var cell := maxi(1, ceili(12.0 / zoom))
	var dark := ThemeKit.CANVAS_CHECK
	var light := ThemeKit.CANVAS_LINE
	if board != null:
		cell = BOARD_CHECKER_BASE
		while cell * zoom < BOARD_CHECKER_MIN_VISIBLE_SIZE:
			cell *= 2
		dark = board_background.darkened(0.08)
		light = board_background.lightened(0.10)

	var side := cell * zoom
	var first := Vector2i(((visible.position - paper.position) / side).floor())
	var past_last := Vector2i(((visible.end - paper.position) / side).ceil())
	for y in range(first.y, past_last.y):
		for x in range(first.x, past_last.x):
			var square := Rect2(paper.position + Vector2(x, y) * side, Vector2.ONE * side)
			var checker_color := dark if (x + y) % 2 == 0 else light
			draw_rect(square.intersection(visible), checker_color)

func draw_overlay(output: CanvasItem) -> void:
	if not active_reference.is_empty() and active_reference.visible:
		var bounds := reference_rect(active_reference)
		var accent := Color("94dad6")
		output.draw_rect(bounds, Color("1f474a"), false, 2.0)
		output.draw_rect(bounds, accent, false, 1.0)
		output.draw_rect(Rect2(bounds.end - Vector2(4, 4), Vector2(8, 8)), accent)
	if image == null: return
	if free_transform != null:
		draw_free_transform(output)
		return
	var dimensions := Vector2(image.get_size())
	var warped := board != null and not board.triangles.is_empty()
	if zoom >= 8 and not warped:
		var ink := Color.BLACK if board != null and board_background.get_luminance() >= 0.50 else Color.WHITE
		var grid_color := Color(ink, 0.08 if board != null else 0.06)
		var visible_pixels := Rect2(screen_to_layer(Vector2.ZERO), Vector2.ZERO)
		for corner in [Vector2(size.x, 0), size, Vector2(0, size.y)]:
			visible_pixels = visible_pixels.expand(screen_to_layer(corner))
		visible_pixels = visible_pixels.grow(1).intersection(Rect2(Vector2.ZERO, dimensions))
		if visible_pixels.has_area():
			var first := visible_pixels.position.floor()
			var last_point := visible_pixels.end.ceil()
			for x in range(int(first.x), int(last_point.x) + 1):
				output.draw_line(layer_to_screen(Vector2(x, first.y)), layer_to_screen(Vector2(x, last_point.y)), grid_color)
			for y in range(int(first.y), int(last_point.y) + 1):
				output.draw_line(layer_to_screen(Vector2(first.x, y)), layer_to_screen(Vector2(last_point.x, y)), grid_color)

	var border := PackedVector2Array([Vector2.ZERO, Vector2(dimensions.x, 0), dimensions, Vector2(0, dimensions.y)])
	draw_layer_outline(output, border, Vector2.ZERO, false)
	for outline in selection_edges:
		draw_layer_outline(output, outline, move_delta, true)
	if selection_shape.active: draw_selection_edges(output, selection_shape.polygon())
	if drawing and tool == "shape":
		var box := Rect2(shape_bounds())
		var outline := PackedVector2Array()
		if shape_kind < 2:
			outline = PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)])
		else:
			for i in 48: outline.append(box.get_center() + Vector2.from_angle(i * TAU / 48.0) * box.size * 0.5)
		draw_layer_outline(output, outline, Vector2.ZERO, true)
	if symmetry_enabled and symmetry_guides: draw_symmetry(output)
	if sampling_point.is_finite(): draw_sampling_ring(output)

func draw_free_transform(output: CanvasItem) -> void:
	var view := transform_view()
	output.draw_set_transform_matrix(view * free_transform.matrix())
	output.draw_texture(free_transform.preview, Vector2.ZERO)
	output.draw_set_transform_matrix(Transform2D.IDENTITY)
	var corners := view * free_transform.corners()
	for index in 4:
		output.draw_line(corners[index], corners[(index + 1) % 4], Color("ede4ff"), 1.25, true)
		var handle := transform_handle(index, corners)
		output.draw_line(corners[index], handle, Color("b5a4d5"), 1.0, true)
		output.draw_circle(handle, 4.0, Color("ede4ff"), false, 1.0, true)
		output.draw_rect(Rect2(corners[index] - Vector2(4, 4), Vector2(8, 8)), Color("211a30"))
		output.draw_rect(Rect2(corners[index] - Vector2(4, 4), Vector2(8, 8)), Color("ede4ff"), false, 1.0)

func draw_sampling_ring(output: CanvasItem) -> void:
	var ring := (sampling_point + Vector2(36, -36)).clamp(Vector2.ONE * 27.0, size.max(Vector2.ONE * 54.0) - Vector2.ONE * 27.0)
	output.draw_circle(ring, 23.0, Color("27222c"))
	var sampled := get_paint_color(sampling_button != MOUSE_BUTTON_RIGHT)
	output.draw_arc(ring, 18.0, PI, TAU, 32, sampling_display(sampled), 8.0, true)
	output.draw_arc(ring, 18.0, 0.0, PI, 32, sampling_display(sampling_before), 8.0, true)
	output.draw_line(sampling_point - Vector2(4, 0), sampling_point + Vector2(4, 0), Color.WHITE, 1.0)
	output.draw_line(sampling_point - Vector2(0, 4), sampling_point + Vector2(0, 4), Color.WHITE, 1.0)

func sampling_display(value: Color) -> Color:
	return Color("8e8897").blend(value)

func symmetry_origin() -> Vector2:
	return symmetry_center if symmetry_center.is_finite() else Vector2(image.get_size()) * 0.5

func draw_symmetry(output: CanvasItem) -> void:
	var center := symmetry_origin()
	var radius := symmetry_radius if symmetry_radius > 0.0 else Vector2(image.get_size()).length()
	for axis in symmetry_axes:
		var direction := Vector2.from_angle(deg_to_rad(symmetry_angle) + PI * axis / symmetry_axes)
		var left := transform_view() * (center - direction * radius)
		var right := transform_view() * (center + direction * radius)
		var visible := stroke_interval(left, right - left, Rect2(Vector2.ZERO, size))
		if visible.x <= visible.y:
			output.draw_dashed_line(left.lerp(right, visible.x), left.lerp(right, visible.y), Color(0.80, 0.76, 0.94, 0.5), 1.0, 5.0)
	output.draw_circle(transform_view() * center, 3.0, Color(0.80, 0.76, 0.94, 0.65), false, 1.0)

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
		var ink := ThemeKit.CANVAS if board != null and board_background.get_luminance() >= 0.50 else ThemeKit.INK
		output.draw_polyline(screen, Color(ink, 0.6))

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
	if free_transform != null and event.pressed and not event.echo and not focus is LineEdit and not focus is TextEdit:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]:
			if event.keycode == KEY_ESCAPE: cancel_transform()
			else: apply_transform()
			get_viewport().set_input_as_handled()
			return
	if get_viewport().gui_get_hovered_control() != self or focus is LineEdit or focus is TextEdit:
		return
	if event.keycode == KEY_ALT and free_transform == null:
		set_cursor_icon("picker" if event.pressed or tool == "picker" or sampling_button != 0 else "")
	if event.pressed and not event.echo and event.ctrl_pressed and event.keycode == KEY_D:
		if moving_selection or moving_layer or drawing: return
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
			KEY_M: "marquee", KEY_L: "lasso", KEY_V: "move", KEY_H: "hand", KEY_U: "smudge"}.get(event.keycode, "")
		if not shortcut.is_empty(): set_tool(shortcut)
		elif event.keycode in [KEY_X, KEY_D] and not drawing and free_transform == null:
			change_color_pair(event.keycode == KEY_D)
		elif event.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT] and not drawing:
			var step := 8 if event.shift_pressed else 1
			set_active_brush_size(clampi(active_brush_size() + step * (1 if event.keycode == KEY_BRACKETRIGHT else -1), 1, 256))
			brush_size_changed.emit()
		elif event.keycode == KEY_ESCAPE and selection_shape.active:
			selection_shape.clear()
			queue_redraw()
		else: return
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_WINDOW_FOCUS_OUT: return
	space_down = false
	pan_button = 0
	stop_sampling()
	mouse_default_cursor_shape = CURSOR_DRAG if tool == "hand" else CURSOR_CROSS
	selection_shape.clear()
	finish_selection_move()
	finish_layer_move()
	finish_stroke()

func _gui_input(event: InputEvent) -> void:
	if image == null and board == null: return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed and not drawing and not moving_selection and not moving_layer and not selection_shape.active: pan_button = MOUSE_BUTTON_MIDDLE
			elif not event.pressed and pan_button == MOUSE_BUTTON_MIDDLE: pan_button = 0
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if not drawing and not moving_selection and not moving_layer and not selection_shape.active:
				zoom_at(event.position, 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if event.pressed: begin_pointer(event)
			else: end_pointer(event)
	if event is InputEventMouseMotion and pan_button:
		auto_fit = false
		pan += event.relative
		queue_redraw()
	elif event is InputEventMouseMotion and free_transform != null:
		if not free_transform.drag.is_empty(): update_transform_drag(event.position, event.shift_pressed)
		var rotating := free_transform.drag == "rotate" or transform_hit(event.position).x == 2
		set_cursor_icon("rotate" if rotating else "")
	elif event is InputEventMouseMotion and selection_shape.active:
		selection_shape.extend(event.position)
		queue_redraw()
	elif event is InputEventMouseMotion and moving_selection:
		move_selected_pixels(event.position)
	elif event is InputEventMouseMotion and moving_layer:
		move_layer_to(event.position)
	elif event is InputEventMouseMotion and sampling_button:
		sample_color(event.position)
	elif event is InputEventMouseMotion and drawing and tool != "fill":
		if tool == "shape": update_shape(event.position, event.shift_pressed)
		else: update_stroke(event.position, event.shift_pressed, event.pressure)
	elif event is InputEventMouseMotion:
		set_cursor_icon("picker" if tool == "picker" or event.alt_pressed and tool not in ["lasso", "marquee"] else "")

func begin_pointer(event: InputEventMouseButton) -> void:
	if drawing or moving_selection or moving_layer or selection_shape.active or sampling_button or pan_button: return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit:
		if focus.get_parent() is SpinBox: focus.get_parent().apply()
		focus.release_focus()
	var left := event.button_index == MOUSE_BUTTON_LEFT
	if left and (tool == "hand" and free_transform == null or space_down or Input.is_physical_key_pressed(KEY_SPACE)):
		pan_button = MOUSE_BUTTON_LEFT
		accept_event()
		return
	if free_transform != null:
		if left: begin_transform_drag(event.position)
		accept_event()
		return
	if board != null and sample_all and not mask_paint and (tool == "picker" or (event.alt_pressed and tool not in ["marquee", "lasso", "move"])):
		sampling_button = event.button_index
		sampling_before = get_paint_color(left)
		set_cursor_icon("picker")
		sample_color(event.position)
		accept_event()
		return
	if left and not active_reference.is_empty() and active_reference.visible:
		var bounds := reference_rect(active_reference)
		var resize := event.position.distance_to(bounds.end) <= 9.0
		if resize or bounds.has_point(event.position):
			moving_layer = true
			layer_move_origin = event.position
			layer_move_offset = Vector2.ZERO
			resize_reference_from = bounds.size if resize else Vector2.ZERO
			accept_event()
		return
	if image == null or (not left and board == null): return
	if left and tool in ["marquee", "lasso"]:
		selection_shape.start(event.position, tool == "lasso")
		selection_add = event.shift_pressed
		selection_subtract = event.alt_pressed
		queue_redraw()
		accept_event()
		return
	if left and tool == "move" and board != null and selection_mask == null:
		moving_layer = true
		layer_move_origin = event.position
		layer_move_offset = Vector2.ZERO
		accept_event()
		return
	if tool == "picker" or event.alt_pressed or Input.is_key_pressed(KEY_ALT):
		sampling_button = event.button_index
		sampling_before = get_paint_color(left)
		set_cursor_icon("picker")
		sample_color(event.position)
		accept_event()
		return
	var uv := screen_to_layer(event.position)
	if not uv.is_finite(): return
	var pos := Vector2i(uv.floor())
	if not inside(pos): return
	if tool == "move":
		if left and selection_mask != null and contains_selection(pos):
			moving_selection = true
			move_origin = uv
			accept_event()
		return
	if tool not in ["pencil", "eraser", "fill", "smudge", "shape"] or (tool == "smudge" and not left): return
	drawing = true
	paint_button = event.button_index
	stroke_ink = (Color.WHITE if mask_paint else Color.TRANSPARENT) if tool == "eraser" else get_paint_color(left)
	changed = false
	clean_stroke = pixel_perfect and tool == "pencil" and brush_size == 1 and brush_tip in ["pixel", "pixel_circle"]
	corner_points.clear()
	last = pos
	stroke_start = pos
	shape_end = pos
	straight_axis = -1
	pen_pressure = 1.0
	stroke_pointer = event.position
	stroke_mapping_lost = false
	filter_point = uv
	target_point = uv
	if tool == "fill": flood(pos)
	elif tool == "shape": queue_redraw()
	elif tool != "smudge": paint_brush(pos)
	if changed: refresh()
	accept_event()

func end_pointer(event: InputEventMouseButton) -> void:
	if event.button_index == sampling_button:
		stop_sampling()
		accept_event()
	elif event.button_index == pan_button:
		pan_button = 0
		accept_event()
	elif event.button_index == MOUSE_BUTTON_LEFT and free_transform != null:
		if not free_transform.drag.is_empty(): update_transform_drag(event.position, event.shift_pressed)
		free_transform.drag = ""
		accept_event()
	elif event.button_index == paint_button:
		if tool == "shape":
			update_shape(event.position, event.shift_pressed)
			commit_shape()
		elif tool != "fill" and not event.position.is_equal_approx(stroke_pointer):
			update_stroke(event.position, event.shift_pressed)
		finish_stroke()
		queue_redraw()
		accept_event()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if selection_shape.active:
			finish_selection(event.position)
			accept_event()
		elif moving_selection:
			finish_selection_move()
			accept_event()
		elif moving_layer:
			move_layer_to(event.position)
			finish_layer_move()
			accept_event()

func sample_color(position: Vector2) -> void:
	sampling_point = position
	queue_redraw()
	if board != null and sample_all and not mask_paint and not source_images.is_empty():
		var sampled: Color = board.sample_visible((position - board_origin()) / zoom, source_images)
		if sampled.a > 0.0:
			set_paint_color(sampling_button != MOUSE_BUTTON_RIGHT, sampled)
			color_picked.emit()
		return
	var point := screen_to_layer(position)
	if not point.is_finite(): return
	var cell := Vector2i(point.floor())
	if not inside(cell): return
	set_paint_color(sampling_button != MOUSE_BUTTON_RIGHT, image.get_pixelv(cell))
	color_picked.emit()

func stop_sampling() -> void:
	sampling_button = 0
	sampling_point = Vector2.INF
	if tool != "picker" and not Input.is_key_pressed(KEY_ALT): reset_cursor()
	queue_redraw()

func update_shape(position: Vector2, constrain: bool) -> void:
	var uv := screen_to_layer(position)
	if not uv.is_finite() and board != null:
		uv = board.layer_transform.affine_inverse() * ((position - board_origin()) / zoom) / board.edit_ratio
	if uv.is_finite():
		shape_end = Vector2i(uv.floor()).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)
		if constrain:
			var offset := shape_end - stroke_start
			var side := mini(absi(offset.x), absi(offset.y))
			shape_end = stroke_start + Vector2i(signi(offset.x), signi(offset.y)) * side
		queue_redraw()

func shape_bounds() -> Rect2i:
	var first := stroke_start.min(shape_end)
	return Rect2i(first, stroke_start.max(shape_end) - first + Vector2i.ONE)

func commit_shape() -> void:
	var box := shape_bounds()
	var inner := box.grow(-shape_width)
	var filled := shape_kind % 2 == 1
	for y in range(box.position.y, box.end.y):
		var span := ellipse_span(box, y) if shape_kind >= 2 else Vector2i(box.position.x, box.end.x)
		if span.x >= span.y: continue
		var hole := Vector2i(span.y, span.y)
		if not filled and inner.has_area() and y >= inner.position.y and y < inner.end.y:
			hole = ellipse_span(inner, y) if shape_kind >= 2 else Vector2i(inner.position.x, inner.end.x)
			hole = hole.clamp(Vector2i.ONE * span.x, Vector2i.ONE * span.y)
		paint_shape_span(span.x, hole.x, y)
		paint_shape_span(hole.y, span.y, y)
	if changed: refresh()

func ellipse_span(box: Rect2i, y: int) -> Vector2i:
	var half := Vector2(box.size) * 0.5
	var center := Vector2(box.position) + half
	var ratio := (y + 0.5 - center.y) / half.y
	var width := half.x * sqrt(maxf(0.0, 1.0 - ratio * ratio))
	return Vector2i(ceili(center.x - width - 0.5), floori(center.x + width + 0.5))

func paint_shape_span(start: int, end: int, y: int) -> void:
	for x in range(start, end):
		if changed and selection_mask == null and stroke_ink.a >= 1.0:
			image.fill_rect(Rect2i(x, y, end - x, 1), stroke_ink)
			return
		var pos := Vector2i(x, y)
		if not contains_selection(pos): continue
		var existing := image.get_pixelv(pos)
		var value := existing.blend(stroke_ink)
		if existing.to_rgba32() == value.to_rgba32(): continue
		if not changed: stroke_started.emit()
		image.set_pixelv(pos, value)
		changed = true

func update_stroke(position: Vector2, constrain_axis: bool, pressure := 0.0) -> void:
	var uv := screen_to_layer(position)
	var reentered := stroke_mapping_lost and uv.is_finite()
	if not uv.is_finite():
		if stroke_mapping_lost: return
		uv = mapped_stroke_edge(position)
		stroke_mapping_lost = true
	stroke_pointer = position
	if constrain_axis:
		var delta := uv.floor() - Vector2(stroke_start)
		if straight_axis < 0 and not delta.is_zero_approx(): straight_axis = 0 if absf(delta.x) >= absf(delta.y) else 1
		if straight_axis >= 0: uv[1 - straight_axis] = float(stroke_start[1 - straight_axis]) + 0.5
	if pressure > 0.0: pen_pressure = pressure
	if reentered:
		draw_to(Vector2i(target_point.floor()))
		stroke_mapping_lost = false
		corner_points.clear()
		filter_point = uv
		last = Vector2i(uv.floor())
		if tool != "smudge":
			paint_brush(last)
			if changed: refresh()
	target_point = uv
	if smoothing > 0:
		set_process(true)
	else:
		draw_to(Vector2i(uv.floor()))

func mapped_stroke_edge(outside: Vector2) -> Vector2:
	# A deformed mesh has no texture coordinates outside its triangles.
	var inside_point := stroke_pointer
	var nearest_uv := target_point
	for i in 12:
		var middle := inside_point.lerp(outside, 0.5)
		var uv := screen_to_layer(middle)
		if uv.is_finite():
			inside_point = middle
			nearest_uv = uv
		else: outside = middle
	return nearest_uv

func _process(delta: float) -> void:
	filter_point = filter_point.lerp(target_point, 1.0 - exp(-delta / (0.018 * smoothing)))
	if filter_point.distance_squared_to(target_point) < 0.04:
		filter_point = target_point
		set_process(false)
	draw_to(Vector2i(filter_point.floor()))

func draw_to(pos: Vector2i) -> void:
	if pos == last: return
	var from := Vector2(last)
	last = pos
	var travel := Vector2(pos) - from
	var radius := floorf(active_brush_size() * 0.5) + 0.5
	var interval := stroke_interval(from, travel, Rect2(Vector2.ZERO, Vector2(image.get_size()) - Vector2.ONE).grow(radius))
	if interval.x > interval.y:
		corner_points.clear()
		return
	brush_angle = travel.angle()
	var span := maxf(absf(travel.x), absf(travel.y))
	var stride := maxf(1.0, active_brush_size() * 0.17) if tool == "smudge" or brush_tip not in ["pixel", "pixel_circle"] else 1.0
	var steps := maxi(1, ceili(span / stride))
	var first := maxi(1, floori(interval.x * steps))
	var final := mini(steps, ceili(interval.y * steps))
	var previous := Vector2i((from + travel * (float(first - 1) / steps)).round())
	for step in range(first, final + 1):
		var point := Vector2i((from + travel * (float(step) / steps)).round())
		if tool == "smudge":
			smudge_between(previous, point)
			previous = point
		else: paint_brush(point)
	if changed: refresh()

func stroke_interval(from: Vector2, travel: Vector2, bounds: Rect2) -> Vector2:
	var interval := Vector2(0.0, 1.0)
	for axis in 2:
		if is_zero_approx(travel[axis]):
			if from[axis] < bounds.position[axis] or from[axis] > bounds.end[axis]:
				return Vector2(1.0, 0.0)
			continue
		var entry := (bounds.position[axis] - from[axis]) / travel[axis]
		var exit := (bounds.end[axis] - from[axis]) / travel[axis]
		interval.x = maxf(interval.x, minf(entry, exit))
		interval.y = minf(interval.y, maxf(entry, exit))
	return interval

func finish_stroke() -> void:
	if not drawing: return
	if is_processing() and filter_point.is_finite():
		draw_to(Vector2i(target_point.floor()))
	set_process(false)
	drawing = false
	paint_button = 0
	corner_points.clear()
	if changed: stroke_finished.emit()

func inside(pos: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, image.get_size()).has_point(pos)

func paint_brush(pos: Vector2i) -> void:
	if clean_stroke:
		paint_pixel_perfect(pos)
		return
	var start := pos - Vector2i.ONE * floori((brush_size - 1) * 0.5)
	var footprint := Rect2i(start, Vector2i.ONE * brush_size).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	var center := Vector2(start) + Vector2.ONE * brush_size * 0.5
	var size := float(brush_size) * lerpf(0.28, 1.0, pen_pressure) if brush_tip == "ink" else float(brush_size)
	for y in range(footprint.position.y, footprint.end.y):
		for x in range(footprint.position.x, footprint.end.x):
			var mask := BrushTips.mask(brush_tip, Vector2(x + 0.5, y + 0.5) - center, size, brush_angle if brush_tip == "ink" else -0.72)
			if mask > 0.0: paint(Vector2i(x, y), mask)

func smudge_between(from: Vector2i, to: Vector2i) -> void:
	if from == to or is_zero_approx(smudge_strength): return
	var shift := from - to
	var extent := Rect2i(Vector2i.ZERO, image.get_size())
	var start := to - Vector2i.ONE * floori((smudge_size - 1) * 0.5)
	var area := Rect2i(start, Vector2i.ONE * smudge_size).intersection(extent)
	area = area.intersection(Rect2i(-shift, extent.size))
	if not area.has_area(): return
	# Freeze this dab's source because the two footprints can overlap.
	var source := image.get_region(Rect2i(area.position + shift, area.size))
	var radius := smudge_size * 0.5
	var center := Vector2(start) + Vector2.ONE * radius
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var at := Vector2i(x, y)
			if not contains_selection(at) or not contains_selection(at + shift): continue
			var distance := (Vector2(at) + Vector2(0.5, 0.5)).distance_to(center)
			var amount := (1.0 - smoothstep(0.0, radius, distance)) * smudge_strength
			if is_zero_approx(amount): continue
			var current := image.get_pixelv(at)
			var carried := source.get_pixelv(at - area.position)
			var base_alpha := current.a * (1.0 - amount)
			var carried_alpha := carried.a * amount
			var alpha := base_alpha + carried_alpha
			var mixed := Color.TRANSPARENT
			if alpha > 0.0:
				mixed = current.lerp(carried, carried_alpha / alpha)
				mixed.a = alpha
			if current.to_rgba32() == mixed.to_rgba32(): continue
			if not changed: stroke_started.emit()
			image.set_pixelv(at, mixed)
			changed = true

func paint_pixel_perfect(pos: Vector2i) -> void:
	if not inside(pos) or not contains_selection(pos):
		corner_points.clear()
		return
	if not corner_points.is_empty() and corner_points[-1] == pos: return
	if corner_points.size() == 2:
		var first := corner_points[1] - corner_points[0]
		var second := pos - corner_points[1]
		if absi(first.x) + absi(first.y) == 1 and absi(second.x) + absi(second.y) == 1 and first.x * second.x + first.y * second.y == 0:
			corner_points.pop_back()
			for point in corner_previous: image.set_pixelv(point, corner_previous[point])
		else:
			corner_points.pop_front()
	corner_previous.clear()
	for point in symmetry_pixels(pos):
		if inside(point) and contains_selection(point): corner_previous[point] = image.get_pixelv(point)
	corner_points.append(pos)
	paint(pos)

func paint(pos: Vector2i, opacity: float = 1.0) -> void:
	if symmetry_enabled:
		for point in symmetry_pixels(pos):
			if inside(point): paint_once(point, opacity)
	else:
		paint_once(pos, opacity)

func symmetry_pixels(pos: Vector2i) -> Array[Vector2i]:
	var pixels: Array[Vector2i] = [pos]
	if not symmetry_enabled: return pixels
	var center := symmetry_origin()
	var local := Vector2(pos) + Vector2(0.5, 0.5) - center
	if symmetry_radius > 0.0 and local.length_squared() > symmetry_radius * symmetry_radius: return pixels
	var reflected := local.reflect(Vector2.from_angle(deg_to_rad(symmetry_angle)))
	for index in symmetry_axes:
		var turn := TAU * index / symmetry_axes
		for variant in [reflected.rotated(turn), local.rotated(turn)]:
			var other := Vector2i((center + variant + Vector2.ONE * 0.00001).floor())
			if not pixels.has(other): pixels.append(other)
	return pixels

func paint_once(pos: Vector2i, opacity: float) -> void:
	if not contains_selection(pos): return
	var existing := image.get_pixelv(pos)
	var ink := stroke_ink
	if brush_tip not in ["pixel", "pixel_circle"]:
		ink = Color(existing, existing.a * (1.0 - opacity)) if tool == "eraser" and not mask_paint else existing.blend(Color(ink, ink.a * opacity))
	if existing.to_rgba32() != ink.to_rgba32():
		if not changed: stroke_started.emit()
		image.set_pixelv(pos, ink)
		changed = true

func flood(pos: Vector2i) -> void:
	if not contains_selection(pos): return
	var target := image.get_pixelv(pos)
	if target.to_rgba32() == stroke_ink.to_rgba32():
		return
	stroke_started.emit()
	if selection_mask == null and target.a == 0 and image.is_invisible():
		image.fill(stroke_ink)
		changed = true
		return
	var pending: Array[Vector2i] = [pos]
	while not pending.is_empty():
		var p: Vector2i = pending.pop_back()
		if not fill_match(p, target): continue
		var left := p.x
		var right := p.x
		while fill_match(Vector2i(left - 1, p.y), target): left -= 1
		while fill_match(Vector2i(right + 1, p.y), target): right += 1
		image.fill_rect(Rect2i(left, p.y, right - left + 1, 1), stroke_ink)
		for y in [p.y - 1, p.y + 1]:
			if y < 0 or y >= image.get_height(): continue
			var in_run := false
			for x in range(left, right + 1):
				var next := Vector2i(x, y)
				var matches := fill_match(next, target)
				if matches and not in_run: pending.append(next)
				in_run = matches
	changed = true

func fill_match(pos: Vector2i, target: Color) -> bool:
	return inside(pos) and contains_selection(pos) and image.get_pixelv(pos).to_rgba32() == target.to_rgba32()

func refresh() -> void:
	texture.update(image)
	image_changed.emit()
	queue_redraw()
