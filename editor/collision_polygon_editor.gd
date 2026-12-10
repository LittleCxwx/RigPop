extends Control

const Setup = preload("res://core/game_setup.gd")
const ThemeKit = preload("res://editor/theme.gd")

signal polygon_changed(points: PackedVector2Array)
signal invalid_polygon

var points := PackedVector2Array()
var draft := PackedVector2Array()
var dragged := -1
var drag_scale := 1.0
var drag_start := Vector2.ZERO

func _ready() -> void:
	custom_minimum_size.y = 142
	mouse_filter = MOUSE_FILTER_STOP
	clip_contents = true
	tooltip_text = "拖动顶点调整轮廓，双击边线添加顶点，右键单击顶点删除。"
	resized.connect(queue_redraw)

func view_scale() -> float:
	if dragged >= 0: return drag_scale
	var extent := 12.0
	for point in points: extent = maxf(extent, maxf(absf(point.x), absf(point.y)))
	return maxf(1.0, minf(size.x, size.y) * 0.4) / extent

func canvas_point(point: Vector2) -> Vector2:
	return size * 0.5 + point * view_scale()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), ThemeKit.SURFACE)
	var center := size * 0.5
	var spacing := pow(2.0, ceilf(log(14.0 / view_scale()) / log(2.0))) * view_scale()
	for x in range(-ceili(center.x / spacing), ceili(center.x / spacing) + 1):
		var pixel := center.x + x * spacing
		draw_line(Vector2(pixel, 0), Vector2(pixel, size.y), ThemeKit.LINE_2 if x == 0 else ThemeKit.LINE)
	for y in range(-ceili(center.y / spacing), ceili(center.y / spacing) + 1):
		var pixel := center.y + y * spacing
		draw_line(Vector2(0, pixel), Vector2(size.x, pixel), ThemeKit.LINE_2 if y == 0 else ThemeKit.LINE)
	var contour := draft if dragged >= 0 else points
	if contour.is_empty(): return
	var valid := dragged < 0 or Setup.valid_polygon(contour)
	var outline := PackedVector2Array()
	for point in contour: outline.append(canvas_point(point))
	var ink := ThemeKit.INK if valid else Color("ad343c")
	if valid: draw_colored_polygon(outline, Color(ThemeKit.INK, 0.15))
	outline.append(outline[0])
	draw_polyline(outline, ink, 1.5, true)
	for i in contour.size():
		draw_circle(outline[i], 4.5, ink, true, -1.0, true)
		draw_circle(outline[i], 2.7, ThemeKit.PAPER, true, -1.0, true)

func vertex_at(position: Vector2) -> int:
	for i in points.size():
		if canvas_point(points[i]).distance_to(position) <= 8.0: return i
	return -1

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and dragged >= 0:
		var point: Vector2 = points[dragged] + (event.position - drag_start) / drag_scale
		draft[dragged] = point.snapped(Vector2.ONE * 0.25).clamp(Vector2.ONE * -512, Vector2.ONE * 512)
		queue_redraw()
		accept_event()
	if not event is InputEventMouseButton: return
	if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and dragged >= 0:
		finish_drag()
		accept_event()
	if not event.pressed or dragged >= 0: return
	var vertex := vertex_at(event.position)
	if event.button_index == MOUSE_BUTTON_LEFT:
		if vertex >= 0:
			drag_scale = view_scale()
			drag_start = event.position
			dragged = vertex
			draft = points.duplicate()
		elif event.double_click:
			insert_vertex(event.position)
		accept_event()
	elif event.button_index == MOUSE_BUTTON_RIGHT and vertex >= 0:
		var revised := points.duplicate()
		revised.remove_at(vertex)
		commit(revised)
		accept_event()

func insert_vertex(position: Vector2) -> void:
	if points.size() >= Setup.MAX_COLLISION_VERTICES:
		invalid_polygon.emit()
		return
	var closest := 8.0
	var index := -1
	var edge_point := Vector2.ZERO
	for i in points.size():
		var start := canvas_point(points[i])
		var end := canvas_point(points[(i + 1) % points.size()])
		var projected := Geometry2D.get_closest_point_to_segment(position, start, end)
		var distance := projected.distance_to(position)
		if distance < closest:
			closest = distance
			index = i
			edge_point = (projected - size * 0.5) / view_scale()
	if index < 0: return
	var revised := points.duplicate()
	revised.insert(index + 1, edge_point)
	commit(revised)

func finish_drag() -> void:
	dragged = -1
	commit(draft)
	draft.clear()
	queue_redraw()

func commit(revised: PackedVector2Array) -> void:
	if revised == points: return
	if not Setup.valid_polygon(revised):
		invalid_polygon.emit()
		return
	points = revised.duplicate()
	polygon_changed.emit(points)
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and dragged >= 0:
		dragged = -1
		draft.clear()
		queue_redraw()
