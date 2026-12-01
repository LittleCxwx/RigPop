extends Control

const Character = preload("res://core/character.gd")
const View = preload("res://runtime/shared/character_view.gd")
const ThemeKit = preload("res://editor/theme.gd")

signal part_selected(id: String)
signal drag_started
signal part_dragged(id: String, offset: Vector2)
signal drag_finished

var view: Node2D
var ghost: Node2D
var selected := ""
var zoom := 7
var pan := Vector2.ZERO
var bones := true
var checker := true
var onion := false
var dragging := false
var panning := false
var drag_origin := Vector2.ZERO
var last_offset := Vector2.ZERO
var bounds := Rect2(-20, -40, 40, 48)
var auto_fit := true

func _ready() -> void:
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	ghost = View.new()
	ghost.show_effects = false
	ghost.modulate = Color(0.95, 0.93, 0.9, 0.22)
	add_child(ghost)
	view = View.new()
	add_child(view)
	resized.connect(_resize_view)

func _resize_view() -> void:
	if view != null and not view.model.is_empty():
		update_view(view.model, view.textures, view.action_id, int(view.frame))
	else:
		queue_redraw()

func origin() -> Vector2:
	return (size * 0.5 - bounds.get_center() * zoom).round() + pan

func update_view(model: Dictionary, textures: Dictionary, action: String, frame: int, preserve_motion: bool = false) -> void:
	var transforms := Character.transforms(model, {}, 0)
	var clip := Character.find_action(model, action)
	var first := true
	for p in model.get("parts", []):
		if not transforms.has(p.id): continue
		# Include swapped artwork without changing the camera on every frame.
		var assets := {str(p.asset): true}
		for key in clip.get("tracks", {}).get(p.id, []):
			if key.has("asset"): assets[str(key.asset)] = true
		for asset in assets:
			if not textures.has(asset): continue
			var tex: Texture2D = textures[asset]
			for point in [Vector2.ZERO, Vector2(tex.get_width(), 0), tex.get_size(), Vector2(0, tex.get_height())]:
				var pos: Vector2 = transforms[p.id] * (point - Character.vec(p.pivot))
				if first:
					bounds = Rect2(pos, Vector2.ZERO)
					first = false
				else: bounds = bounds.expand(pos)
	if auto_fit:
		zoom = clampi(int(minf((size.x - 64) / maxf(1, bounds.size.x), (size.y - 64) / maxf(1, bounds.size.y))), 1, 8)
	view.model = model
	view.textures = textures
	view.action_id = action
	view.frame = frame
	if not preserve_motion: view.secondary.reset()
	view.refresh_effects()
	view.position = origin()
	view.scale = Vector2(zoom, zoom)
	view.queue_redraw()
	ghost.model = model
	ghost.textures = textures
	ghost.action_id = action
	ghost.frame = maxi(0, frame - 1)
	ghost.position = view.position
	ghost.scale = view.scale
	ghost.visible = onion
	ghost.queue_redraw()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), ThemeKit.CANVAS)

	# 极淡的方格底：只为提示"这里是画布"，不与像素争夺注意力。
	if checker:
		for y in range(0, int(size.y), 16):
			for x in range(0, int(size.x), 16):
				if (x / 16 + y / 16) % 2 == 0:
					draw_rect(Rect2(x, y, 16, 16), ThemeKit.CANVAS_CHECK)

	var o := origin()

	draw_line(Vector2(0, o.y), Vector2(size.x, o.y), ThemeKit.CANVAS_LINE, 1.0)
	draw_line(Vector2(o.x, 0), Vector2(o.x, size.y), ThemeKit.CANVAS_LINE, 1.0)

	if view == null:
		return

	view.position = o
	ghost.position = o
	var transforms: Dictionary = view.pose_transforms()
	var clip := Character.find_action(view.model, view.action_id)

	for p in view.model.get("parts", []):
		var pose := Character.pose(clip, p.id, view.frame)
		var asset := str(pose.get("asset", p.asset))
		if not transforms.has(p.id) or not Character.visible_with_parent(view.model, p, clip, view.frame):
			continue
		var t: Transform2D = transforms[p.id]
		var pos: Vector2 = o + t.origin * zoom

		if bones:
			if transforms.has(p.parent):
				var parent_pos: Vector2 = o + transforms[p.parent].origin * zoom
				draw_line(parent_pos, pos, Color(ThemeKit.CANVAS_ANCHOR, 0.5), 1.0, true)
			if p.get("kind", "part") == "joint":
				draw_circle(pos, 6, ThemeKit.CANVAS)
				draw_circle(pos, 5, ThemeKit.SIGNAL if p.id == selected else ThemeKit.CANVAS_ANCHOR, false, 1.5, true)
				draw_circle(pos, 1.5, ThemeKit.PAPER)
			else: draw_circle(pos, 2.5, Color(ThemeKit.CANVAS_ANCHOR, 0.9))

		if p.id == selected and p.get("kind", "part") != "joint" and view.textures.has(asset):
			var tex: Texture2D = view.textures[asset]
			var corners := PackedVector2Array()
			for point in [Vector2.ZERO, Vector2(tex.get_width(), 0), tex.get_size(), Vector2(0, tex.get_height()), Vector2.ZERO]:
				corners.append(o + (t * (point - Character.vec(p.pivot))) * zoom)

			draw_polyline(corners, Color(ThemeKit.PAPER, 0.85), 1.0, true)
			for i in range(corners.size() - 1):
				draw_rect(Rect2(corners[i] - Vector2(1.5, 1.5), Vector2(3, 3)), ThemeKit.PAPER)

			draw_line(pos - Vector2(5, 0), pos + Vector2(5, 0), ThemeKit.SIGNAL, 1.0)
			draw_line(pos - Vector2(0, 5), pos + Vector2(0, 5), ThemeKit.SIGNAL, 1.0)
			var spring: Dictionary = p.get("spring", {})
			if bones and spring.get("enabled", false) and spring.get("bend", false) and not p.get("physics_pinned", false):
				var axis := Vector2.RIGHT.rotated(deg_to_rad(float(spring.get("axis_angle", 90))) + t.get_rotation())
				var edge := pos + axis * float(spring.get("pin", 0)) * zoom
				draw_line(pos, edge + axis * 8, ThemeKit.SIGNAL, 1.0, true)
				var cross := axis.orthogonal() * 7
				draw_line(edge - cross, edge + cross, ThemeKit.SIGNAL, 1.0, true)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			auto_fit = false
			zoom = clampi(zoom + (1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1), 1, 20)
			view.scale = Vector2(zoom, zoom)
			ghost.scale = view.scale
			queue_redraw()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var hit := hit_test((event.position - origin()) / zoom)
				if not hit.is_empty():
					selected = hit
					part_selected.emit(hit)
					dragging = true
					drag_origin = event.position
					last_offset = Vector2.ZERO
					drag_started.emit()
			elif dragging:
				dragging = false
				drag_finished.emit()
	if event is InputEventMouseMotion:
		if panning:
			pan += event.relative
			queue_redraw()
		if dragging:
			var offset: Vector2 = ((event.position - drag_origin) / zoom).round()
			if offset != last_offset:
				part_dragged.emit(selected, offset - last_offset)
				last_offset = offset

