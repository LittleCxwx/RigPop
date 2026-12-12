extends Control

const Character = preload("res://core/character.gd")
const ThemeKit = preload("res://editor/theme.gd")

signal frame_selected(frame: int)
signal track_selected(id: String)
signal key_moved(id: String, source: int, destination: int)

const NAME_WIDTH := 140.0
const HEADER := 22.0
const ROW := 27.0

var app: Control
var length_field: SpinBox
var zoom_cell := 0.0
var model: Dictionary = {}
var clip: Dictionary = {}
var frame := 0
var selected := ""
var cell := 32.0
var row_height := ROW
var font: Font
var font_strong: Font
var font_micro: Font
var scrubbing := false
var drag_track := ""
var drag_source := -1
var drag_target := -1

func _ready() -> void:
	custom_minimum_size = Vector2(400, 120)
	font = ThemeKit.font(ThemeKit.W_BODY)
	font_strong = ThemeKit.font(ThemeKit.W_TITLE)
	font_micro = ThemeKit.font(ThemeKit.W_BODY)
	focus_mode = FOCUS_CLICK
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	clip_contents = true

func request_length(value: float) -> void:
	var length := clampi(roundi(value), 1, 240)
	if clip.is_empty() or length == int(clip.frames): return
	var cropped := false
	for track in clip.tracks.values():
		for key in track:
			if int(key.frame) >= length: cropped = true
	for cue in clip.get("effects", []):
		if int(cue.frame) >= length: cropped = true
	for span in clip.get("foot_contact", []):
		if int(span[1]) >= length: cropped = true
	if not cropped:
		resize_clip(length)
		return
	length_field.set_value_no_signal(clip.frames)
	var dialog := ConfirmationDialog.new()
	dialog.title = "缩短动作"
	dialog.dialog_text = "缩短到 %d 帧将裁去末尾的关键帧、特效或脚步区间。可撤销。" % length
	dialog.ok_button_text = "缩短动作"
	dialog.cancel_button_text = "取消"
	dialog.confirmed.connect(resize_clip.bind(length))
	dialog.canceled.connect(app.rebuild_inspector)
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible: dialog.queue_free())
	app.add_child(dialog)
	dialog.popup_centered()

func resize_clip(length: int) -> void:
	app.playing = false
	app.edit("调整动作帧数", func() -> void:
		clip.frames = length
		for id in clip.tracks:
			clip.tracks[id] = clip.tracks[id].filter(func(key: Dictionary) -> bool: return key.frame < length)
		if clip.has("effects"):
			clip.effects = clip.effects.filter(func(cue: Dictionary) -> bool: return cue.frame < length)
		if clip.has("foot_contact"):
			for span in clip.foot_contact: span[1] = mini(int(span[1]), length - 1)
			clip.foot_contact = clip.foot_contact.filter(func(span: Array) -> bool: return span[0] < span[1])
		app.frame = mini(app.frame, length - 1))
	app.rebuild_inspector.call_deferred()

func update_extent() -> void:
	var count := int(clip.get("frames", 1))
	length_field.editable = not clip.is_empty()
	if not length_field.get_line_edit().has_focus(): length_field.set_value_no_signal(count)
	custom_minimum_size = Vector2(maxf(400, NAME_WIDTH + 12 + count * (zoom_cell if zoom_cell else 24.0)), HEADER + model.parts.size() * ROW)
	queue_redraw()

func zoom_at(x: float, factor: float) -> void:
	var scroll := get_parent() as ScrollContainer
	var local_x := x - scroll.scroll_horizontal
	var cursor := maxf(0, (x - NAME_WIDTH) / cell)
	zoom_cell = clampf(cell * factor, 8, 384)
	update_extent()
	scroll.set_deferred("scroll_horizontal", maxi(0, roundi(NAME_WIDTH + cursor * zoom_cell - local_x)))

