extends Tree

signal layer_dropped(source: String, target: String, above: bool)

var hierarchy := false
var drop_y := -1.0
var drag_source := ""
var drag_start := Vector2.ZERO
var dragging_layer := false

func _ready() -> void:
	gui_input.connect(track_drag)

func track_drag(event: InputEvent) -> void:
	if hierarchy: return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var slot := drop_slot(event.position)
			if not slot.is_empty() and get_button_id_at_position(event.position) < 0:
				drag_source = slot.id
				drag_start = event.position
		else:
			var slot := drop_slot(event.position)
			if dragging_layer and not slot.is_empty() and slot.id != drag_source:
				layer_dropped.emit.call_deferred(drag_source, slot.id, slot.above)
			clear_drag()
	elif event is InputEventMouseMotion and not drag_source.is_empty():
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			clear_drag()
			return
		dragging_layer = dragging_layer or drag_start.distance_to(event.position) >= 6.0
		if not dragging_layer: return
		var slot := drop_slot(event.position)
		drop_y = slot.y if not slot.is_empty() and slot.id != drag_source else -1.0
		queue_redraw()

func clear_drag() -> void:
	drag_source = ""
	dragging_layer = false
	drop_y = -1.0
	queue_redraw()

func drop_slot(at_position: Vector2) -> Dictionary:
	if not Rect2(Vector2.ZERO, size).has_point(at_position) or get_root() == null: return {}
	var item := get_root().get_first_child()
	var last := {}
	while item != null:
		var row := get_item_area_rect(item)
		if at_position.y < row.end.y:
			var above := at_position.y < row.get_center().y
			return {"id": str(item.get_metadata(0)), "above": above, "y": row.position.y if above else row.end.y}
		last = {"id": str(item.get_metadata(0)), "above": false, "y": row.end.y}
		item = item.get_next()
	return last

func _draw() -> void:
	if drop_y >= 0.0:
		var y := clampf(drop_y, 1.0, size.y - 1.0)
		draw_line(Vector2(2, y), Vector2(size.x - 4, y), Color("57419b"), 2.0)

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		drop_y = -1.0
		queue_redraw()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		clear_drag()
