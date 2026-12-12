extends Tree

signal layer_dropped(source: String, target: String, above: bool)
signal layer_parent_dropped(source: String, target: String)
signal rename_requested(id: String)
signal menu_requested(id: String, at: Vector2)
signal opaque_requested(id: String)

var hierarchy := true
var filtering := false
var select_alpha := false
var drop_y := -1.0
var drop_region := Rect2()
var drag_source := ""
var drag_start := Vector2.ZERO
var dragging_layer := false

func _ready() -> void:
	gui_input.connect(track_drag)

func track_drag(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var item := get_item_at_position(event.position)
		if item != null and get_button_id_at_position(event.position) < 0:
			var id := str(item.get_metadata(0))
			if select_alpha and event.button_index == MOUSE_BUTTON_LEFT and event.ctrl_pressed and not item.get_meta("reference", false):
				clear_drag()
				opaque_requested.emit.call_deferred(id)
				accept_event()
				return
			if event.button_index == MOUSE_BUTTON_RIGHT:
				menu_requested.emit(id, event.global_position)
				accept_event()
				return
			if event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
				clear_drag()
				rename_requested.emit.call_deferred(id)
				accept_event()
				return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if filtering: return
		if event.pressed:
			var slot := drop_slot(event.position)
			var row := get_item_at_position(event.position)
			if not slot.is_empty() and row != null and not row.get_meta("locked", false) and get_button_id_at_position(event.position) < 0:
				drag_source = slot.id
				drag_start = event.position
		else:
			var slot := drop_slot(event.position)
			if dragging_layer and not slot.is_empty() and slot.id != drag_source:
				if slot.has("into"): layer_parent_dropped.emit.call_deferred(drag_source, slot.id)
				else: layer_dropped.emit.call_deferred(drag_source, slot.id, slot.above)
			clear_drag()
	elif event is InputEventMouseMotion and not drag_source.is_empty():
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			clear_drag()
			return
		dragging_layer = dragging_layer or drag_start.distance_to(event.position) >= 6.0
		if not dragging_layer: return
		var slot := drop_slot(event.position)
		var valid: bool = not slot.is_empty() and slot.id != drag_source
		drop_region = slot.get("into", Rect2()) if valid else Rect2()
		drop_y = slot.y if valid and not drop_region.has_area() else -1.0
		queue_redraw()

func clear_drag() -> void:
	drag_source = ""
	dragging_layer = false
	drop_y = -1.0
	drop_region = Rect2()
	queue_redraw()

func drop_slot(at_position: Vector2) -> Dictionary:
	if not Rect2(Vector2.ZERO, size).has_point(at_position) or get_root() == null: return {}
	if hierarchy:
		var target := get_item_at_position(at_position)
		if target == null or target.get_meta("reference", false): return {}
		var area := get_item_area_rect(target)
		var ratio := (at_position.y - area.position.y) / maxf(area.size.y, 1.0)
		if ratio >= 0.25 and ratio <= 0.75:
			return {"id": str(target.get_metadata(0)), "into": Rect2(2, area.position.y, size.x - 6, area.size.y)}
		var above := ratio < 0.5
		return {"id": str(target.get_metadata(0)), "above": above, "y": area.position.y if above else area.end.y}
	var item := get_root().get_first_child()
	var last := {}
	while item != null:
		var row := get_item_area_rect(item)
		if item.get_meta("reference", false): return {}
		if at_position.y < row.end.y:
			var above := at_position.y < row.get_center().y
			return {"id": str(item.get_metadata(0)), "above": above, "y": row.position.y if above else row.end.y}
		last = {"id": str(item.get_metadata(0)), "above": false, "y": row.end.y}
		item = item.get_next()
	return last

func _draw() -> void:
	if drop_region.has_area():
		draw_rect(drop_region.intersection(Rect2(Vector2.ZERO, size)), Color("c6adff"), false, 1.5)
	if drop_y >= 0.0:
		var y := clampf(drop_y, 1.0, size.y - 1.0)
		draw_line(Vector2(2, y), Vector2(size.x - 4, y), Color("c6adff"), 2.0)

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		drop_y = -1.0
		drop_region = Rect2()
		queue_redraw()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		clear_drag()