func reveal_frame(scroll: ScrollContainer) -> void:
	if scrubbing or not is_visible_in_tree(): return
	var width := scroll.size.x - scroll.get_v_scroll_bar().size.x
	if width < 1.0: return
	var start := NAME_WIDTH + frame * cell
	if frame == 0:
		scroll.scroll_horizontal = 0
	elif start < scroll.scroll_horizontal:
		scroll.scroll_horizontal = floori(start)
	elif start + cell > scroll.scroll_horizontal + width:
		scroll.scroll_horizontal = ceili(start + cell - width)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), ThemeKit.SURFACE)
	if clip.is_empty() or font == null:
		return

	cell = zoom_cell if zoom_cell else (size.x - NAME_WIDTH - 12.0) / maxi(1, int(clip.frames))
	var cursor := NAME_WIDTH + (frame + 0.5) * cell
	draw_rect(Rect2(0, 0, NAME_WIDTH, size.y), ThemeKit.PAPER)
	draw_rect(Rect2(0, 0, size.x, HEADER), ThemeKit.PAPER)
	draw_string(font_strong, Vector2(12, 16), "部件轨道", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ThemeKit.MUTED)
	for f in int(clip.frames):
		var x := NAME_WIDTH + f * cell
		if f % 2 == 0:
			draw_rect(Rect2(x, HEADER, cell, size.y - HEADER), Color(ThemeKit.PAPER, 0.45))
		draw_line(Vector2(x, 0), Vector2(x, size.y), ThemeKit.LINE, 1.0)
		if f == frame:
			draw_rect(Rect2(cursor - 13, 1, 26, HEADER - 2), ThemeKit.SIGNAL)
		if f == frame or (cell >= 32 or f % 4 == 0) and abs(f - frame) * cell >= 26:
			draw_string(font_micro, Vector2(x - maxf(0, (26 - cell) / 2), 16), str(f + 1), HORIZONTAL_ALIGNMENT_CENTER, maxf(26, cell), 11,
				ThemeKit.CANVAS if f == frame else ThemeKit.MUTED)

	draw_line(Vector2(cursor, HEADER), Vector2(cursor, size.y), ThemeKit.SIGNAL, 1.0)
	var index := 0
	for p in model.get("parts", []):
		var y := HEADER + index * row_height
		var is_current: bool = p.id == selected
		if is_current:
			draw_rect(Rect2(0, y, size.x, row_height), Color(ThemeKit.SELECT, 0.6))
			draw_rect(Rect2(0, y, 3, row_height), ThemeKit.HIGHLIGHT)
		draw_line(Vector2(0, y), Vector2(size.x, y), ThemeKit.LINE, 1.0)
		draw_string(font_strong if is_current else font, Vector2(12, y + 18), p.name,
			HORIZONTAL_ALIGNMENT_LEFT, NAME_WIDTH - 20, 12, ThemeKit.INK if is_current else ThemeKit.INK_2)
		for key in clip.get("tracks", {}).get(p.id, []):
			var key_frame := int(key.frame)
			if p.id == drag_track and key_frame == drag_source: key_frame = drag_target
			var center := Vector2(NAME_WIDTH + (key_frame + 0.5) * cell, y + row_height / 2)
			var diamond := PackedVector2Array([center + Vector2.UP * 5, center + Vector2.RIGHT * 5,
				center + Vector2.DOWN * 5, center + Vector2.LEFT * 5])
			draw_colored_polygon(diamond, ThemeKit.SIGNAL if key_frame == frame else ThemeKit.HIGHLIGHT)
			if is_current and key_frame == frame:
				diamond.append(diamond[0])
				draw_polyline(diamond, ThemeKit.INK, 1.0, true)
		index += 1

func has_key_at(id: String, at_frame: int) -> bool:
	for key in clip.get("tracks", {}).get(id, []):
		if int(key.frame) == at_frame: return true
	return false

func show_key_menu(point: Vector2) -> void:
	var index := floori((point.y - HEADER) / row_height)
	if index < 0 or index >= model.parts.size() or point.x < NAME_WIDTH or point.x >= NAME_WIDTH + cell * int(clip.frames): return
	var part: Dictionary = model.parts[index]
	var target := frame_at(point.x)
	track_selected.emit(part.id)
	frame_selected.emit(target)
	var menu := PopupMenu.new()
	add_child(menu)
	menu.add_separator("%s · 第 %d 帧" % [str(part.name).left(20), target + 1])
	var exists := has_key_at(part.id, target)
	menu.add_item("删除关键帧" if exists else "插入关键帧")
	menu.set_item_disabled(1, part.get("locked", false))
	menu.index_pressed.connect(func(_item: int) -> void:
		if selected != part.id or frame != target: return
		if exists: app.remove_key()
		else: app.insert_key())
	menu.popup_hide.connect(menu.queue_free)
	menu.position = Vector2i(global_position + point)
	menu.popup()

func _gui_input(event: InputEvent) -> void:
	if clip.is_empty(): return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_DELETE and not scrubbing:
		if app.mode in [0, 1] and not app.key_remove_button.disabled:
			app.remove_key()
			accept_event()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		grab_focus()
		if event.button_index == MOUSE_BUTTON_RIGHT and app.mode in [0, 1]:
			cancel_drag()
			show_key_menu(event.position)
			accept_event()
			return
	if event is InputEventMouseButton and event.ctrl_pressed and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		zoom_at(event.position.x, 1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8)
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var index := int((event.position.y - HEADER) / row_height)
			if event.position.y >= HEADER and index >= 0 and index < model.get("parts", []).size():
				var id: String = model.parts[index].id
				track_selected.emit(id)
				if event.position.x >= NAME_WIDTH and not model.parts[index].get("locked", false):
					var target := frame_at(event.position.x)
					var center := Vector2(NAME_WIDTH + (target + 0.5) * cell, HEADER + (index + 0.5) * row_height)
					for key in clip.get("tracks", {}).get(id, []):
						if int(key.frame) == target and event.position.distance_to(center) <= 9:
							drag_track = id
							drag_source = target
							drag_target = target
			if event.position.x >= NAME_WIDTH:
				scrubbing = true
				frame_selected.emit(frame_at(event.position.x))
		else:
			if not drag_track.is_empty() and drag_source != drag_target:
				key_moved.emit(drag_track, drag_source, drag_target)
			cancel_drag()
		accept_event()
	elif event is InputEventMouseMotion and scrubbing:
		drag_target = frame_at(event.position.x)
		frame_selected.emit(drag_target)
		queue_redraw()
		accept_event()

func frame_at(x: float) -> int:
	return clampi(int(floor((x - NAME_WIDTH) / maxf(1, cell))), 0, maxi(0, int(clip.get("frames", 1)) - 1))

func cancel_drag() -> void:
	scrubbing = false
	drag_track = ""
	drag_source = -1
	drag_target = -1
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: cancel_drag()
