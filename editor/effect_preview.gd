extends Control

signal moved(offset: Vector2)

const Character = preload("res://core/character.gd")
const Effects = preload("res://runtime/shared/pixel_effects.gd")
const View = preload("res://runtime/shared/character_view.gd")
const ThemeKit = preload("res://editor/theme.gd")
var view := View.new()
var marker := Node2D.new()
var cue: Dictionary
var pose_transforms: Dictionary
var age := 0.0
var bounds := Rect2(-16, -32, 32, 32)
var dragging := false

func setup(model: Dictionary, textures: Dictionary, effect: Dictionary, clip: String, frame: float) -> void:
	cue = effect
	view.model = model
	view.textures = textures
	view.action_id = clip
	view.frame = frame
	pose_transforms = view.pose_transforms()
	var action := Character.find_action(model, clip)
	var first := true
	for part in model.get("parts", []):
		if not pose_transforms.has(part.id): continue
		var pose := Character.pose(action, part.id, frame)
		var texture: Texture2D = textures.get(str(pose.get("asset", part.asset)))
		if texture == null or not Character.visible_with_parent(model, part, action, frame): continue
		for corner in [Vector2.ZERO, texture.get_size(), Vector2(texture.get_width(), 0), Vector2(0, texture.get_height())]:
			var point: Vector2 = pose_transforms[part.id] * (corner - Character.vec(part.pivot))
			bounds = Rect2(point, Vector2.ZERO) if first else bounds.expand(point)
			first = false

func _ready() -> void:
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	tooltip_text = "拖动预览中的十字标记来定位生成点。"
	add_child(view)
	add_child(marker)
	marker.draw.connect(draw_marker)
	resized.connect(refit)
	refit()

func refit() -> void:
	var point := Effects.origin(cue, pose_transforms, false)
	var display := bounds.expand(point)
	var sample: Array[Dictionary] = []
	Effects.sample_cue(sample, cue, float(Effects.DURATIONS.get(cue.get("preset"), 0.4)) * 0.56, pose_transforms, false)
	for cell in sample: display = display.merge(cell.box)
	var zoom := clampf(minf((size.x - 30) / maxf(1, display.size.x), (size.y - 30) / maxf(1, display.size.y)), 0.05, 5.0)
	view.scale = Vector2.ONE * zoom
	view.position = size * 0.5 - display.get_center() * zoom
	age = 0
	marker.queue_redraw()

func _process(delta: float) -> void:
	var duration := float(Effects.DURATIONS.get(cue.get("preset"), 0.4))
	age = fposmod(age + delta, duration + 0.34)
	view.drawn_effects.clear()
	Effects.sample_cue(view.drawn_effects, cue, age, pose_transforms, false)
	view.queue_redraw()
	marker.queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), ThemeKit.CANVAS)
	for y in range(20, ceili(size.y), 20):
		draw_line(Vector2(0, y), Vector2(size.x, y), ThemeKit.CANVAS_CHECK)
	for x in range(20, ceili(size.x), 20):
		draw_line(Vector2(x, 0), Vector2(x, size.y), ThemeKit.CANVAS_CHECK)

func draw_marker() -> void:
	var point := view.position + Effects.origin(cue, pose_transforms, false) * view.scale
	marker.draw_circle(point, 7, Color("22232a"), false, 3, true)
	marker.draw_circle(point, 7, Color("f7cf91"), false, 1, true)
	for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		marker.draw_line(point + dir * 4, point + dir * 10, Color("f7cf91"))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
		if dragging: place(event.position)
		accept_event()
	elif event is InputEventMouseMotion and dragging:
		place(event.position)
		accept_event()

func place(point: Vector2) -> void:
	var reset := cue.duplicate()
	reset.offset = [0, 0]
	var anchor := Effects.origin(reset, pose_transforms, false)
	var offset := ((point - view.position) / view.scale - anchor).round()
	moved.emit(offset.clamp(Vector2.ONE * -Effects.MAX_OFFSET, Vector2.ONE * Effects.MAX_OFFSET))
	age = 0.06