func hit_test(pos: Vector2) -> String:
	var transforms: Dictionary = view.pose_transforms()
	var clip := Character.find_action(view.model, view.action_id)
	var parts: Array = view.model.get("parts", []).duplicate()
	if bones:
		var nearest := ""
		var distance := 8.0 / zoom
		for p in parts:
			if p.get("kind", "part") != "joint" or not transforms.has(p.id) or not Character.visible_with_parent(view.model, p, clip, view.frame): continue
			var delta: float = pos.distance_to(transforms[p.id].origin)
			if delta <= distance:
				nearest = p.id
				distance = delta
		if not nearest.is_empty(): return nearest
	parts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.z) > int(b.z))
	for p in parts:
		var pose := Character.pose(clip, p.id, view.frame)
		var asset := str(pose.get("asset", p.asset))
		if not transforms.has(p.id) or not view.textures.has(asset) or not Character.visible_with_parent(view.model, p, clip, view.frame):
			continue
		var local: Vector2 = transforms[p.id].affine_inverse() * pos + Character.vec(p.pivot)
		var img: Image = view.textures[asset].get_image()
		if Rect2(Vector2.ZERO, img.get_size()).has_point(local) and img.get_pixelv(Vector2i(local)).a > 0.1:
			return p.id
	return ""
